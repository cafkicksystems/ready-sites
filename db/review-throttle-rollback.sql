-- Rollback for db/review-throttle.sql: restores the two review functions exactly as they
-- were before the throttle (no booking_lookup_hits call at all).

CREATE OR REPLACE FUNCTION public.review_create_booking(p_slug text, p_code text, p_phone text, p_rating integer, p_text text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings; v_ph text := regexp_replace(coalesce(p_phone,''),'\D','','g');
begin
  if p_rating is null or p_rating < 1 or p_rating > 5 then return jsonb_build_object('ok',false,'error','rating'); end if;
  select * into b from bookings where slug = p_slug and code = upper(trim(coalesce(p_code,''))) limit 1;
  if b.id is null then return jsonb_build_object('ok',false,'error','order'); end if;
  if norm_phone(b.phone) is distinct from norm_phone(v_ph) then return jsonb_build_object('ok',false,'error','order'); end if;
  if coalesce(b.status,'new') = 'cancelled' then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if (b.b_date + coalesce(nullif(b.b_time,'')::time,'00:00'::time)) > (now() at time zone 'Africa/Cairo')
     then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if exists (select 1 from reviews where slug = p_slug and booking_id = b.id) then return jsonb_build_object('ok',false,'error','exists'); end if;
  insert into reviews(slug, booking_id, code, phone, name, rating, text)
  values (p_slug, b.id, b.code, left(v_ph,20), left(coalesce(b.customer,''),120), p_rating, left(coalesce(p_text,''),600));
  return jsonb_build_object('ok',true,'rating',p_rating);
end $function$;

CREATE OR REPLACE FUNCTION public.review_create_rental(p_slug text, p_code text, p_phone text, p_rating integer, p_text text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r rental_bookings; v_ph text := regexp_replace(coalesce(p_phone,''),'\D','','g');
begin
  if p_rating is null or p_rating < 1 or p_rating > 5 then return jsonb_build_object('ok',false,'error','rating'); end if;
  select * into r from rental_bookings where slug = p_slug and code = upper(trim(coalesce(p_code,''))) limit 1;
  if r.id is null then return jsonb_build_object('ok',false,'error','order'); end if;
  if norm_phone(r.phone) is distinct from norm_phone(v_ph) then return jsonb_build_object('ok',false,'error','order'); end if;
  if coalesce(r.status,'new') = 'cancelled' then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if coalesce(r.d_to, r.d_from) >= (now() at time zone 'Africa/Cairo')::date
     then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if exists (select 1 from reviews where slug = p_slug and rental_id = r.id) then return jsonb_build_object('ok',false,'error','exists'); end if;
  insert into reviews(slug, rental_id, code, phone, name, rating, text)
  values (p_slug, r.id, r.code, left(v_ph,20), left(coalesce(r.customer,''),120), p_rating, left(coalesce(p_text,''),600));
  return jsonb_build_object('ok',true,'rating',p_rating);
end $function$;
