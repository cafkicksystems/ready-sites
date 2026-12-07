-- 2026-12-08 — deleted shops keep their orders.
-- Mazen's decision (Dec 8, via main): "A deleted shop's orders: archive, never delete."
-- Before: shop_delete removed the shop and its orders, so a paying customer's history vanished
-- the moment an owner closed his shop. Now the orders are copied to orders_archive with the shop
-- name and the deletion time, then the shop is deleted as before.
-- The archive is service-role only (RLS on, no policies): no public and no owner read path.

create table if not exists orders_archive (
  id bigint,
  slug text,
  code text,
  customer text,
  phone text,
  address text,
  notes text,
  items jsonb,
  total numeric,
  status text,
  created_at timestamptz,
  status_at timestamptz,
  fee numeric,
  area text,
  when_at timestamptz,
  when_text text,
  discount numeric,
  coupon text,
  shop_slug text,
  shop_name text,
  archived_from_id bigint,
  deleted_at timestamptz not null default now()
);
alter table orders_archive enable row level security;
create index if not exists orders_archive_code_idx on orders_archive (code);
create index if not exists orders_archive_shop_idx on orders_archive (shop_slug, deleted_at);

-- keep the old function text for a rollback
create schema if not exists bak;
create table if not exists bak.fn_20261208 (name text primary key, def text);
insert into bak.fn_20261208 (name, def)
  select 'shop_delete', pg_get_functiondef(p.oid) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname = 'shop_delete'
  on conflict (name) do nothing;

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
                              shop_slug, shop_name, archived_from_id)
    select id, slug, code, customer, phone, address, notes, items, total, status,
           created_at, status_at, fee, area, when_at, when_text, discount, coupon,
           p_slug, s.name, id
      from orders where slug = p_slug;
  delete from orders where slug = p_slug;
  delete from bookings where slug = p_slug;
  delete from products where slug = p_slug;
  delete from shops where slug = p_slug;
  return true;
end $function$;
