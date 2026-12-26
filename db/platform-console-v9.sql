-- ReadySites console v9 (26 Dec 2026): the storage door for the shop logo.
-- v8 added the column and the API route; the bucket still refused the write because storage
-- had no policy for the logo folder. The owner writes only inside logo/<their shop>/, and an
-- admin with edit_shops may do the same. Nothing else in the bucket changes.
begin;

drop policy if exists "shop logo write" on storage.objects;
create policy "shop logo write" on storage.objects
for insert to authenticated
with check (
  bucket_id = 'shop-images'
  and name like 'logo/%'
  and (
    public.platform_can('edit_shops')
    or exists (select 1 from public.shops s
               where s.owner_user = auth.uid() and name like 'logo/' || s.slug || '/%')
  )
);

drop policy if exists "shop logo update" on storage.objects;
create policy "shop logo update" on storage.objects
for update to authenticated
using (
  bucket_id = 'shop-images' and name like 'logo/%'
  and (
    public.platform_can('edit_shops')
    or exists (select 1 from public.shops s
               where s.owner_user = auth.uid() and name like 'logo/' || s.slug || '/%')
  )
);

drop policy if exists "shop logo delete" on storage.objects;
create policy "shop logo delete" on storage.objects
for delete to authenticated
using (
  bucket_id = 'shop-images' and name like 'logo/%'
  and (
    public.platform_can('edit_shops')
    or exists (select 1 from public.shops s
               where s.owner_user = auth.uid() and name like 'logo/' || s.slug || '/%')
  )
);

commit;
