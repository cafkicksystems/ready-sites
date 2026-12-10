-- 2026-12-10 — حجز الإيجار بقى له متابعة.
--
-- ليه: الحجز بيخلص بكود على الشيت («تم استلام حجزك · 06868B») ومفيش صفحة تعرف
-- تقرا الكود ده. order_track بيقرا orders، وbooking_track بيقرا bookings، وحجوزات
-- الإيجار في rental_bookings — فصفحة /track كانت بترد «مفيش طلب أو حجز بالرقم ده»
-- على كود حجز إيجار حقيقي. الدالة دي بتضيف النص الناقص: قراءة فقط، بدون إلغاء.
--
-- القواعد (زي booking_track بالظبط):
--   * الكود ٤ حروف على الأقل، والموبايل لازم يطابق نفس الرقم بعد التطبيع (norm_phone)
--   * الحجز الملغي يظهر «ملغي»، والحجز المحجوز لصاحب المحل (blocked) مايظهرش
--   * نفس عدّاد المحاولات بتاع booking_lookup_hits (60 في الساعة لكل محل) عشان
--     الكود ما يتحولش لباب تخمين
--   * قراءة فقط: مفيش إلغاء من ناحية العميل

create or replace function public.rental_track(p_code text, p_phone text, p_slug text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare b rental_bookings%rowtype; s shops%rowtype; v_slug text; v_key text; v_hits int;
begin
  if length(trim(coalesce(p_code,''))) < 4 then return null; end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return null; end if;

  /* نفس منطق booking_track: المحل بيثبّت العدّاد، والكود اللي من غير محل بيتحسب في سلة واحدة */
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from rental_bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  if v_key is not null then
    select count(*) into v_hits from booking_lookup_hits where slug = v_key and kind = 'track' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (v_key, 'track');
  end if;

  select * into b from rental_bookings
   where upper(code) = upper(trim(p_code))
     and norm_phone(phone) = norm_phone(p_phone)
     and status <> 'blocked'
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;

  if b.id is null then
    if v_key is null then
      select count(*) into v_hits from booking_lookup_hits where slug = '(no-shop)' and kind = 'track' and at > now() - interval '1 hour';
      if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
      delete from booking_lookup_hits where at < now() - interval '2 hours';
      insert into booking_lookup_hits(slug, kind) values ('(no-shop)', 'track');
    end if;
    return null;
  end if;

  select * into s from shops where slug = b.slug;

  return jsonb_build_object(
    'code', b.code,
    'status', b.status,
    'created_at', b.created_at,
    'date_from', b.d_from,
    'date_to', b.d_to,
    'nights', b.nights,
    'total', b.total,
    'notes', b.notes,
    /* اسم الوحدة وقت العرض: المنتج الحالي، لأن حجز الإيجار مش بيمسك نسخة من الاسم */
    'unit_name', coalesce((select p.name from products p where p.id = b.product_id), ''),
    'unit_name_en', coalesce((select p.name_en from products p where p.id = b.product_id), ''),
    'shop', jsonb_build_object(
      'name', s.name, 'name_en', s.name_en, 'slug', s.slug, 'handle', s.handle,
      'template', s.template, 'phone', s.phone, 'whatsapp', s.whatsapp,
      'currency', s.currency, 'address', s.address
    )
  );
end $function$;

grant execute on function public.rental_track(text, text, text) to anon, authenticated;
