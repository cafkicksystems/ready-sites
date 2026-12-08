-- 2026-12-08 — a customer can look up and cancel a booking.
--
-- Why: a booking ends with a code on the confirmation sheet and nothing else.
-- order_track reads orders only, so a customer who books an appointment has no
-- page to check it, move it or cancel it. This adds the two public functions a
-- booking status page needs, modelled on order_track: the booking code plus the
-- last four digits of the phone the booking was made with.
--
-- Rules:
--   * code must be >= 4 chars and the phone must contribute 4 digits, like order_track
--   * cancellable only while the booking is new or confirmed AND still in the future
--     (b_date/b_time are Cairo wall-clock, so compare against Cairo time)
--   * cancelling sets status = 'cancelled'; nothing is deleted

create or replace function public.booking_track(p_code text, p_phone text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare b bookings%rowtype; s shops%rowtype; v_phone text; v_start timestamp;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4)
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

create or replace function public.booking_cancel(p_code text, p_phone text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare b bookings%rowtype; v_phone text; v_start timestamp;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then
    return jsonb_build_object('ok', false, 'error', 'code');
  end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4)
   order by created_at desc limit 1;
  if b.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if b.status not in ('new','confirmed') then return jsonb_build_object('ok', false, 'error', 'status'); end if;
  v_start := (b.b_date::text || ' ' || coalesce(b.b_time,'00:00'))::timestamp;
  if v_start <= (now() at time zone 'Africa/Cairo') then return jsonb_build_object('ok', false, 'error', 'past'); end if;
  update bookings set status = 'cancelled' where id = b.id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$;

grant execute on function public.booking_track(text, text) to anon, authenticated;
grant execute on function public.booking_cancel(text, text) to anon, authenticated;
