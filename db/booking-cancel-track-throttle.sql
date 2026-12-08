-- Booking lookups (track and cancel) get the same per-shop throttle booking_create has, and they now
-- say which shop they are for: p_slug. A lookup can only reach a booking that belongs to that shop, and
-- a miss answers exactly the same whether the code does not exist, the phone is wrong, or the slug is
-- the wrong shop's.
--
-- Why a table: a throttle has to count the misses too, and nothing else in the schema holds an attempt
-- that did not turn into a row. This table is additive, private (RLS on, no policies, no grants) and
-- pruned inside the same calls that write to it.

create table if not exists public.booking_lookup_hits (
  id bigserial primary key,
  slug text not null,
  kind text not null,
  at timestamptz not null default now()
);
create index if not exists booking_lookup_hits_lookup on public.booking_lookup_hits (slug, kind, at desc);
alter table public.booking_lookup_hits enable row level security;
revoke all on public.booking_lookup_hits from anon, authenticated;

-- The 2-argument versions are replaced, not overloaded: a create-or-replace with an extra defaulted
-- argument would leave the old, unthrottled one callable. p_slug defaults to null so an old client
-- that does not send it still works.
drop function if exists public.booking_cancel(text, text);
create or replace function public.booking_cancel(p_code text, p_phone text, p_slug text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare b bookings%rowtype; v_phone text; v_start timestamp; v_slug text; v_hits int;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then
    return jsonb_build_object('ok', false, 'error', 'code');
  end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if v_slug is null then
    select slug into v_slug from bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
  end if;
  if v_slug is not null then
    select count(*) into v_hits from booking_lookup_hits
      where slug = v_slug and kind = 'cancel' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (v_slug, 'cancel');
  end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if b.status not in ('new','confirmed') then return jsonb_build_object('ok', false, 'error', 'status'); end if;
  v_start := (b.b_date::text || ' ' || coalesce(b.b_time,'00:00'))::timestamp;
  if v_start <= (now() at time zone 'Africa/Cairo') then return jsonb_build_object('ok', false, 'error', 'past'); end if;
  update bookings set status = 'cancelled' where id = b.id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$;

drop function if exists public.booking_track(text, text);
create or replace function public.booking_track(p_code text, p_phone text, p_slug text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare b bookings%rowtype; s shops%rowtype; v_phone text; v_start timestamp; v_slug text; v_hits int;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return null; end if;
  if v_slug is null then
    select slug into v_slug from bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
  end if;
  if v_slug is not null then
    select count(*) into v_hits from booking_lookup_hits
      where slug = v_slug and kind = 'track' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (v_slug, 'track');
  end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then return null; end if;
  select * into s from shops where slug = b.slug;
  v_start := (b.b_date::text || ' ' || coalesce(b.b_time,'00:00'))::timestamp;
  return jsonb_build_object(
    'code', b.code, 'status', b.status, 'created_at', b.created_at,
    'date', b.b_date, 'time', b.b_time, 'dur_min', b.dur_min,
    'service_name', b.service_name, 'items', coalesce(b.items, '[]'::jsonb),
    'staff_name', b.staff_name, 'total', b.total, 'notes', b.notes,
    'cancellable', (b.status in ('new','confirmed') and v_start > (now() at time zone 'Africa/Cairo')),
    'shop', jsonb_build_object('name', s.name, 'slug', s.slug, 'handle', s.handle,
                               'phone', s.phone, 'whatsapp', s.whatsapp,
                               'currency', s.currency, 'address', s.address)
  );
end $function$;

grant execute on function public.booking_cancel(text, text, text) to anon, authenticated;
grant execute on function public.booking_track(text, text, text) to anon, authenticated;
notify pgrst, 'reload schema';
