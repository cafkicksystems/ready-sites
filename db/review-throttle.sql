-- review lookups: throttle wrong code+phone guesses like every sibling function does.
--
-- Before: review_create_booking and review_create_rental accepted unlimited wrong
-- attempts. Every other public function that takes a code and a phone (booking_track,
-- rental_track, order_track, booking_cancel, rental_cancel) counts misses at 60 an hour
-- per shop, and review_create counts 10 an hour per code. These two were the only
-- unthrottled oracle for "does this code+phone pair exist".
--
-- After: the match runs first, then a miss is counted under kind = 'review-guess' per
-- shop, 60 an hour, exactly like booking_track. A customer who types his own code and
-- phone right is served before the counter is ever read, so someone else's guessing
-- can never lock him out; only further guesses get 'busy'.
--
-- The client already handles 'busy': the tracking page shows the same "too many tries"
-- line for a review as it does for a lookup, so nothing changes in the UI.

begin;

CREATE OR REPLACE FUNCTION public.review_create_booking(p_slug text, p_code text, p_phone text, p_rating integer, p_text text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings; v_ph text := regexp_replace(coalesce(p_phone,''),'\D','','g'); v_hits int;
begin
  if p_rating is null or p_rating < 1 or p_rating > 5 then return jsonb_build_object('ok',false,'error','rating'); end if;
  select * into b from bookings where slug = p_slug and code = upper(trim(coalesce(p_code,''))) limit 1;
  if b.id is null or norm_phone(b.phone) is distinct from norm_phone(v_ph) then
    /* العدّاد على المحاولة الغلط بس، زي booking_track: المطابقة بتحصل الأول،
       فالعميل اللي كوده ورقمه صح بيدخل على طول ومايتقفلش بسبة محاولات حد تاني */
    select count(*) into v_hits from booking_lookup_hits where slug = p_slug and kind = 'review-guess' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok',false,'error','busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (p_slug, 'review-guess');
    return jsonb_build_object('ok',false,'error','order');
  end if;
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
declare r rental_bookings; v_ph text := regexp_replace(coalesce(p_phone,''),'\D','','g'); v_hits int;
begin
  if p_rating is null or p_rating < 1 or p_rating > 5 then return jsonb_build_object('ok',false,'error','rating'); end if;
  select * into r from rental_bookings where slug = p_slug and code = upper(trim(coalesce(p_code,''))) limit 1;
  if r.id is null or norm_phone(r.phone) is distinct from norm_phone(v_ph) then
    select count(*) into v_hits from booking_lookup_hits where slug = p_slug and kind = 'review-guess' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok',false,'error','busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (p_slug, 'review-guess');
    return jsonb_build_object('ok',false,'error','order');
  end if;
  if coalesce(r.status,'new') = 'cancelled' then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if coalesce(r.d_to, r.d_from) >= (now() at time zone 'Africa/Cairo')::date
     then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if exists (select 1 from reviews where slug = p_slug and rental_id = r.id) then return jsonb_build_object('ok',false,'error','exists'); end if;
  insert into reviews(slug, rental_id, code, phone, name, rating, text)
  values (p_slug, r.id, r.code, left(v_ph,20), left(coalesce(r.customer,''),120), p_rating, left(coalesce(p_text,''),600));
  return jsonb_build_object('ok',true,'rating',p_rating);
end $function$;

-- Checks to run after applying, in the same transaction:
--   1. select proname, pg_get_function_identity_arguments(oid) from pg_proc
--        where proname in ('review_create_booking','review_create_rental');
--      -> one row each, same signatures as before, so no caller breaks.
--   2. On a test shop: 60 wrong code+phone attempts return {'ok':false,'error':'order'},
--      the 61st returns {'ok':false,'error':'busy'}, and a correct code+phone still
--      returns a rating result (not 'busy') after those 60 misses.

commit;
