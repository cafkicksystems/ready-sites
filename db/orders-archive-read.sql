-- 2026-12-08 — archived orders, readable by the owner who deleted the shop.
--
-- db/order-archive.sql already copies a deleted shop's orders into orders_archive,
-- but nothing can read them: the shop row is gone, so there is no owner link.
-- This adds the missing piece:
--   * orders_archive.owner_user, filled when the shop is deleted
--   * shop_delete rewritten to record it
--   * shop_orders_archive(), which returns ONLY the caller's own archived orders
--
-- Backfill: rows archived before this migration have no owner_user. They stay in
-- the table (nothing is lost) but no owner can read them; they are service-role only.

alter table orders_archive add column if not exists owner_user uuid;
create index if not exists orders_archive_owner_idx on orders_archive (owner_user, deleted_at desc);

create or replace function public.shop_delete(p_slug text, p_confirm text)
returns boolean language plpgsql security definer set search_path to 'public' as $function$
declare s shops;
begin
  if auth.uid() is null then return false; end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s is null then return false; end if;
  if trim(coalesce(p_confirm,'')) <> trim(coalesce(s.name,'')) then return false; end if;
  insert into orders_archive (id, slug, code, customer, phone, address, notes, items, total, status,
                              created_at, status_at, fee, area, when_at, when_text, discount, coupon,
                              shop_slug, shop_name, owner_user, archived_from_id)
    select id, slug, code, customer, phone, address, notes, items, total, status,
           created_at, status_at, fee, area, when_at, when_text, discount, coupon,
           p_slug, s.name, s.owner_user, id
      from orders where slug = p_slug;
  delete from orders where slug = p_slug;
  delete from bookings where slug = p_slug;
  delete from products where slug = p_slug;
  delete from shops where slug = p_slug;
  return true;
end $function$;

-- The owner's own archive: one row per archived order, newest deletion first.
create or replace function public.shop_orders_archive(p_limit integer default 200)
returns jsonb language sql security definer set search_path to 'public' as $function$
  select coalesce(jsonb_agg(x order by x.deleted_at desc), '[]'::jsonb)
  from (
    select code, customer, phone, total, status, created_at, deleted_at,
           shop_name, shop_slug,
           coalesce(items, '[]'::jsonb) as items
      from orders_archive
     where owner_user = auth.uid()
     order by deleted_at desc
     limit greatest(1, least(coalesce(p_limit, 200), 500))
  ) x;
$function$;

revoke all on function public.shop_orders_archive(integer) from public;
grant execute on function public.shop_orders_archive(integer) to authenticated;
