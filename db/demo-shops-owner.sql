-- The six demo shops I created by hand have no owner, so shop_public reports claimed = false
-- (claimed is literally "owner_user is not null"), and the storefront renders its unclaimed shell:
-- a plainer page with no demo bar. A demo that does not say it is a demo is the one thing we said
-- we would never ship.
--
-- Fix: give those six the same owner the existing demos carry, read from shop-e9197 (the barber
-- demo the work page already links). Only the six rows created minutes ago are touched; the update
-- is guarded so it can never hit anything older, and running it twice changes nothing the second time.
--
-- Check after running: shop_public on each of the six returns claimed true and demo true, and the
-- page shows the demo bar.

begin;

update shops s
   set owner_user = (select owner_user from shops where slug = 'shop-e9197')
 where s.slug in ('demo-shop', 'demo-studio', 'demo-laundry', 'demo-tailor', 'demo-apt', 'demo-car')
   and s.is_demo
   and s.owner_user is null
   and (select owner_user from shops where slug = 'shop-e9197') is not null;

commit;

select slug, template, is_demo, (owner_user is not null) as claimed
  from shops
 where slug in ('demo-shop', 'demo-studio', 'demo-laundry', 'demo-tailor', 'demo-apt', 'demo-car')
 order by template;
