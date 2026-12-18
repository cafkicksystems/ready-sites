-- The last three duplicate demos, retired as approved: two that still say "test" in the name and the
-- one car wash nobody links to. Retired, not deleted: the rows and their items stay, and the page
-- they serve is the closed-shop page. Undo is one update setting retired_at back to null.
--
-- After this every trade has exactly one open demo, and no shop a buyer can reach is named "test".
--
-- Only these three slugs, only where they are still open, safe to run twice.

begin;

update shops set retired_at = now()
 where slug in ('shop-62a33', 'shop-0798d', 'shop-dfccd')
   and retired_at is null;

commit;

select slug, handle, name, template, (retired_at is not null) as retired
  from shops where slug in ('shop-62a33','shop-0798d','shop-dfccd') order by slug;

-- one open demo per trade, and the count of what is still open
select count(*) filter (where retired_at is null) as open_demos, count(*) as all_rows from shops;
select template, count(*) filter (where retired_at is null) as open_now from shops group by template order by template;
