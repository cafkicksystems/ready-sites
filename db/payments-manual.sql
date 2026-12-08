-- Manual payments with a proof photo (InstaPay / Vodafone Cash).
-- The customer pays outside the site, uploads a photo of the receipt, and the order
-- waits in "بانتظار تأكيد الدفع" until the owner approves or rejects it.
--
-- Receipts are other people's payment data. The bucket is PRIVATE: no public URL, no
-- public read. Uploads land under <order code>/<file> and are readable only by the shop
-- that owns the order, through a short-lived signed link created server-side.

alter table public.shops add column if not exists pay jsonb not null default '{}'::jsonb;
alter table public.orders add column if not exists pay_method text not null default '';
alter table public.orders add column if not exists pay_state  text not null default '';  -- '' | awaiting | confirmed | rejected
alter table public.orders add column if not exists proof_path text not null default '';

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('receipts', 'receipts', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

-- a customer may upload a receipt only under the code of a real order that is still open
drop policy if exists receipts_insert_open_order on storage.objects;
create policy receipts_insert_open_order on storage.objects for insert to anon, authenticated
with check (
  bucket_id = 'receipts'
  and exists (
    select 1 from public.orders o
    where o.code = split_part(storage.objects.name, '/', 1)
      and o.status in ('new','confirmed')
  )
  and lower(storage.extension(storage.objects.name)) in ('jpg','jpeg','png','webp')
);

-- only the owner of that shop can read or delete the receipts of their orders
drop policy if exists receipts_read_owner on storage.objects;
create policy receipts_read_owner on storage.objects for select to authenticated
using (
  bucket_id = 'receipts'
  and exists (
    select 1 from public.orders o
    join public.shops s on s.slug = o.slug
    where o.code = split_part(storage.objects.name, '/', 1)
      and s.owner_user = auth.uid()
  )
);

drop policy if exists receipts_delete_owner on storage.objects;
create policy receipts_delete_owner on storage.objects for delete to authenticated
using (
  bucket_id = 'receipts'
  and exists (
    select 1 from public.orders o
    join public.shops s on s.slug = o.slug
    where o.code = split_part(storage.objects.name, '/', 1)
      and s.owner_user = auth.uid()
  )
);

-- the customer attaches the proof: code + phone, so nobody can attach to a stranger's order
create or replace function public.order_pay_proof(p_code text, p_phone text, p_path text, p_method text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_id bigint; v_slug text; v_state text;
begin
  if nullif(trim(p_code),'') is null or nullif(trim(p_phone),'') is null or nullif(trim(p_path),'') is null then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  select id, slug, pay_state into v_id, v_slug, v_state from orders
   where upper(code) = upper(trim(p_code)) and phone = left(trim(p_phone),30) limit 1;
  if v_id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if split_part(p_path,'/',1) <> (select code from orders where id = v_id) then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  update orders set pay_method = left(coalesce(p_method,''),20), pay_state = 'awaiting',
    proof_path = left(p_path, 300), status_at = now()
   where id = v_id;
  return jsonb_build_object('ok',true,'id',v_id,'pay_state','awaiting');
end $function$;

-- the owner approves or rejects the transfer
create or replace function public.order_pay_verify(p_slug text, p_id bigint, p_ok boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  update orders set pay_state = case when p_ok then 'confirmed' else 'rejected' end,
                    status = case when p_ok then 'confirmed' else status end,
                    status_at = now()
   where id = p_id and slug = p_slug and pay_state = 'awaiting';
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'pay_state',case when p_ok then 'confirmed' else 'rejected' end);
end $function$;

-- order_track must carry the payment state so the customer sees it (replaced in the app build step;
-- keep the signature identical to the current one)
