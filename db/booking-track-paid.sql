-- العمود نفسه هو الحقيقة: null يعني محدش سجّل، و«صفحة التتبع» كانت بتحوّله true
-- فالعميل اللي مدفعش كان بيقرا «متسجل إنه متدفع»، والملغي غير المدفوع كان بياخد سطر فلوس.
CREATE OR REPLACE FUNCTION public.booking_track(p_code text, p_phone text, p_slug text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 declare b bookings%rowtype; s shops%rowtype; v_phone text; v_start timestamp; v_slug text; v_key text; v_hits int;
 begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return null; end if;
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and norm_phone(phone) = norm_phone(v_phone)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then
    /* العدّاد على المحاولة الغلط بس، زي rental_track: الحجز الصح مايستهلكش رصيد المحل */
    if v_key is not null then
      select count(*) into v_hits from booking_lookup_hits where slug = v_key and kind = 'track' and at > now() - interval '1 hour';
      if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
      delete from booking_lookup_hits where at < now() - interval '2 hours';
      insert into booking_lookup_hits(slug, kind) values (v_key, 'track');
    else
      /* سلة (no-shop) مشتركة بين كل المحلات: اللي بيحرقها بيقفل البحث من غير slug للكل ساعة،
         فكل لينك بيعمله المنتج لازم ياخد slug المحل معاه. */
      select count(*) into v_hits from booking_lookup_hits where slug = '(no-shop)' and kind = 'track' and at > now() - interval '1 hour';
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
   'party_size', b.party_size, 'paid', b.paid, 'refunded', (b.refunded_at is not null),
   'service_name', b.service_name,
   'service_name_en', coalesce(nullif(b.service_name_en,''), (select p.name_en from products p where p.id = b.product_id), ''),
   'items', coalesce(b.items, '[]'::jsonb), 'staff_name', b.staff_name, 'total', b.total, 'notes', b.notes,
   'cancellable', (b.status in ('new','confirmed') and v_start > (now() at time zone 'Africa/Cairo')),
   'reviewed',exists(select 1 from reviews r where r.slug=b.slug and r.booking_id=b.id),'shop', jsonb_build_object('name', s.name, 'slug', s.slug, 'handle', s.handle, 'phone', s.phone, 'whatsapp', s.whatsapp, 'currency', s.currency, 'address', s.address)
  );
 end $function$;
