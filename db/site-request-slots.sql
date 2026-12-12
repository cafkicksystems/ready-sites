-- مواعيد حقيقية على مواقع العرض (2026-12-12): الزائر كان بيكتب اليوم بإيده في خانة فاضية
-- ("الخميس بعد الضهر")، وصاحب المحل كان بيضيّع وقت في الاتفاق على ميعاد. دلوقتي الطلب
-- بياخد يوم وساعة وموظف من مواعيد المحل نفسها (نفس إعدادات الحجز بتاعة المتجر)،
-- والميعاد اللي طلبه حد تاني بيتقفل قدام الزوار التانيين.
--
-- كله additive: أعمدة جديدة بـ null، ودالة قراءة عامة جديدة، ودالة الإنشاء بتتوسّع بنفس
-- الأسماء القديمة + باراميترات جديدة ليها default — فالنداءات القديمة تفضل شغالة.

alter table site_requests add column if not exists b_date date;
alter table site_requests add column if not exists b_time text;
alter table site_requests add column if not exists staff text;
create index if not exists site_requests_slot_idx on site_requests (shop_slug, b_date, b_time) where b_date is not null;

-- الدالة القديمة (٧ باراميترات) بتتشال وتتحل محلها نسخة بنفس الأسماء + ٣ جداد بـ default،
-- عشان النداء بالاسم يفضل واحد ومفيش overload مكرر.
drop function if exists public.site_request_create(text,text,text,text,text,text,text);

create or replace function public.site_request_create(
  p_slug text, p_kind text default 'enquiry', p_name text default null,
  p_phone text default null, p_service text default null,
  p_preferred text default null, p_message text default null,
  p_date date default null, p_time text default null, p_staff text default null)
returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  s shops; v_phone text; v_kind text; v_time text; v_staff text; v_name text;
begin
  if p_slug is null or length(trim(p_slug)) = 0 then
    return jsonb_build_object('ok', false, 'error', 'shop');
  end if;
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if not found then return jsonb_build_object('ok', false, 'error', 'shop'); end if;
  if coalesce(s.site_type,'shop') <> 'present' then
    return jsonb_build_object('ok', false, 'error', 'not_present');
  end if;
  v_phone := public.norm_phone(p_phone);
  if v_phone is null or length(v_phone) < 8 then
    return jsonb_build_object('ok', false, 'error', 'phone');
  end if;
  if not public.rs_write_hit('site_request') then
    return jsonb_build_object('ok', false, 'error', 'busy');
  end if;
  -- الساعة لازم تكون HH:MM؛ أي حاجة تانية بتترمي بدل ما تتخزن نص مش مفهوم
  v_time := nullif(trim(coalesce(p_time,'')),'');
  if v_time is not null and v_time !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
    return jsonb_build_object('ok', false, 'error', 'time');
  end if;
  if p_date is null then v_time := null; end if;
  -- اسم الموظف بيتحول لاسمه المعروض من إعدادات المحل لو الـ id اتبعت
  v_staff := nullif(trim(coalesce(p_staff,'')),'');
  if v_staff is not null then
    select coalesce(nullif(trim(st->>'name'),''), v_staff) into v_name
      from jsonb_array_elements(coalesce(s.booking->'staff','[]'::jsonb)) st
      where st->>'id' = v_staff limit 1;
    if v_name is not null then v_staff := v_name; end if;
  end if;
  v_kind := case when p_kind = 'booking' then 'booking' else 'enquiry' end;
  insert into site_requests (shop_slug, kind, name, phone, service, preferred, message, b_date, b_time, staff)
  values (s.slug, v_kind, nullif(trim(coalesce(p_name,'')),''), v_phone,
          nullif(trim(coalesce(p_service,'')),''), nullif(trim(coalesce(p_preferred,'')),''),
          nullif(trim(coalesce(p_message,'')),''), p_date, v_time, v_staff);
  return jsonb_build_object('ok', true, 'kind', v_kind, 'shop', s.slug);
end $f$;

grant execute on function public.site_request_create(text,text,text,text,text,text,text,date,text,text) to anon, authenticated;

-- الميعاد اللي حد طلبه: بيرجّع اليوم والساعة والموظف بس — مفيش اسم ولا تليفون ولا رسالة.
-- الطلبات اللي صاحب المحل قفلها ('done') بترجع فاضية عشان الميعاد يفتح تاني.
create or replace function public.site_requests_busy(p_slug text) returns jsonb
language sql stable security definer set search_path to 'public' as $f$
  select coalesce(jsonb_agg(jsonb_build_object('d', r.b_date, 't', r.b_time, 's', coalesce(r.staff,'')) order by r.b_date, r.b_time), '[]'::jsonb)
  from site_requests r
  join shops s on s.slug = r.shop_slug
  where (s.slug = p_slug or s.handle = p_slug)
    and r.b_date is not null and r.b_time is not null
    and r.status in ('new','seen')
    and r.b_date >= (now() at time zone 'Africa/Cairo')::date
    and r.b_date <= (now() at time zone 'Africa/Cairo')::date + 60
$f$;
grant execute on function public.site_requests_busy(text) to anon, authenticated;

-- قائمة الطلبات: نفس الشكل القديم بالحرف (ok + requests) وبس بتزوّد الميعاد والموظف
create or replace function public.site_requests_list()
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_slug text;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  select slug into v_slug from shops where owner_user = auth.uid() order by created_at desc limit 1;
  if v_slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  return jsonb_build_object('ok', true, 'requests', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', r.id, 'kind', r.kind, 'name', r.name, 'phone', r.phone,
      'service', r.service, 'preferred', r.preferred, 'message', r.message,
      'status', r.status, 'created_at', r.created_at,
      'b_date', r.b_date, 'b_time', r.b_time, 'staff', r.staff) order by r.created_at desc)
    from site_requests r where r.shop_slug = v_slug), '[]'::jsonb));
end $f$;
grant execute on function public.site_requests_list() to authenticated;
