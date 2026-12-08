-- Every booking lookup is counted, including the ones that leave the slug out. The 3-argument
-- functions counted a lookup only once a shop was known; a lookup with no slug and a code that
-- matches no booking stayed uncounted, so dropping the slug made the throttle disappear. Now a
-- code that exists pins the lookup to its own shop, and a code that matches nothing is counted in
-- one shared '(no-shop)' bucket with the same 60 an hour - but only after the match has already
-- failed, so a real lookup never spends that allowance. The answer stays the same either way.
--
-- Old links keep working: p_slug still defaults to null.

drop function if exists public.booking_cancel(text, text, text);
create or replace function public.booking_cancel(p_code text, p_phone text, p_slug text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$

declare b bookings%rowtype; v_phone text; v_start timestamp; v_slug text; v_key text; v_hits int;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then
    return jsonb_build_object('ok', false, 'error', 'code');
  end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  /* A lookup with no slug still has to be counted. A code that exists pins it to its own shop;
     a code that matches nothing goes into one shared bucket, so leaving the slug out is never
     cheaper than sending it. */
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  if v_key is not null then
    select count(*) into v_hits from booking_lookup_hits
      where slug = v_key and kind = 'cancel' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (v_key, 'cancel');
  end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then
    /* No shop was known and nothing matched. Count the guess now, not before the match, so a real
       customer opening an old link never spends this shared allowance. */
    if v_key is null then
      select count(*) into v_hits from booking_lookup_hits
        where slug = '(no-shop)' and kind = 'cancel' and at > now() - interval '1 hour';
      if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
      delete from booking_lookup_hits where at < now() - interval '2 hours';
      insert into booking_lookup_hits(slug, kind) values ('(no-shop)', 'cancel');
    end if;
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if b.status not in ('new','confirmed') then return jsonb_build_object('ok', false, 'error', 'status'); end if;
  v_start := (b.b_date::text || ' ' || coalesce(b.b_time,'00:00'))::timestamp;
  if v_start <= (now() at time zone 'Africa/Cairo') then return jsonb_build_object('ok', false, 'error', 'past'); end if;
  update bookings set status = 'cancelled' where id = b.id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$;


drop function if exists public.booking_track(text, text, text);
create or replace function public.booking_track(p_code text, p_phone text, p_slug text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$

declare b bookings%rowtype; s shops%rowtype; v_phone text; v_start timestamp; v_slug text; v_key text; v_hits int;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return null; end if;
  /* A lookup with no slug still has to be counted. A code that exists pins it to its own shop;
     a code that matches nothing goes into one shared bucket, so leaving the slug out is never
     cheaper than sending it. */
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  if v_key is not null then
    select count(*) into v_hits from booking_lookup_hits
      where slug = v_key and kind = 'track' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (v_key, 'track');
  end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then
    /* Counted only after a failed match, so a real lookup never spends this shared allowance. */
    if v_key is null then
      select count(*) into v_hits from booking_lookup_hits
        where slug = '(no-shop)' and kind = 'track' and at > now() - interval '1 hour';
      if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
      delete from booking_lookup_hits where at < now() - interval '2 hours';
      insert into booking_lookup_hits(slug, kind) values ('(no-shop)', 'track');
    end if;
    return null;
  end if;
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
