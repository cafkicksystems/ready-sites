-- A rejection without a reason makes the customer upload the same wrong screenshot again,
-- so the owner can leave a short note and the customer sees it on the tracking page.
alter table public.orders add column if not exists pay_note text not null default '';

create or replace function public.order_pay_verify(p_slug text, p_id bigint, p_ok boolean, p_reason text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  update orders set pay_state = case when p_ok then 'confirmed' else 'rejected' end,
                    pay_note = case when p_ok then '' else left(btrim(coalesce(p_reason,'')),200) end,
                    status = case when p_ok then 'confirmed' else status end,
                    status_at = now()
   where id = p_id and slug = p_slug and pay_state = 'awaiting';
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'pay_state',case when p_ok then 'confirmed' else 'rejected' end);
end $function$;

create or replace function public.order_track(p_code text, p_phone text) returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare o orders%rowtype; s shops%rowtype; v_phone text;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  select * into o from orders where upper(code) = upper(trim(p_code)) and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4) order by created_at desc limit 1;
  if o.id is null then return null; end if;
  select * into s from shops where slug = o.slug;
  return jsonb_build_object('code',o.code,'status',o.status,'status_at',o.status_at,'created_at',o.created_at,
    'total',o.total,'items',o.items,'address',o.address,'fee',o.fee,'area',o.area,'when_text',o.when_text,
    'pay_state',o.pay_state,'pay_method',o.pay_method,'pay_note',o.pay_note,'has_proof',(o.proof_path <> ''),
    'shop',jsonb_build_object('name',s.name,'slug',s.slug,'phone',s.phone,'whatsapp',s.whatsapp,'currency',s.currency,'handle',s.handle));
end $function$;
