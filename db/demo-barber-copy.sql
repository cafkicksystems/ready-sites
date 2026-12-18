-- Barber demo copy, from the office: the tagline no longer claims «قص وتصفيف على أعلى مستوى»
-- (nobody can check that), and each item line says what the customer actually gets instead of the
-- shop vouching for itself.
--
-- Only shop-e9197 and only its own rows. Every statement is guarded by the value it expects to
-- replace, so a line somebody has already edited by hand is left alone, and a second run does
-- nothing. Nothing is deleted.
--
-- Check after running: /s/shop-e9197 shows the new tagline and the eight new lines, and the English
-- page shows their twins.

begin;
update shops set tagline = 'قص ودقن وعناية — كل خدمة بسعرها.', tagline_en = 'Cuts, beards and care — every service priced on its own.'
 where slug = 'shop-e9197' and tagline = 'قص وتصفيف على أعلى مستوى';
update products set descr = 'قص بالمقص والماكينة، وتصفيف في الآخر.', descr_en = 'Cut with scissors and clippers, styled at the end.'
 where slug = 'shop-e9197' and id = 3 and descr = 'قص وتصفيف مع تشطيب';
update products set descr = 'قص شعر وحلاقة دقن في زيارة واحدة.', descr_en = 'A haircut and a beard trim in one visit.'
 where slug = 'shop-e9197' and id = 4 and descr = 'الباكدج الكامل';
update products set descr = 'تحديد الدقن بالموس وتشطيب.', descr_en = 'Beard shaped with a razor, then finished.'
 where slug = 'shop-e9197' and id = 5 and descr = 'تحديد وتشطيب بالموس';
update products set descr = 'غسيل بشامبو وسيشوار.', descr_en = 'Shampoo wash and a blow-dry.'
 where slug = 'shop-e9197' and id = 6 and descr = 'غسيل بشامبو + سيشوار';
update products set descr = 'صبغة بلون تختاره إنت.', descr_en = 'Colour in the shade you choose.'
 where slug = 'shop-e9197' and id = 7 and descr = 'صبغة كاملة بلون من اختيارك';
update products set descr = 'تنظيف بشرة وماسك.', descr_en = 'A face clean-up and a mask.'
 where slug = 'shop-e9197' and id = 8 and descr = 'تنظيف عميق + ماسك';
update products set descr = 'طقم أدوات حلاقة.', descr_en = 'A barber tool set.'
 where slug = 'shop-e9197' and id = 9 and descr = 'طقم أدوات احترافي';
update products set descr = 'زيت مغذّي للشعر.', descr_en = 'Nourishing hair oil.'
 where slug = 'shop-e9197' and id = 10 and descr = 'زيت مغذي للشعر';

commit;

select id, name, descr, descr_en from products where slug = 'shop-e9197' order by id;
select tagline, tagline_en from shops where slug = 'shop-e9197';
