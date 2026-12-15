/* Rentals get the same customer-side cancel appointments have (main, 2026-12-15): a customer who
   books a flat or a car must be able to get out himself, and the dates must really come back.
   Depends on db/booking-paid-cancel.sql, which is already applied: it added the paid_cancel
   columns to bookings and the queue functions this file extends.
   - rental_bookings gets the same three paid-cancel columns.
   - rental_cancel: new or confirmed only, never once the stay has started, throttled like
     booking_cancel. Cancelling moves the row out of the statuses rental_public counts, so the
     dates become bookable again — that is the thing to prove, not the status change.
   - booking_paid_cancels returns ONE queue for both kinds, each row tagged with its kind.
   - booking_paid_cancel_done resolves a row in the right table, idempotent.
   Apply in one transaction; checks at the bottom. */
begin;

alter table public.rental_bookings add column if not exists paid_cancel boolean not null default false;
alter table public.rental_bookings add column if not exists paid_cancel_at timestamptz;
alter table public.rental_bookings add column if not exists paid_cancel_done_at timestamptz;

CREATE OR REPLACE FUNCTION public.rental_status(p_slug text, p_id bigint, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  if coalesce(p_status,'') not in ('new','confirmed','cancelled') then return false; end if;
  update rental_bookings
     set status = p_status,
         paid = case when p_status = 'confirmed' and paid is null then true else paid end,
         paid_cancel = case when p_status = 'cancelled' then (paid_cancel or coalesce(paid,false)) else false end,
         paid_cancel_at = case when p_status = 'cancelled' then coalesce(paid_cancel_at, case when coalesce(paid,false) then now() else null end) else null end,
         paid_cancel_done_at = case when p_status = 'cancelled' then paid_cancel_done_at else null end
   where id = p_id and slug = p_slug and status <> 'blocked';
  return found;
end $function$
;

CREATE OR REPLACE FUNCTION public.rental_cancel(p_code text, p_phone text, p_slug text DEFAULT NULL::text)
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
    paid_cancel_done_at = null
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
      'date',b.b_date,'time',b.b_time,'total',b.total,'service',b.service_name,'at',b.paid_cancel_at) as j
      from bookings b where b.slug = p_slug and b.paid_cancel and b.paid_cancel_done_at is null
    union all
    select r.paid_cancel_at as at, jsonb_build_object(
      'kind','rental','id',r.id,'code',r.code,'customer',r.customer,'phone',r.phone,
      'date',r.d_from,'to',r.d_to,'time',null,'total',r.total,
      'service',coalesce((select p.name from products p where p.id = r.product_id),''),'at',r.paid_cancel_at) as j
      from rental_bookings r where r.slug = p_slug and r.paid_cancel and r.paid_cancel_done_at is null
  ) x;
  return out;
end $function$;

/* the two-argument resolver from db/booking-paid-cancel.sql is replaced, not overloaded:
   leaving both would make an RPC call by name ambiguous */
drop function if exists public.booking_paid_cancel_done(text,bigint);

CREATE OR REPLACE FUNCTION public.booking_paid_cancel_done(p_slug text, p_id bigint, p_kind text DEFAULT 'booking')
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  if coalesce(p_kind,'booking') = 'rental' then
    update rental_bookings set paid_cancel_done_at = now()
     where id = p_id and slug = p_slug and paid_cancel and paid_cancel_done_at is null;
  else
    update bookings set paid_cancel_done_at = now()
     where id = p_id and slug = p_slug and paid_cancel and paid_cancel_done_at is null;
  end if;
  return found;
end $function$;

/* rental_cancel is called by the customer's track page, so it stays anonymous like
   booking_cancel; everything else here is owner-only. */
revoke all on function public.rental_cancel(text,text,text) from public;
grant execute on function public.rental_cancel(text,text,text) to anon, authenticated;
revoke all on function public.rental_status(text,bigint,text) from public, anon;
grant execute on function public.rental_status(text,bigint,text) to authenticated;
revoke all on function public.booking_paid_cancel_done(text,bigint,text) from public, anon;
grant execute on function public.booking_paid_cancel_done(text,bigint,text) to authenticated;

/* After applying:
   select count(*) from rental_bookings where paid_cancel and paid_cancel_done_at is null;
   select count(*) from rental_bookings where paid_cancel and status <> 'cancelled';  -- must be 0
*/
commit;
