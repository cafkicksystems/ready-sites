-- حالة الدفع في الإيجار، بنفس شكل المواعيد: paid و refunded_at.
alter table rental_bookings add column if not exists paid boolean;
alter table rental_bookings add column if not exists refunded_at timestamptz;

-- التأكيد معناه إن الفلوس اتاخدت، إلا لو صاحب المحل علّم غير كده قبل كده
create or replace function public.rental_status(p_slug text, p_id bigint, p_status text)
 returns boolean language plpgsql security definer set search_path to 'public' as $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  if coalesce(p_status,'') not in ('new','confirmed','cancelled') then return false; end if;
  update rental_bookings
     set status = p_status,
         paid = case when p_status = 'confirmed' and paid is null then true else paid end
   where id = p_id and slug = p_slug and status <> 'blocked';
  return found;
end $function$;

create or replace function public.rental_paid(p_slug text, p_id bigint, p_paid boolean)
 returns jsonb language plpgsql security definer set search_path to 'public' as $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  update rental_bookings set paid = coalesce(p_paid,true) where id = p_id and slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'paid',coalesce(p_paid,true));
end $function$;

create or replace function public.rental_refunded(p_slug text, p_id bigint, p_refunded boolean)
 returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare b rental_bookings;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select * into b from rental_bookings where id = p_id and slug = p_slug;
  if b.id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if b.status <> 'cancelled' then return jsonb_build_object('ok',false,'error','status'); end if;
  update rental_bookings set refunded_at = case when p_refunded then now() else null end where id = p_id and slug = p_slug;
  return jsonb_build_object('ok',true,'id',p_id,'refunded',p_refunded);
end $function$;

grant execute on function public.rental_paid(text, bigint, boolean) to authenticated;
grant execute on function public.rental_refunded(text, bigint, boolean) to authenticated;

CREATE OR REPLACE FUNCTION public.rental_track(p_code text, p_phone text, p_slug text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 declare b rental_bookings%rowtype; s shops%rowtype; v_slug text; v_key text; v_hits int;
 begin
  if length(trim(coalesce(p_code,''))) < 4 then return null; end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return null; end if;
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from rental_bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  select * into b from rental_bookings
   where upper(code) = upper(trim(p_code))
     and norm_phone(phone) = norm_phone(p_phone)
     and status <> 'blocked'
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then
    /* العدّاد على المحاولة الغلط بس: العميل بيفتح حجزه كتير وماينفعش ياخد «مشغول» */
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
  return jsonb_build_object(
   'code', b.code, 'status', b.status, 'created_at', b.created_at,
   'date_from', b.d_from, 'date_to', b.d_to, 'nights', b.nights, 'total', b.total, 'notes', b.notes, 'paid', b.paid, 'refunded_at', b.refunded_at,
   'unit_name', coalesce((select p.name from products p where p.id = b.product_id), ''),
   'unit_name_en', coalesce((select p.name_en from products p where p.id = b.product_id), ''),
   'reviewed',exists(select 1 from reviews r where r.slug=b.slug and r.rental_id=b.id),'shop', jsonb_build_object('name', s.name, 'name_en', s.name_en, 'slug', s.slug, 'handle', s.handle, 'template', s.template, 'phone', s.phone, 'whatsapp', s.whatsapp, 'currency', s.currency, 'address', s.address)
  );
 end $function$;
