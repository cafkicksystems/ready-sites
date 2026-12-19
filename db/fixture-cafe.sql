/* محل اختبار للفلوس: كافيه مش ديمو، عشان أقدر أحط عليه طلب حقيقي وأقرا الرقم اللي
   العميل بيتقاله والرقم اللي بيتخزن والرقم اللي الداشبورد بيعدّه.
   - مش ديمو (is_demo=false) عشان مسار الطلب يشتغل زي أي محل حقيقي.
   - الهاندل بيبدأ بـfixture- عشان قواعد الـnoindex في _headers، وبره خريطة الموقع
     (shop_index بقت بتشيل أي هاندل بيبدأ بـfixture-).
   - توصيل 15 ج.م بالظبط، عشان الرقم يبان في الحساب.
   بيتنفذ أكتر من مرة من غير تكرار. */

do $x$
declare cols text;
begin
  if exists (select 1 from public.shops where slug = 'shop-fixture-cafe' or handle = 'fixture-cafe') then
    raise notice 'shop-fixture-cafe already exists';
    return;
  end if;
  create temp table t on commit drop as select * from public.shops where slug = 'caf-f5ed2';
  update t set
    slug = 'shop-fixture-cafe', handle = 'fixture-cafe', name = 'Fixture Cafe',
    tagline = 'محل اختبار للفلوس',
    owner_user = 'e8b09edc-a053-4189-ad99-2692e1f3320d',
    is_demo = false,
    phone = '01000000001', whatsapp = null,
    address = '١٢ شارع الاختبار، الجيزة', address_en = null,
    hours = '٩ ص - ١ ص', hours_struct = null,
    delivery_fee = 15, cod_fee = 0, free_ship_over = 0, min_order = 0,
    delivery_areas = '[]'::jsonb,
    dine_in = false, table_count = null, menu_only = false,
    closed = false, retired_at = null, erase_pending = false,
    created_at = now(), updated_at = now();
  select string_agg(quote_ident(column_name), ',' order by ordinal_position) into cols
    from information_schema.columns
   where table_schema = 'public' and table_name = 'shops' and is_identity = 'NO';
  execute format('insert into public.shops (%s) select %s from t', cols, cols);

  create temp table p on commit drop as select * from public.products where slug = 'caf-f5ed2';
  update p set slug = 'shop-fixture-cafe', sold_out = false, active = true;
  select string_agg(quote_ident(column_name), ',' order by ordinal_position) into cols
    from information_schema.columns
   where table_schema = 'public' and table_name = 'products' and is_identity = 'NO';
  execute format('insert into public.products (%s) select %s from p', cols, cols);
end $x$;

select slug, handle, is_demo, kind, template, delivery_fee, cod_fee, free_ship_over,
       jsonb_array_length(coalesce(delivery_areas,'[]'::jsonb)) as areas,
       (select count(*) from public.products p where p.slug = 'shop-fixture-cafe') as products,
       public.shop_hours_state('shop-fixture-cafe')->>'open' as open_now
from public.shops where slug = 'shop-fixture-cafe';
