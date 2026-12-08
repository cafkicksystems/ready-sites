-- Storage policies run as the caller, and an anonymous customer has no SELECT on orders,
-- so the checks live in security-definer helpers instead of inline subqueries.
create or replace function public.order_open_for_proof(p_code text) returns boolean
language sql stable security definer set search_path to 'public' as $function$
  select exists (select 1 from orders o where o.code = upper(trim(coalesce(p_code,''))) and o.status in ('new','confirmed'));
$function$;
grant execute on function public.order_open_for_proof(text) to anon, authenticated;

create or replace function public.receipt_owned_by(p_code text) returns boolean
language sql stable security definer set search_path to 'public' as $function$
  select exists (select 1 from orders o join shops s on s.slug = o.slug
                 where o.code = upper(trim(coalesce(p_code,''))) and s.owner_user = auth.uid());
$function$;
grant execute on function public.receipt_owned_by(text) to authenticated;

drop policy if exists receipts_insert_open_order on storage.objects;
create policy receipts_insert_open_order on storage.objects for insert to anon, authenticated
with check (
  bucket_id = 'receipts'
  and public.order_open_for_proof(split_part(storage.objects.name, '/', 1))
  and lower(storage.extension(storage.objects.name)) in ('jpg','jpeg','png','webp')
);

drop policy if exists receipts_read_owner on storage.objects;
create policy receipts_read_owner on storage.objects for select to authenticated
using (bucket_id = 'receipts' and public.receipt_owned_by(split_part(storage.objects.name, '/', 1)));

drop policy if exists receipts_delete_owner on storage.objects;
create policy receipts_delete_owner on storage.objects for delete to authenticated
using (bucket_id = 'receipts' and public.receipt_owned_by(split_part(storage.objects.name, '/', 1)));
