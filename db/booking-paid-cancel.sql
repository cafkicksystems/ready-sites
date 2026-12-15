/* A paid booking the customer cancels is not just "cancelled": the money is an open question for
   the shop owner. Main's rule, 2026-12-15: keep the customer's self-cancel, but never lose money
   quietly.
   - bookings.paid_cancel marks a cancellation that happened while the booking was paid; it is a
     per-row flag, so un-cancel and re-cancel cannot double count.
   - booking_paid_cancels returns the owner's queue: only his own shop, only unresolved rows.
   - booking_paid_cancel_done resolves one row, idempotent (a second call returns false).
   - An unpaid cancellation never sets the flag.
   The payment record itself is not touched.
   Apply in one transaction. Checks at the bottom. */
begin;

alter table public.bookings add column if not exists paid_cancel boolean not null default false;
alter table public.bookings add column if not exists paid_cancel_at timestamptz;
alter table public.bookings add column if not exists paid_cancel_done_at timestamptz;

CREATE OR REPLACE FUNCTION public.booking_cancel(p_code text, p_phone text, p_slug text DEFAULT NULL::text)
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
    paid_cancel_done_at = null
   where id = b.id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$
;

CREATE OR REPLACE FUNCTION public.booking_status(p_slug text, p_id bigint, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings; s shops; v_set jsonb; v_cap int; v_heads int; v_taken int; v_staffs int;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return jsonb_build_object('ok',false,'error','auth'); end if;
  if p_status not in ('new','confirmed','done','cancelled','no_show') then return jsonb_build_object('ok',false,'error','status'); end if;
  select * into b from bookings where id = p_id and slug = p_slug;
  if b.id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  /* رجوع حجز ملغي (أو لم يحضر) للسعة بياخد رؤوس تاني: لازم نتأكد إن المكان لسه فاضي،
     لأن حجز تاني ممكن يكون خد السعة في الوقت ده بعد ما الحجز ده اتلغى */
  if p_status in ('new','confirmed') and coalesce(b.status,'') not in ('new','confirmed') then
    select * into s from shops where slug = p_slug;
    v_set := booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb);
    v_cap := greatest(coalesce((v_set->>'capacity')::int,1),1);
    perform pg_advisory_xact_lock(hashtext('booking:'||p_slug||':'||b.b_date::text)::bigint);
    v_staffs := jsonb_array_length(coalesce(v_set->'staff','[]'::jsonb));
    select coalesce(sum(coalesce(x.party_size,1)),0)::int into v_heads from bookings x
     where x.slug = p_slug and x.id <> b.id and x.b_date = b.b_date and x.status in ('new','confirmed')
       and (x.b_time::time) < (b.b_time::time + (b.dur_min||' minutes')::interval)
       and (x.b_time::time + (x.dur_min||' minutes')::interval) > b.b_time::time;
    if b.staff_id is not null and b.staff_id <> '' then
      select count(*) into v_taken from bookings x
       where x.slug = p_slug and x.id <> b.id and x.b_date = b.b_date and x.status in ('new','confirmed')
         and x.staff_id = b.staff_id
         and (x.b_time::time) < (b.b_time::time + (b.dur_min||' minutes')::interval)
         and (x.b_time::time + (x.dur_min||' minutes')::interval) > b.b_time::time;
      if v_taken >= 1 then return jsonb_build_object('ok',false,'error','full','why','staff'); end if;
    end if;
    if v_staffs > 0 then v_cap := least(v_cap, v_staffs); end if;
    if v_heads + coalesce(b.party_size,1) > v_cap then
      return jsonb_build_object('ok',false,'error','full','why',case when v_staffs>0 then 'staff' else 'cap' end,'free',greatest(v_cap-v_heads,0));
    end if;
  end if;
  /* «تم» معناها الخدمة اتعملت والفلوس اتاخدت في المحل — بنعلّمها مدفوعة افتراضيًا،
     وصاحب المحل يقدر يقلبها «لم يُدفع» بضغطة لو الحالة غير كده */
  update bookings set status = p_status,
    paid = case when p_status = 'done' and coalesce(b.status,'') <> 'done' and b.paid is null then true else paid end,
    paid_cancel = case when p_status = 'cancelled' then (paid_cancel or coalesce(b.paid,false)) else false end,
    paid_cancel_at = case when p_status = 'cancelled' then coalesce(paid_cancel_at, case when coalesce(b.paid,false) then now() else null end) else null end,
    paid_cancel_done_at = case when p_status = 'cancelled' then paid_cancel_done_at else null end
   where id = p_id and slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'status',p_status);
end $function$
;

CREATE OR REPLACE FUNCTION public.booking_paid_cancels(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare out jsonb;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return null; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', x.id, 'code', x.code, 'customer', x.customer, 'phone', x.phone,
      'date', x.b_date, 'time', x.b_time, 'total', x.total,
      'service', x.service_name, 'staff', x.staff_name, 'at', x.paid_cancel_at
    ) order by x.paid_cancel_at desc nulls last), '[]'::jsonb)
    into out
    from bookings x
   where x.slug = p_slug and x.paid_cancel and x.paid_cancel_done_at is null;
  return out;
end $function$;

CREATE OR REPLACE FUNCTION public.booking_paid_cancel_done(p_slug text, p_id bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  update bookings set paid_cancel_done_at = now()
   where id = p_id and slug = p_slug and paid_cancel and paid_cancel_done_at is null;
  return found;
end $function$;

/* The two new functions are owner-only: no anonymous execute, only a signed-in owner, and the
   body already refuses anyone who does not own the shop. */
revoke all on function public.booking_paid_cancels(text) from public, anon;
revoke all on function public.booking_paid_cancel_done(text,bigint) from public, anon;
grant execute on function public.booking_paid_cancels(text) to authenticated;
grant execute on function public.booking_paid_cancel_done(text,bigint) to authenticated;

/* After applying:
   select count(*) from bookings where paid_cancel and paid_cancel_done_at is null;  -- the queue
   select count(*) from bookings where paid_cancel and status <> 'cancelled';        -- must be 0
*/
commit;
