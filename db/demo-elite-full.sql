/* محل ديمو بيشتغل فعلاً: بيانات كفاية إن الداشبورد يقرا كمحل بيبيع، مش محل فاضي.
   كل الأرقام دي داتا ديمو متولدة، مش محاسبة حقيقية، والمحل معلّم is_demo=true زي باقي الديمو.
   مفيش تقييمات ولا ادعاء إيراد حقيقي — دي حركة طلبات على محل للعرض. */

-- 1) المحل: نسخة من الكافيه الديمو باسم وعنوان ومواعيد تانية
create temp table t as select * from public.shops where slug='caf-f5ed2';
update t set
  slug='shop-demo-elite', handle='demo-elite', name='كافيه النخبة',
  tagline='قهوة مختصة وحلويات طازة كل يوم',
  owner_user='e8b09edc-a053-4189-ad99-2692e1f3320d',
  is_demo=true, phone='01001234567', whatsapp=null,
  address='٩ شارع التحرير، الدقي، الجيزة', hours='٩ ص - ١٢ م',
  table_count=10, dine_in=true,
  created_at=now()-interval '40 days', updated_at=now();
do $x$ declare cols text; begin
  select string_agg(quote_ident(column_name), ',' order by ordinal_position) into cols
    from information_schema.columns where table_schema='public' and table_name='shops' and is_identity='NO';
  execute format('insert into public.shops (%s) select %s from t', cols, cols);
end $x$;

-- 2) المنيو
create temp table p as select * from public.products where slug='caf-f5ed2';
update p set slug='shop-demo-elite';
do $x$ declare cols text; begin
  select string_agg(quote_ident(column_name), ',' order by ordinal_position) into cols
    from information_schema.columns where table_schema='public' and table_name='products' and is_identity='NO';
  execute format('insert into public.products (%s) select %s from p', cols, cols);
end $x$;

/* الديمو بيقفل الطلبات الجديدة (orders_demo_guard)، فالتاريخ بيتزرع والمحل مش ديمو،
   وبعدين يترجّع ديمو. الحارس على الطلبات الجديدة من العملاء، مش على تاريخ المحل. */
update public.shops set is_demo=false where slug='shop-demo-elite' and is_demo=true;

-- 3) حركة الطلبات: ٣ أسابيع، أغلبها مسلَّم ومدفوع، وفيها قعدة في المحل وعميل راجع
insert into public.orders (slug, code, customer, phone, address, items, total, status, created_at, status_at, svc_mode, table_no, pay_method, pay_state, fee)
values
('shop-demo-elite','D4K2M1','أحمد سيد','01001234567','٥ شارع النيل، الدقي','[{"name":"قهوة تركي","qty":2,"price":40},{"name":"كرواسون","qty":1,"price":45}]',125,'done',now()-interval '24 days',now()-interval '24 days','delivery',null,'transfer','confirmed',15),
('shop-demo-elite','H7Q9B3','منى عبد الله','01122334455','','[{"name":"كابتشينو","qty":2,"price":65}]',130,'done',now()-interval '22 days',now()-interval '22 days','pickup',null,'cash','',0),
('shop-demo-elite','P2W5N8','كريم فتحي','01233445566','','[{"name":"إسبريسو دبل","qty":1,"price":50},{"name":"تشيز كيك","qty":1,"price":60}]',110,'done',now()-interval '20 days',now()-interval '20 days','dinein','4','cash','',0),
('shop-demo-elite','R8T3Y6','سارة حسن','01099887766','١٢ شارع مصدق، الدقي','[{"name":"عصير برتقال","qty":2,"price":45},{"name":"ساندوتش فراخ","qty":1,"price":70}]',160,'done',now()-interval '18 days',now()-interval '18 days','delivery',null,'transfer','confirmed',15),
('shop-demo-elite','K5M7V2','محمود علي','01555667788','','[{"name":"قهوة تركي","qty":3,"price":40}]',120,'done',now()-interval '15 days',now()-interval '15 days','pickup',null,'cash','',0),
('shop-demo-elite','B9X4C7','أحمد سيد','01001234567','٥ شارع النيل، الدقي','[{"name":"كابتشينو","qty":1,"price":65},{"name":"كرواسون","qty":1,"price":45}]',110,'done',now()-interval '13 days',now()-interval '13 days','delivery',null,'cash','',15),
('shop-demo-elite','N3J8L5','نور الشربيني','01188990011','','[{"name":"شاي","qty":2,"price":30},{"name":"كيك شوكولاتة","qty":1,"price":60}]',120,'done',now()-interval '11 days',now()-interval '11 days','dinein','2','cash','',0),
('shop-demo-elite','Q6D2F9','ياسمين خالد','01066554433','٧ شارع التحرير، الدقي','[{"name":"عصير مانجو","qty":2,"price":50}]',100,'done',now()-interval '9 days',now()-interval '9 days','delivery',null,'transfer','confirmed',15),
('shop-demo-elite','W1S5G4','عمر صلاح','01277889900','','[{"name":"قهوة تركي","qty":1,"price":40},{"name":"إسبريسو","qty":1,"price":50}]',90,'done',now()-interval '7 days',now()-interval '7 days','pickup',null,'cash','',0),
('shop-demo-elite','Z8H3K1','منى عبد الله','01122334455','٩ شارع المساحة، الدقي','[{"name":"كابتشينو","qty":2,"price":65},{"name":"تشيز كيك","qty":1,"price":60}]',190,'done',now()-interval '6 days',now()-interval '6 days','delivery',null,'cash','',15),
('shop-demo-elite','C4V7B6','أحمد سيد','01001234567','','[{"name":"قهوة تركي","qty":2,"price":40}]',80,'done',now()-interval '5 days',now()-interval '5 days','dinein','7','cash','',0),
('shop-demo-elite','T9N2M5','سارة حسن','01099887766','١٢ شارع مصدق، الدقي','[{"name":"عصير برتقال","qty":1,"price":45},{"name":"ساندوتش فراخ","qty":1,"price":70}]',115,'done',now()-interval '4 days',now()-interval '4 days','delivery',null,'transfer','confirmed',15),
('shop-demo-elite','F5K8Q3','محمود علي','01555667788','','[{"name":"كابتشينو","qty":1,"price":65}]',65,'done',now()-interval '3 days',now()-interval '3 days','pickup',null,'cash','',0),
('shop-demo-elite','J2L6R9','كريم فتحي','01233445566','٣ شارع الجيزة، الدقي','[{"name":"إسبريسو دبل","qty":2,"price":50},{"name":"كيك شوكولاتة","qty":1,"price":60}]',160,'done',now()-interval '2 days',now()-interval '2 days','delivery',null,'cash','',15),
('shop-demo-elite','M7B4T2','نور الشربيني','01188990011','٤ شارع النيل، الدقي','[{"name":"قهوة تركي","qty":1,"price":40},{"name":"كرواسون","qty":1,"price":45}]',85,'seen',now()-interval '1 day',now()-interval '1 day','delivery',null,'cash','',15),
('shop-demo-elite','S3D9V5','ياسمين خالد','01066554433','','[{"name":"عصير مانجو","qty":2,"price":50},{"name":"كيك شوكولاتة","qty":1,"price":60}]',160,'new',now()-interval '3 hours',now()-interval '3 hours','dinein','3','cash','',0);


update public.shops set is_demo=true where slug='shop-demo-elite' and is_demo=false;

select slug, handle, is_demo,
       (select count(*) from public.orders where slug='shop-demo-elite') as orders,
       (select count(*) from public.products where slug='shop-demo-elite') as products
from public.shops where slug='shop-demo-elite';
