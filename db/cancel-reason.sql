/* An optional cancellation reason (main, 2026-12-15): one short skippable line in the cancel flow,
   shown on the owner's paid-cancel row so he decides with a reason in front of him. Optional is the
   condition — a required reason is a wall in front of cancelling.
   Also moves the shop's phone and WhatsApp out of the money line into their own block; that part is
   client-side only and lives in track.html.
   Depends on db/booking-paid-cancel.sql (applied) and db/rental-cancel.sql (queued). */
begin;

alter table public.bookings add column if not exists cancel_reason text;
alter table public.rental_bookings add column if not exists cancel_reason text;

/* the reason is a new parameter, so the old three-argument versions go */
drop function if exists public.booking_cancel(text, text, text);
drop function if exists public.rental_cancel(text, text, text);

CREATE OR REPLACE FUNCTION public.booking_cancel(p_code text, p_phone text, p_slug text DEFAULT NULL::text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$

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
     and norm_phone(phone) = norm_phone(v_phone)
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
  /* حجز مدفوع بيتلغي زي أي حجز، بس الفلوس بتبقى سؤال مفتوح لصاحب المحل: بنعلّم الحجز
     «ملغي بعد الدفع» عشان يظهر في قايمة لوحده لحد ما يقرر. العلامة على الحجز نفسه،
     فإلغاء وترجيع وإلغاء تاني ما بيعملوش عد مكرر. */
  update bookings set status = 'cancelled',
    paid_cancel = coalesce(b.paid,false),
    paid_cancel_at = case when coalesce(b.paid,false) then now() else null end,
    paid_cancel_done_at = null,
    cancel_reason = left(nullif(trim(coalesce(p_reason,'')),''),200)
   where id = b.id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$
;

CREATE OR REPLACE FUNCTION public.rental_cancel(p_code text, p_phone text, p_slug text DEFAULT NULL::text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b rental_bookings%rowtype; v_phone text; v_slug text; v_key text; v_hits int;
begin
  v_phone := regexp_replace(coalesce(p_phone,''),'[^0-9]','','g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return jsonb_build_object('ok',false,'error','code'); end if;
  v_slug := nullif(trim(coalesce(p_slug,'')),'');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return jsonb_build_object('ok',false,'error','not_found'); end if;
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from rental_bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  if v_key is not null then
    select count(*) into v_hits from booking_lookup_hits where slug = v_key and kind = 'rcancel' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok',false,'error','busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (v_key, 'rcancel');
  end if;
  select * into b from rental_bookings
   where upper(code) = upper(trim(p_code)) and norm_phone(phone) = norm_phone(v_phone)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if coalesce(b.status,'') not in ('new','confirmed') then return jsonb_build_object('ok',false,'error','status'); end if;
  if b.d_from is null or b.d_from <= (now() at time zone 'Africa/Cairo')::date then return jsonb_build_object('ok',false,'error','started'); end if;
  update rental_bookings set status = 'cancelled',
    paid_cancel = coalesce(b.paid,false),
    paid_cancel_at = case when coalesce(b.paid,false) then now() else null end,
    paid_cancel_done_at = null,
    cancel_reason = left(nullif(trim(coalesce(p_reason,'')),''),200)
   where id = b.id;
  return jsonb_build_object('ok',true,'status','cancelled');
end $function$;

CREATE OR REPLACE FUNCTION public.booking_paid_cancels(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare out jsonb;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return null; end if;
  select coalesce(jsonb_agg(x.j order by x.at desc nulls last), '[]'::jsonb) into out from (
    select b.paid_cancel_at as at, jsonb_build_object(
      'kind','booking','id',b.id,'code',b.code,'customer',b.customer,'phone',b.phone,
      'date',b.b_date,'time',b.b_time,'total',b.total,'service',b.service_name,
      'reason',b.cancel_reason,'at',b.paid_cancel_at) as j
      from bookings b where b.slug = p_slug and b.paid_cancel and b.paid_cancel_done_at is null
    union all
    select r.paid_cancel_at as at, jsonb_build_object(
      'kind','rental','id',r.id,'code',r.code,'customer',r.customer,'phone',r.phone,
      'date',r.d_from,'to',r.d_to,'time',null,'total',r.total,
      'service',coalesce((select p.name from products p where p.id = r.product_id),''),
      'reason',r.cancel_reason,'at',r.paid_cancel_at) as j
      from rental_bookings r where r.slug = p_slug and r.paid_cancel and r.paid_cancel_done_at is null
  ) x;
  return out;
end $function$;

/* the customer's page calls both cancels anonymously; the queue stays owner-only */
revoke all on function public.booking_cancel(text,text,text,text) from public;
grant execute on function public.booking_cancel(text,text,text,text) to anon, authenticated;
revoke all on function public.rental_cancel(text,text,text,text) from public;
grant execute on function public.rental_cancel(text,text,text,text) to anon, authenticated;

/* After applying:
   select count(*) from bookings where cancel_reason is not null;
   select proname, pg_get_function_arguments(oid) from pg_proc where proname in ('booking_cancel','rental_cancel');
*/
commit;
