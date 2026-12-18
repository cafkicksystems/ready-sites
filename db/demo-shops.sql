-- Eight more demo shops: one per trade that has none yet.
--
-- Why: the catalog and the work page send people to demo shops, but only nine of the seventeen
-- trades have a working example. This adds the missing eight, flagged is_demo so the server guard
-- refuses real orders, bookings and rentals on them and the storefront shows the demo bar.
--
-- Additive only. Nothing that exists is updated or deleted. Each insert is guarded by "there is no
-- demo shop for this trade yet", so a second run, or a run after someone adds one by hand, leaves
-- that trade alone instead of creating a duplicate.
--
-- Check after running:
--   select count(*) from shops where is_demo;                    -- old count + 8
--   select slug, template, name from shops where is_demo order by template;
--   shop_public on each new slug returns demo true and its items.

begin;

-- shop: سوبر ماركت البركة
insert into shops(slug, owner_key, template, name, theme, owner_user, handle, is_demo)
select 'demo-shop', substr(md5(random()::text || clock_timestamp()::text), 1, 20), 'shop',
       'سوبر ماركت البركة', '{}'::jsonb, null, 'demo-shop', true
 where not exists (select 1 from shops where template = 'shop' and coalesce(is_demo, false));

insert into products(slug, name, price, image, category, descr, sort, active, min_days, dur_min, sold_out, variants, from_template)
select 'demo-shop', v.name, v.price, v.image, v.category, v.descr, v.sort, true, v.min_days, v.dur_min, false, null, true
  from (values
    ('أرز 1 كجم', 35, 'https://images.pexels.com/photos/38781904/pexels-photo-38781904.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'بقالة', 'أرز مصري فاخر', 0, 1, 30),
    ('زيت زيتون 1 لتر', 180, 'https://images.pexels.com/photos/31275833/pexels-photo-31275833.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'بقالة', 'عصرة أولى', 1, 1, 30),
    ('لبن 1 لتر', 32, 'https://images.pexels.com/photos/3136127/pexels-photo-3136127.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'ألبان', 'طازة', 2, 1, 30),
    ('بيض (طبق)', 75, 'https://images.pexels.com/photos/6845644/pexels-photo-6845644.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'ألبان', '30 بيضة', 3, 1, 30),
    ('عيش بلدي', 10, 'https://images.pexels.com/photos/30596423/pexels-photo-30596423.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'بقالة', 'طازة يومي', 4, 1, 30),
    ('موز', 28, 'https://images.pexels.com/photos/18312159/pexels-photo-18312159.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'خضار وفاكهة', 'كيلو', 5, 1, 30),
    ('طماطم', 15, 'https://images.pexels.com/photos/7656978/pexels-photo-7656978.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'خضار وفاكهة', 'كيلو', 6, 1, 30),
    ('منظف أرضيات', 55, 'https://images.pexels.com/photos/5217779/pexels-photo-5217779.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'منظفات', 'برائحة الليمون', 7, 1, 30)
  ) as v(name, price, image, category, descr, sort, min_days, dur_min)
 where exists (select 1 from shops where slug = 'demo-shop')
   and not exists (select 1 from products where slug = 'demo-shop');

-- clothes: بوتيك لمسة
insert into shops(slug, owner_key, template, name, theme, owner_user, handle, is_demo)
select 'demo-clothes', substr(md5(random()::text || clock_timestamp()::text), 1, 20), 'clothes',
       'بوتيك لمسة', '{}'::jsonb, null, 'demo-clothes', true
 where not exists (select 1 from shops where template = 'clothes' and coalesce(is_demo, false));

insert into products(slug, name, price, image, category, descr, sort, active, min_days, dur_min, sold_out, variants, from_template)
select 'demo-clothes', v.name, v.price, v.image, v.category, v.descr, v.sort, true, v.min_days, v.dur_min, false, null, true
  from (values
    ('فستان صيفي', 650, 'https://images.pexels.com/photos/19895978/pexels-photo-19895978.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'نساء', 'قماش خفيف بطبعة ورد', 0, 1, 30),
    ('قميص رجالي', 420, 'https://images.pexels.com/photos/4440576/pexels-photo-4440576.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'رجال', 'قطن مريح بقصة مضبوطة', 1, 1, 30),
    ('بنطلون جينز', 550, 'https://images.pexels.com/photos/4210863/pexels-photo-4210863.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'رجال', 'جينز أزرق مرن', 2, 1, 30),
    ('جاكيت جلد', 1450, 'https://images.pexels.com/photos/14902769/pexels-photo-14902769.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'رجال', 'جلد صناعي فاخر', 3, 1, 30),
    ('تيشيرت أبيض', 180, 'https://images.pexels.com/photos/37704850/pexels-photo-37704850.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'رجال', 'قطن 100%', 4, 1, 30),
    ('كوتشي أبيض', 900, 'https://images.pexels.com/photos/1461048/pexels-photo-1461048.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'أحذية', 'خفيف ومريح للمشي', 5, 1, 30),
    ('شنطة يد جلد', 780, 'https://images.pexels.com/photos/27100523/pexels-photo-27100523.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'إكسسوار', 'تصميم كلاسيك', 6, 1, 30),
    ('إيشارب ملون', 150, 'https://images.pexels.com/photos/34735727/pexels-photo-34735727.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'نساء', 'قماش ناعم بألوان متعددة', 7, 1, 30)
  ) as v(name, price, image, category, descr, sort, min_days, dur_min)
 where exists (select 1 from shops where slug = 'demo-clothes')
   and not exists (select 1 from products where slug = 'demo-clothes');

-- elec: تك زون
insert into shops(slug, owner_key, template, name, theme, owner_user, handle, is_demo)
select 'demo-elec', substr(md5(random()::text || clock_timestamp()::text), 1, 20), 'elec',
       'تك زون', '{}'::jsonb, null, 'demo-elec', true
 where not exists (select 1 from shops where template = 'elec' and coalesce(is_demo, false));

insert into products(slug, name, price, image, category, descr, sort, active, min_days, dur_min, sold_out, variants, from_template)
select 'demo-elec', v.name, v.price, v.image, v.category, v.descr, v.sort, true, v.min_days, v.dur_min, false, null, true
  from (values
    ('موبايل ذكي', 12500, 'https://images.pexels.com/photos/9902413/pexels-photo-9902413.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'موبايلات', 'شاشة كبيرة وكاميرا قوية', 0, 1, 30),
    ('سماعة بلوتوث', 950, 'https://images.pexels.com/photos/11199906/pexels-photo-11199906.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'صوتيات', 'عزل ضوضاء وبطارية طويلة', 1, 1, 30),
    ('ساعة ذكية', 1800, 'https://images.pexels.com/photos/5081922/pexels-photo-5081922.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'إكسسوار', 'تتبع نشاط ورسائل', 2, 1, 30),
    ('لابتوب', 24000, 'https://images.pexels.com/photos/7888648/pexels-photo-7888648.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'كمبيوتر', 'للشغل والدراسة', 3, 1, 30),
    ('باور بانك', 450, 'https://images.pexels.com/photos/34338614/pexels-photo-34338614.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'إكسسوار', 'سعة 20000 mAh', 4, 1, 30),
    ('كابل شحن سريع', 120, 'https://images.pexels.com/photos/36012993/pexels-photo-36012993.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'إكسسوار', 'شحن سريع وتحمل عالي', 5, 1, 30),
    ('سماعة سبيكر', 700, 'https://images.pexels.com/photos/1034653/pexels-photo-1034653.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'صوتيات', 'صوت واضح ومقاوم للمية', 6, 1, 30),
    ('جراب موبايل', 90, 'https://images.pexels.com/photos/17343190/pexels-photo-17343190.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'إكسسوار', 'حماية كاملة بأشكال متعددة', 7, 1, 30)
  ) as v(name, price, image, category, descr, sort, min_days, dur_min)
 where exists (select 1 from shops where slug = 'demo-elec')
   and not exists (select 1 from products where slug = 'demo-elec');

-- studio: ستوديو النور
insert into shops(slug, owner_key, template, name, theme, owner_user, handle, is_demo)
select 'demo-studio', substr(md5(random()::text || clock_timestamp()::text), 1, 20), 'studio',
       'ستوديو النور', '{}'::jsonb, null, 'demo-studio', true
 where not exists (select 1 from shops where template = 'studio' and coalesce(is_demo, false));

insert into products(slug, name, price, image, category, descr, sort, active, min_days, dur_min, sold_out, variants, from_template)
select 'demo-studio', v.name, v.price, v.image, v.category, v.descr, v.sort, true, v.min_days, v.dur_min, false, null, true
  from (values
    ('جلسة بورتريه', 1200, 'https://images.pexels.com/photos/34921744/pexels-photo-34921744.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'بورتريه', 'ساعة تصوير و١٠ صور معدلة', 0, 1, 30),
    ('جلسة عائلية', 1800, 'https://images.pexels.com/photos/30697991/pexels-photo-30697991.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'مناسبات', 'ساعة ونص، ١٥ صورة', 1, 1, 30),
    ('جلسة خطوبة', 2500, 'https://images.pexels.com/photos/31107093/pexels-photo-31107093.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'مناسبات', 'ساعتين وتعديل كامل', 2, 1, 30),
    ('بورتريه احترافي', 1500, 'https://images.pexels.com/photos/37148308/pexels-photo-37148308.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'بورتريه', 'لينكدإن وسي في، ٥ صور', 3, 1, 30),
    ('جلسة فاشون', 2200, 'https://images.pexels.com/photos/16018052/pexels-photo-16018052.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'فاشون', '٣ تغييرات لبس وإضاءة استوديو', 4, 1, 30),
    ('بورتفوليو موديل', 1900, 'https://images.pexels.com/photos/11844304/pexels-photo-11844304.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'فاشون', '١٢ صورة معدلة', 5, 1, 30),
    ('تصوير في الاستوديو', 900, 'https://images.pexels.com/photos/30332804/pexels-photo-30332804.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'بورتريه', 'ساعة استوديو بغرفة تغيير', 6, 1, 30),
    ('بورتريه سينمائي', 2000, 'https://images.pexels.com/photos/39638058/pexels-photo-39638058.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'بورتريه', 'إضاءة درامية وتعديل كامل', 7, 1, 30)
  ) as v(name, price, image, category, descr, sort, min_days, dur_min)
 where exists (select 1 from shops where slug = 'demo-studio')
   and not exists (select 1 from products where slug = 'demo-studio');

-- laundry: مغسلة النور
insert into shops(slug, owner_key, template, name, theme, owner_user, handle, is_demo)
select 'demo-laundry', substr(md5(random()::text || clock_timestamp()::text), 1, 20), 'laundry',
       'مغسلة النور', '{}'::jsonb, null, 'demo-laundry', true
 where not exists (select 1 from shops where template = 'laundry' and coalesce(is_demo, false));

insert into products(slug, name, price, image, category, descr, sort, active, min_days, dur_min, sold_out, variants, from_template)
select 'demo-laundry', v.name, v.price, v.image, v.category, v.descr, v.sort, true, v.min_days, v.dur_min, false, null, true
  from (values
    ('قميص مكوي', 25, 'https://images.pexels.com/photos/4440576/pexels-photo-4440576.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'غسيل وكوي', 'غسيل وكوي على الاستاند', 0, 1, 30),
    ('بنطلون', 30, 'https://images.pexels.com/photos/4210863/pexels-photo-4210863.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'غسيل وكوي', 'غسيل وكوي', 1, 1, 30),
    ('بدلة دراي كلين', 120, 'https://images.pexels.com/photos/14902769/pexels-photo-14902769.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'دراي كلين', 'تنظيف جاف وكوي', 2, 1, 30),
    ('جاكيت', 80, 'https://images.pexels.com/photos/37704850/pexels-photo-37704850.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'دراي كلين', 'دراي كلين', 3, 1, 30),
    ('بطانية', 90, 'https://images.pexels.com/photos/27100523/pexels-photo-27100523.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'مفروشات', 'غسيل وتجفيف', 4, 1, 30),
    ('كوفرتة', 110, 'https://images.pexels.com/photos/34735727/pexels-photo-34735727.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'مفروشات', 'غسيل وتعطير', 5, 1, 30),
    ('غسيل 5 كيلو', 70, 'https://images.pexels.com/photos/19895978/pexels-photo-19895978.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'غسيل وكوي', 'غسيل عادي، استلام وتسليم', 6, 1, 30),
    ('سجادة', 150, 'https://images.pexels.com/photos/1461048/pexels-photo-1461048.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'مفروشات', 'تنظيف جاف للسجاد', 7, 1, 30)
  ) as v(name, price, image, category, descr, sort, min_days, dur_min)
 where exists (select 1 from shops where slug = 'demo-laundry')
   and not exists (select 1 from products where slug = 'demo-laundry');

-- tailor: خياط الأناقة
insert into shops(slug, owner_key, template, name, theme, owner_user, handle, is_demo)
select 'demo-tailor', substr(md5(random()::text || clock_timestamp()::text), 1, 20), 'tailor',
       'خياط الأناقة', '{}'::jsonb, null, 'demo-tailor', true
 where not exists (select 1 from shops where template = 'tailor' and coalesce(is_demo, false));

insert into products(slug, name, price, image, category, descr, sort, active, min_days, dur_min, sold_out, variants, from_template)
select 'demo-tailor', v.name, v.price, v.image, v.category, v.descr, v.sort, true, v.min_days, v.dur_min, false, null, true
  from (values
    ('تفصيل بدلة', 1800, 'https://images.pexels.com/photos/14902769/pexels-photo-14902769.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'تفصيل', 'قياسين وتجربة', 0, 1, 30),
    ('تفصيل قميص', 450, 'https://images.pexels.com/photos/4440576/pexels-photo-4440576.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'تفصيل', 'قماش على اختيارك', 1, 1, 30),
    ('تفصيل فستان', 1200, 'https://images.pexels.com/photos/19895978/pexels-photo-19895978.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'تفصيل', 'قياس وتجربة', 2, 1, 30),
    ('تفصيل عباية', 900, 'https://images.pexels.com/photos/34735727/pexels-photo-34735727.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'تفصيل', 'قص واسع ومريح', 3, 1, 30),
    ('تعديل بنطلون', 80, 'https://images.pexels.com/photos/4210863/pexels-photo-4210863.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'تعديل', 'تقصير أو تضييق', 4, 1, 30),
    ('تضييق قميص', 60, 'https://images.pexels.com/photos/37704850/pexels-photo-37704850.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'تعديل', 'تعديل من الجناب', 5, 1, 30),
    ('متر قماش قطني', 120, 'https://images.pexels.com/photos/27100523/pexels-photo-27100523.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'أقمشة', 'عرض 150 سم', 6, 1, 30),
    ('تركيب سحاب', 50, 'https://images.pexels.com/photos/1461048/pexels-photo-1461048.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'تعديل', 'سحاب مخفي أو عادي', 7, 1, 30)
  ) as v(name, price, image, category, descr, sort, min_days, dur_min)
 where exists (select 1 from shops where slug = 'demo-tailor')
   and not exists (select 1 from products where slug = 'demo-tailor');

-- apt: شقق النخبة للإيجار
insert into shops(slug, owner_key, template, name, theme, owner_user, handle, is_demo)
select 'demo-apt', substr(md5(random()::text || clock_timestamp()::text), 1, 20), 'apt',
       'شقق النخبة للإيجار', '{}'::jsonb, null, 'demo-apt', true
 where not exists (select 1 from shops where template = 'apt' and coalesce(is_demo, false));

insert into products(slug, name, price, image, category, descr, sort, active, min_days, dur_min, sold_out, variants, from_template)
select 'demo-apt', v.name, v.price, v.image, v.category, v.descr, v.sort, true, v.min_days, v.dur_min, false, null, true
  from (values
    ('شقة غرفتين، المهندسين', 900, 'https://images.pexels.com/photos/271624/pexels-photo-271624.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'شقق', '85م مفروشة، 2 غرفة نوم', 0, 1, 30),
    ('شقة 3 غرف، مدينة نصر', 1200, 'https://images.pexels.com/photos/1643383/pexels-photo-1643383.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'شقق', '120م، صالة كبيرة ومطبخ', 1, 1, 30),
    ('استوديو، المعادي', 600, 'https://images.pexels.com/photos/271816/pexels-photo-271816.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'شقق', 'استوديو مفروش لشخصين', 2, 1, 30),
    ('شقة مفروشة، الدقي', 850, 'https://images.pexels.com/photos/1571460/pexels-photo-1571460.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'شقق', 'قريبة من المترو', 3, 1, 30),
    ('دوبلكس، الشيخ زايد', 2000, 'https://images.pexels.com/photos/1457842/pexels-photo-1457842.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'شقق', '3 غرف وروف', 4, 1, 30),
    ('فيلا، الرحاب', 3500, 'https://images.pexels.com/photos/106399/pexels-photo-106399.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'فيلات', '4 غرف وحديقة', 5, 1, 30),
    ('شاليه، العين السخنة', 1800, 'https://images.pexels.com/photos/323780/pexels-photo-323780.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'شاليهات', 'عالقرن، على البحر', 6, 1, 30),
    ('شقة طلبة، فيصل', 400, 'https://images.pexels.com/photos/2119713/pexels-photo-2119713.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'شقق', 'غرفة في شقة مشتركة', 7, 1, 30)
  ) as v(name, price, image, category, descr, sort, min_days, dur_min)
 where exists (select 1 from shops where slug = 'demo-apt')
   and not exists (select 1 from products where slug = 'demo-apt');

-- car: عربيات النخبة للإيجار
insert into shops(slug, owner_key, template, name, theme, owner_user, handle, is_demo)
select 'demo-car', substr(md5(random()::text || clock_timestamp()::text), 1, 20), 'car',
       'عربيات النخبة للإيجار', '{}'::jsonb, null, 'demo-car', true
 where not exists (select 1 from shops where template = 'car' and coalesce(is_demo, false));

insert into products(slug, name, price, image, category, descr, sort, active, min_days, dur_min, sold_out, variants, from_template)
select 'demo-car', v.name, v.price, v.image, v.category, v.descr, v.sort, true, v.min_days, v.dur_min, false, null, true
  from (values
    ('BMW 320i موديل 2022', 1800, 'https://images.pexels.com/photos/170811/pexels-photo-170811.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'سيدان', 'أوتوماتيك، بنزين', 0, 1, 30),
    ('مرسيدس C180', 2200, 'https://images.pexels.com/photos/120049/pexels-photo-120049.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'سيدان', 'سيدان فخمة', 1, 1, 30),
    ('أودي A4', 1600, 'https://images.pexels.com/photos/244206/pexels-photo-244206.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'سيدان', 'سيدان موديل حديث', 2, 1, 30),
    ('رينج روفر إيفوك', 2500, 'https://images.pexels.com/photos/116675/pexels-photo-116675.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'SUV', 'SUV أوتوماتيك', 3, 1, 30),
    ('بيك أب دوبل كابينة', 1400, 'https://images.pexels.com/photos/1149137/pexels-photo-1149137.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'دفع رباعي', '4x4 للطرق الصعبة', 4, 1, 30),
    ('مرسيدس AMG GT', 5000, 'https://images.pexels.com/photos/112460/pexels-photo-112460.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'سبورت', 'سبورت، رخصة قيادة سارية', 5, 1, 30),
    ('كورفيت C8', 6000, 'https://images.pexels.com/photos/358070/pexels-photo-358070.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'سبورت', 'سبورت، تأمين إضافي', 6, 1, 30),
    ('فيراري 488', 7000, 'https://images.pexels.com/photos/210019/pexels-photo-210019.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop', 'سبورت', 'سبورت، تأمين إضافي', 7, 1, 30)
  ) as v(name, price, image, category, descr, sort, min_days, dur_min)
 where exists (select 1 from shops where slug = 'demo-car')
   and not exists (select 1 from products where slug = 'demo-car');

commit;

-- Read back: the eight slugs, their trades, and that each has its items.
select s.slug, s.template, s.name, s.is_demo, count(p.*) as items
  from shops s left join products p on p.slug = s.slug
 where s.slug in ('demo-shop', 'demo-clothes', 'demo-elec', 'demo-studio', 'demo-laundry', 'demo-tailor', 'demo-apt', 'demo-car')
 group by s.slug, s.template, s.name, s.is_demo
 order by s.template;
