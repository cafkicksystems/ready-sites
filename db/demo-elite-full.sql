/* محل ديمو بيشتغل فعلاً: بيانات كفاية إن الداشبورد يقرا كمحل بيبيع، مش محل فاضي.
   كل الأرقام دي داتا ديمو متولدة، مش محاسبة حقيقية، والمحل معلّم is_demo=true زي باقي الديمو.
   مفيش تقييمات ولا ادعاء إيراد حقيقي — دي حركة طلبات على محل للعرض.
   بيتنفذ أكتر من مرة من غير ما يكرر حاجة: كل خطوة مشروطة بغياب المحل أو بالكود. */

-- 1) المحل: نسخة من الكافيه الديمو باسم وعنوان ومواعيد وصورة تانية
do $x$
declare cols text;
begin
  if exists (select 1 from public.shops where slug = 'shop-demo-elite' or handle = 'demo-elite') then
    raise notice 'shop-demo-elite already exists, skipping the copy';
    return;
  end if;
  create temp table t on commit drop as select * from public.shops where slug = 'caf-f5ed2';
  update t set
    slug = 'shop-demo-elite', handle = 'demo-elite', name = 'كافيه النخبة',
    tagline = 'قهوة مختصة وحلويات طازة كل يوم',
    owner_user = 'e8b09edc-a053-4189-ad99-2692e1f3320d',
    is_demo = true, phone = '01001234567', whatsapp = null,
    address = '٩ شارع التحرير، الدقي، الجيزة',
    address_en = null,
    hours = '٩ ص - ١ ص', hours_struct = null,
    hero = 'https://images.pexels.com/photos/2013798/pexels-photo-2013798.jpeg?auto=compress&cs=tinysrgb&w=1600&h=900&fit=crop',
    dine_in = true, table_count = 10,
    closed = false, retired_at = null, erase_pending = false,
    created_at = now() - interval '40 days', updated_at = now();
  select string_agg(quote_ident(column_name), ',' order by ordinal_position) into cols
    from information_schema.columns
   where table_schema = 'public' and table_name = 'shops' and is_identity = 'NO';
  execute format('insert into public.shops (%s) select %s from t', cols, cols);

  -- 2) المنيو
  create temp table p on commit drop as select * from public.products where slug = 'caf-f5ed2';
  update p set slug = 'shop-demo-elite';
  select string_agg(quote_ident(column_name), ',' order by ordinal_position) into cols
    from information_schema.columns
   where table_schema = 'public' and table_name = 'products' and is_identity = 'NO';
  execute format('insert into public.products (%s) select %s from p', cols, cols);
end $x$;

/* الديمو بيقفل الطلبات الجديدة (orders_demo_guard)، فالتاريخ بيتزرع والمحل مش ديمو،
   وبعدين يترجّع ديمو. الحارس على الطلبات الجديدة من العملاء، مش على تاريخ المحل. */
update public.shops set is_demo = false where slug = 'shop-demo-elite' and is_demo = true;

-- 3) حركة الطلبات: ٢٤ يوم، أغلبها مسلَّم ومدفوع، وفيها قعدة في المحل وعملاء راجعين
insert into public.orders (slug, code, customer, phone, address, items, total, status, created_at, status_at, svc_mode, table_no, pay_method, pay_state, fee)
select 'shop-demo-elite', v.code, v.customer, v.phone, v.address, v.items::jsonb, v.total, v.status,
       now() - v.ago, now() - v.ago, v.mode, v.tbl, v.pay, v.pstate, v.fee
from (values
 ('D4K2M1','أحمد سيد','01001234567','٥ شارع النيل، الدقي','[{"name":"قهوة تركي","qty":2,"price":40},{"name":"كرواسون","qty":1,"price":45}]',140,'done',interval '24 days','delivery',null,'transfer','confirmed',15),
 ('H7Q9B3','منى عبد الله','01122334455','','[{"name":"كابتشينو","qty":2,"price":65}]',130,'done',interval '22 days','pickup',null,'cash','confirmed',0),
 ('P2W5N8','كريم فتحي','01233445566','','[{"name":"إسبريسو دبل","qty":1,"price":50},{"name":"تشيز كيك","qty":1,"price":60}]',110,'done',interval '20 days','dinein','4','cash','confirmed',0),
 ('R8T3Y6','سارة حسن','01099887766','١٢ شارع مصدق، الدقي','[{"name":"عصير برتقال","qty":2,"price":45},{"name":"ساندوتش فراخ","qty":1,"price":70}]',175,'done',interval '18 days','delivery',null,'transfer','confirmed',15),
 ('K5M7V2','محمود علي','01555667788','','[{"name":"قهوة تركي","qty":3,"price":40}]',120,'done',interval '15 days','pickup',null,'cash','confirmed',0),
 ('B9X4C7','أحمد سيد','01001234567','٥ شارع النيل، الدقي','[{"name":"كابتشينو","qty":1,"price":65},{"name":"كرواسون","qty":1,"price":45}]',125,'done',interval '13 days','delivery',null,'cash','confirmed',15),
 ('N3J8L5','نور الشربيني','01188990011','','[{"name":"شاي","qty":2,"price":30},{"name":"كيك شوكولاتة","qty":1,"price":60}]',120,'done',interval '11 days','dinein','2','cash','confirmed',0),
 ('Q6D2F9','ياسمين خالد','01066554433','٧ شارع التحرير، الدقي','[{"name":"عصير مانجو","qty":2,"price":50}]',115,'done',interval '9 days','delivery',null,'transfer','confirmed',15),
 ('W1S5G4','عمر صلاح','01277889900','','[{"name":"قهوة تركي","qty":1,"price":40},{"name":"إسبريسو","qty":1,"price":50}]',90,'done',interval '7 days','pickup',null,'cash','confirmed',0),
 ('Z8H3K1','منى عبد الله','01122334455','٩ شارع المساحة، الدقي','[{"name":"كابتشينو","qty":2,"price":65},{"name":"تشيز كيك","qty":1,"price":60}]',205,'done',interval '6 days','delivery',null,'cash','confirmed',15),
 ('C4V7B6','أحمد سيد','01001234567','','[{"name":"قهوة تركي","qty":2,"price":40}]',80,'done',interval '5 days','dinein','7','cash','confirmed',0),
 ('T9N2M5','سارة حسن','01099887766','١٢ شارع مصدق، الدقي','[{"name":"عصير برتقال","qty":1,"price":45},{"name":"ساندوتش فراخ","qty":1,"price":70}]',130,'done',interval '4 days','delivery',null,'transfer','confirmed',15),
 ('F5K8Q3','محمود علي','01555667788','','[{"name":"كابتشينو","qty":1,"price":65}]',65,'done',interval '3 days','pickup',null,'cash','confirmed',0),
 ('J2L6R9','كريم فتحي','01233445566','٣ شارع الجيزة، الدقي','[{"name":"إسبريسو دبل","qty":2,"price":50},{"name":"كيك شوكولاتة","qty":1,"price":60}]',175,'done',interval '2 days','delivery',null,'cash','confirmed',15),
 ('M7B4T2','نور الشربيني','01188990011','٤ شارع النيل، الدقي','[{"name":"قهوة تركي","qty":1,"price":40},{"name":"كرواسون","qty":1,"price":45}]',100,'seen',interval '1 day','delivery',null,'cash','',15),
 ('S3D9V5','ياسمين خالد','01066554433','','[{"name":"عصير مانجو","qty":2,"price":50},{"name":"كيك شوكولاتة","qty":1,"price":60}]',160,'new',interval '3 hours','dinein','3','cash','',0)
) v(code, customer, phone, address, items, total, status, ago, mode, tbl, pay, pstate, fee)
where not exists (select 1 from public.orders o where o.slug = 'shop-demo-elite' and o.code = v.code);

update public.shops set is_demo = true where slug = 'shop-demo-elite' and is_demo = false;

-- 4) اللي اتعمل: المحل والطلبات والعملاء والحالة
select s.slug, s.handle, s.name, s.is_demo, s.phone, s.address, s.hours,
       jsonb_array_length(coalesce(s.hours_struct, '[]'::jsonb)) as hours_days,
       (select count(*) from public.orders o where o.slug = s.slug) as orders,
       (select count(distinct o.phone) from public.orders o where o.slug = s.slug) as customers,
       (select count(*) from public.orders o where o.slug = s.slug and o.status = 'done') as done,
       (select count(*) from public.orders o where o.slug = s.slug and o.pay_state = 'confirmed') as paid,
       (select count(*) from public.orders o where o.slug = s.slug and o.svc_mode = 'dinein') as dinein,
       (select count(*) from public.products p where p.slug = s.slug) as products,
       public.push_ready(s.slug) as push_ready
from public.shops s where s.slug = 'shop-demo-elite';
