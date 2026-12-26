-- ReadySites console v10 (26 Dec 2026): the storage policy must not read public.shops directly.
-- v9's policy failed with "permission denied for table shops": storage runs as its own role and
-- has no grant on public tables. The check moves into a security-definer helper that answers one
-- question: may this caller write the logo of the shop that owns this path?
begin;

create or replace function public.shop_logo_may_write(p_name text)
returns boolean language plpgsql stable security definer set search_path to 'public' as $f$
declare v_uid uuid := auth.uid();
begin
  if coalesce(p_name,'') not like 'logo/%' then return false; end if;
  if public.platform_can('edit_shops') then return true; end if;
  if v_uid is null then return false; end if;
  return exists (select 1 from public.shops s
                 where s.owner_user = v_uid and p_name like 'logo/' || s.slug || '/%');
end $f$;
revoke all on function public.shop_logo_may_write(text) from public, anon;
grant execute on function public.shop_logo_may_write(text) to authenticated;

drop policy if exists "shop logo write" on storage.objects;
create policy "shop logo write" on storage.objects
for insert to authenticated
with check (bucket_id = 'shop-images' and public.shop_logo_may_write(name));

drop policy if exists "shop logo update" on storage.objects;
create policy "shop logo update" on storage.objects
for update to authenticated
using (bucket_id = 'shop-images' and public.shop_logo_may_write(name));

drop policy if exists "shop logo delete" on storage.objects;
create policy "shop logo delete" on storage.objects
for delete to authenticated
using (bucket_id = 'shop-images' and public.shop_logo_may_write(name));

commit;
