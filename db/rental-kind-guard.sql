-- حارس الإيجار (2026-12-09): rental_book بيقبل بس محل kind='rental'. النسخة القديمة في bak.fn_20261209v6.
create schema if not exists bak;

create table if not exists bak.fn_20261209v6 as
select p.proname, pg_get_functiondef(p.oid) as def
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname = 'rental_book';

CREATE OR REPLACE FUNCTION public.rental_book(p_slug text, p_unit bigint, p_from date, p_to date, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_price numeric; v_min int; v_nights int; v_total numeric; v_code text; v_id bigint; v_today date := (now() at time zone 'Africa/Cairo')::date; v_busy_from date; v_busy_to date; v_shop_hits int; v_phone_hits int;
begin
  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce((select kind from shops where slug = p_slug),'order') <> 'rental' then
    return jsonb_build_object('ok', false, 'error', 'wrong_kind', 'kind', coalesce((select kind from shops where slug = p_slug),'order'));
  end if;
  if p_slug is null or p_unit is null or p_from is null or p_to is null then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  select price, coalesce(min_days,1) into v_price, v_min from products where id = p_unit and slug = p_slug and active;
  if v_price is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if p_from < v_today then return jsonb_build_object('ok', false, 'error', 'past'); end if;
  if p_to <= p_from then return jsonb_build_object('ok', false, 'error', 'range'); end if;
  v_nights := p_to - p_from;
  if v_nights > 365 then return jsonb_build_object('ok', false, 'error', 'range'); end if;
  if v_nights < v_min then return jsonb_build_object('ok', false, 'error', 'min_days', 'min_days', v_min); end if;
  if length(coalesce(trim(p_phone),'')) < 7 then return jsonb_build_object('ok', false, 'error', 'phone'); end if;
  select count(*) into v_shop_hits from rental_bookings where slug = p_slug and created_at > now() - interval '1 hour';
  if v_shop_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
  select count(*) into v_phone_hits from rental_bookings where slug = p_slug and phone = left(coalesce(trim(p_phone),''),30) and created_at > now() - interval '10 minutes';
  if v_phone_hits >= 4 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
  perform pg_advisory_xact_lock(hashtext('rental:' || p_slug || ':' || p_unit::text)::bigint);
  select d_from, d_to into v_busy_from, v_busy_to from rental_bookings where slug = p_slug and product_id = p_unit and status in ('new','confirmed','blocked') and d_from < p_to and d_to > p_from order by d_from limit 1;
  if found then return jsonb_build_object('ok', false, 'error', 'booked', 'busy_from', v_busy_from, 'busy_to', v_busy_to); end if;
  v_total := v_price * v_nights;
  v_code := upper(substr(md5(random()::text), 1, 6));
  insert into rental_bookings(slug, product_id, code, customer, phone, notes, d_from, d_to, nights, total, status) values (p_slug, p_unit, v_code, left(coalesce(p_customer,''),120), left(coalesce(p_phone,''),30), left(coalesce(p_notes,''),1000), p_from, p_to, v_nights, v_total, 'new') returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id, 'code', v_code, 'nights', v_nights, 'total', v_total, 'd_from', p_from, 'd_to', p_to, 'status', 'new');
end $function$;

do $do$ begin
  if position('wrong_kind' in (select pg_get_functiondef(p.oid) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='rental_book')) = 0 then
    raise exception 'guard missing in rental_book';
  end if;
end $do$;

select p.proname, (position('wrong_kind' in pg_get_functiondef(p.oid))>0) as has_guard
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in ('order_create','order_create_checked','booking_create','booking_create_multi','rental_book')
order by 1;
