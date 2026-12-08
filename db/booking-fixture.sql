-- 2026-12-08 — booking smoke fixture.
--
-- Why: no live shop has booking switched on, so booking_public returns an empty
-- services list everywhere and scripts/smoke.mjs cannot walk the booking path.
-- This fixture switches booking on for ONE demo shop (a booking template whose
-- products already carry durations), runs the walk, and then tears it back down.
--
-- Apply (before the smoke run):
--   node scripts/smoke.mjs --shop ayada-d-ahmd-llasnan
-- Tear down (right after, always, even if the smoke failed):
--
-- The settings shape is the one the dashboard saves (dashboard.html sSave):
--   open, close (24-hour strings), step (minutes), capacity, staff[{id,name}]

-- before: remember whether the shop already had settings
create table if not exists bak.booking_fixture_20261208 as
  select slug, booking from shops where slug = 'shop-68234';

-- apply
update shops
   set booking = '{"open":"09:00","close":"22:00","step":30,"capacity":1,"staff":[{"id":"sfix1","name":"فريق التجربة"}]}'::jsonb
 where slug = 'shop-68234';

-- check the fixture is live (expect services > 0)
-- select jsonb_array_length(coalesce((select jsonb_agg(1) from products where slug='shop-68234' and active), '[]'::jsonb)) as products,
--        (select booking from shops where slug='shop-68234') as settings;

-- teardown: put the shop back exactly as it was, then drop the snapshot
-- update shops set booking = (select booking from bak.booking_fixture_20261208 where slug='shop-68234')
--  where slug = 'shop-68234';
-- delete from bookings where slug = 'shop-68234';           -- the smoke booking(s)
-- drop table bak.booking_fixture_20261208;
