/* قائمة التجهيز: البوابة الواحدة لمعنى «جاهز».
   السبب: شرط الجاهزية كان مكتوب جوه shop_index، ومفيش مكان يقول لصاحب المحل
   ناقصه إيه. والنتيجة إن المحل بيفضل مش في الفهرس ومحدش عارف ليه.
   الملف ده بيحط الشرط في دالة واحدة (shop_ready) وبيبني عليها:
     - shop_index في shop-ready-payment-gate.sql بينادي عليها (تعريف واحد بس)
     - shop_onboarding بيرجّع قائمة لصاحب المحل: كل بند خلص ولا لأ
   الترتيب: الملف ده قبل shop-ready-payment-gate.sql.

   حدود مقصودة: مفيش حاجة هنا بتتحكم في قدرة محل شغال يستقبل أوردرات أو حجوزات.
   اللي بيتحكم فيه هو الظهور في الفهرس العام، ولوحة صاحب المحل. */
begin;

/* عمود address_confirmed_at بيتضاف في db/shop-save-empty-products.sql مع دالة shop_save
   نفسها، عشان العمود والدالة يبقوا في معاملة واحدة ومفيش نافذة بينهم.
   الترتيب: shop-save-empty-products.sql الأول، وبعده الملف ده. */

/* (١) الرقم: أرقام بس، ٨ على الأقل، ومش صف أصفار في الآخر (01000000000 بتاعة القوالب).
   بنحوّل الأرقام العربي-هندية (٠١٢) لأرقام عادية قبل الفحص، عشان صاحب المحل اللي
   كتب رقمه بالعربي مايترفضش بسبب شكل الرقم مش قيمته. */
create or replace function public.shop_phone_ok(p_phone text) returns boolean
language sql immutable as $fn$
  select coalesce((
    with d as (
      select regexp_replace(
               translate(coalesce(p_phone,''), '٠١٢٣٤٥٦٧٨٩', '0123456789'),
               '\D', '', 'g') as n
    )
    select d.n ~ '^[0-9]{8,}$' and d.n !~ '0{6}$' from d
  ), false);
$fn$;
revoke all on function public.shop_phone_ok(text) from public;
grant execute on function public.shop_phone_ok(text) to anon, authenticated;

/* (٢) العنوان: مش فاضي، وفيه حرف واحد على الأقل (عربي أو لاتيني).
   العنوان اللي أرقام بس زي «١٢» مش عنوان: الكوريير مايقدرش يوصله. لو حد كتب عنوان
   فيه حروف زي «١٢ شارع الاختبار، الجيزة» بيعدي عادي.
   مفيش قايمة نصوص قالب هنا: المحل اللي عنوانه الحقيقي صادف إنه زي نص القالب مايتخفيش.
   اللي بيفرق بين «عنوان القالب» و«عنوان صاحبه» هو إشارة الحفظ، مش النص — شوف
   shop_address_template و address_confirmed_at في shop_ready. */
create or replace function public.shop_address_ok(p_address text) returns boolean
language sql immutable as $fn$
  select coalesce((
    with v as (select btrim(coalesce(p_address,'')) as a)
    select length(v.a) >= 3 and v.a ~ '[ء-يa-zA-Z]' from v
  ), false);
$fn$;
revoke all on function public.shop_address_ok(text) from public;
grant execute on function public.shop_address_ok(text) to anon, authenticated;

/* نصوص القوالب نفسها — بتتستخدم بس عشان نعرف إن العنوان ده لسه مااتلمسش،
   وبتتعدّى لو صاحب المحل حفظه بنفسه (address_confirmed_at). */
create or replace function public.shop_address_template(p_address text) returns boolean
language sql immutable as $fn$
  select btrim(coalesce(p_address,'')) in ('شارع الهرم، الجيزة','شارع 9، المعادي','فيصل، الجيزة',
                                            'المهندسين، الجيزة','الشيخ زايد، الجيزة');
$fn$;
revoke all on function public.shop_address_template(text) from public;
grant execute on function public.shop_address_template(text) to anon, authenticated;

/* العنوان مقبول = نصه مقبول، ومش عنوان قالب مااتحفظش. التأكيد مربوط بالقيمة نفسها:
   الختم بيشهد للنص اللي اتأكد، مش لأي نص جاي بعده. الختم القديم اللي ملهوش قيمة
   محفوظة (صفوف قبل العمود) بيتحسب على النص الحالي زي ما كان، عشان مفيش محل يتخفي. */
drop function if exists public.shop_address_ready(text, timestamptz);
create or replace function public.shop_address_ready(p_address text, p_confirmed_at timestamptz, p_confirmed_value text) returns boolean
language sql immutable as $fn$
  select public.shop_address_ok(p_address)
     and (not public.shop_address_template(p_address)
          or (p_confirmed_at is not null
              and btrim(coalesce(p_confirmed_value, p_address)) = btrim(coalesce(p_address,''))));
$fn$;
revoke all on function public.shop_address_ready(text,timestamptz,text) from public;
grant execute on function public.shop_address_ready(text,timestamptz,text) to anon, authenticated;

/* (٣) الجاهزية نفسها، في مكان واحد: رقم حقيقي، عنوان حقيقي، مواعيد كتبها صاحب المحل،
   صنف واحد على الأقل بتاعه وبصورته، والدفع اللي المنصة أكدته. */
/* plpgsql عن قصد: shop_paid_ok بيتعرّف في shop-ready-payment-gate.sql اللي بيتطبق
   بعد الملف ده، واللغة sql كانت هترفض الإنشاء قبل ما الدالة تكون موجودة.
   النداء بيتحل وقت التشغيل، فالترتيب يبقى آمن ومفيش تعريف مكرر. */
create or replace function public.shop_ready(p_slug text) returns boolean
language plpgsql stable security definer set search_path to 'public' as $fn$
declare v boolean;
begin
  select public.shop_phone_ok(s.phone)
     and public.shop_address_ready(s.address, s.address_confirmed_at, s.address_confirmed_value)
     and coalesce(public.hours_owner_set(s.hours_struct), false)
     and exists (select 1 from products p
                  where p.slug = s.slug and coalesce(p.active, true)
                    and not coalesce(p.from_template, false)
                    and coalesce(p.image,'') ~ '^https://')
     and public.shop_paid_ok(s.slug)
    into v
    from shops s where s.slug = p_slug;
  return coalesce(v, false);
end $fn$;
revoke all on function public.shop_ready(text) from public;
grant execute on function public.shop_ready(text) to anon, authenticated;

/* (٤) القائمة اللي صاحب المحل بيشوفها. صاحب المحل أو مشرف بس. */
create or replace function public.shop_onboarding(p_slug text) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $fn$
declare s shops; v_items jsonb; v_phone boolean; v_addr boolean; v_hours boolean; v_prod boolean;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if not (public.is_platform_admin() or s.owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  v_phone := public.shop_phone_ok(s.phone);
  v_addr  := public.shop_address_ready(s.address, s.address_confirmed_at, s.address_confirmed_value);
  v_hours := coalesce(public.hours_owner_set(s.hours_struct), false);
  v_prod  := exists (select 1 from products p
                      where p.slug = s.slug and coalesce(p.active, true)
                        and not coalesce(p.from_template, false)
                        and coalesce(p.image,'') ~ '^https://');
  v_items := jsonb_build_array(
    jsonb_build_object('key','phone','done',v_phone,
      'label','رقم موبايل حقيقي للمحل','hint','رقم بيتواصل عليه العملاء، مش رقم القالب'),
    jsonb_build_object('key','address','done',v_addr,
      'label','عنوان المحل','hint','شارع وحي، مش رقم لوحده — واحفظ البيانات عشان يتأكد'),
    jsonb_build_object('key','hours','done',v_hours,
      'label','مواعيد المحل','hint','اكتب مواعيدك انت من بيانات المحل'),
    jsonb_build_object('key','product','done',v_prod,
      'label','صنف واحد بصورته','hint','صنف من عندك انت مع صورة'),
    jsonb_build_object('key','payment','done',public.shop_paid_ok(s.slug),
      'label','الدفع','hint','المنصة بتأكد استلام الاشتراك'));
  return jsonb_build_object(
    'ok', true, 'slug', s.slug, 'handle', s.handle,
    'ready', public.shop_ready(s.slug),
    'missing', coalesce((select jsonb_agg(e->>'key') from jsonb_array_elements(v_items) e
                          where (e->>'done')::boolean = false), '[]'::jsonb),
    'items', v_items);
end $fn$;
revoke all on function public.shop_onboarding(text) from public, anon;
grant execute on function public.shop_onboarding(text) to authenticated;

commit;
