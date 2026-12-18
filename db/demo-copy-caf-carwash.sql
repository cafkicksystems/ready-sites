-- Caf and car wash demo copy, from the office, in one batch.
--
-- Both demos had bare names and prices with the template's short filler descriptions, and taglines
-- that promised speed with a clock on it («سريعة»). Now every line says what the customer gets and
-- the tagline says what the shop does and that each service has its own price.
--
-- Only these two shops, only rows still holding the old text, nothing deleted, safe to run twice.
-- The slug is caf-f5ed2 (its handle is caf) and shop-165e9 (its handle is mgsla-alnkba): the address
-- people see is the handle, the row key is the slug, and the first run of this file missed on that.
-- The same strings went into app.js, so a new caf or car wash starts from this copy.

begin;

-- caf
update shops set tagline = 'قهوة وساندوتشات وحلويات — كل حاجة بسعرها.', tagline_en = 'Coffee, sandwiches and sweets — everything priced on its own.'
 where slug = 'caf-f5ed2' and tagline = 'قهوة مختصة وأكل طازة';
update products set descr = 'قهوة تركي على الرمل.', descr_en = 'Turkish coffee on the sand.'
 where slug = 'caf-f5ed2' and id = 135 and descr = 'على الرمل';
update products set descr = 'إسبريسو وحليب مبخّر برغوة.', descr_en = 'Espresso and steamed milk with foam.'
 where slug = 'caf-f5ed2' and id = 136 and descr = 'حجم كبير';
update products set descr = 'شوتين إسبريسو.', descr_en = 'Two shots of espresso.'
 where slug = 'caf-f5ed2' and id = 137 and descr = 'شوت مزدوج';
update products set descr = 'عصير برتقال طازة.', descr_en = 'Fresh orange juice.'
 where slug = 'caf-f5ed2' and id = 138 and descr = 'طازة 100%';
update products set descr = 'كرواسون بالزبدة.', descr_en = 'A butter croissant.'
 where slug = 'caf-f5ed2' and id = 139 and descr = 'بالزبدة';
update products set descr = 'جبنة على توست محمص.', descr_en = 'Cheese on toasted bread.'
 where slug = 'caf-f5ed2' and id = 140 and descr = 'توست محمص';
update products set descr = 'برجر لحم مع بطاطس.', descr_en = 'A beef burger with fries.'
 where slug = 'caf-f5ed2' and id = 141 and descr = 'مع بطاطس';
update products set descr = 'قطعة تشيز كيك.', descr_en = 'A slice of cheesecake.'
 where slug = 'caf-f5ed2' and id = 142 and descr = 'قطعة';

-- mgsla-alnkba
update shops set tagline = 'غسيل وتلميع وصيانة — كل خدمة بسعرها.', tagline_en = 'Wash, polish and service — every service priced on its own.'
 where slug = 'shop-165e9' and tagline = 'غسيل وتلميع وصيانة سريعة';
update products set descr = 'غسيل خارجي بالمياه والصابون وتجفيف.', descr_en = 'An outside wash with water and soap, then dried.'
 where slug = 'shop-165e9' and id = 151 and descr = 'رغوة وتجفيف';
update products set descr = 'تنظيف داخل العربية بالمكنسة والفوط.', descr_en = 'The inside cleaned with a vacuum and towels.'
 where slug = 'shop-165e9' and id = 152 and descr = 'شفط وتنظيف المقاعد';
update products set descr = 'تلميع وتشميع للبودي.', descr_en = 'Body polish and wax.'
 where slug = 'shop-165e9' and id = 153 and descr = 'تلميع وإزالة الخدوش';
update products set descr = 'غسيل الموتور.', descr_en = 'An engine wash.'
 where slug = 'shop-165e9' and id = 154 and descr = 'غسيل وتلميع الموتور';
update products set descr = 'تغيير زيت وفلتر.', descr_en = 'An oil and filter change.'
 where slug = 'shop-165e9' and id = 155 and descr = 'زيت وفلتر';
update products set descr = 'فك وتركيب كاوتش.', descr_en = 'Tyres taken off and refitted.'
 where slug = 'shop-165e9' and id = 156 and descr = 'فك وتركيب وترصيص';
update products set descr = 'طبقة حماية سيراميك على البودي.', descr_en = 'A ceramic protection layer on the body.'
 where slug = 'shop-165e9' and id = 157 and descr = 'طبقة حماية طويلة المدى';
update products set descr = 'تنظيف كامل من بره وجوه.', descr_en = 'A full clean, outside and in.'
 where slug = 'shop-165e9' and id = 158 and descr = 'داخلي وخارجي بالتفصيل';

commit;

select slug, tagline, tagline_en from shops where slug in ('caf-f5ed2','shop-165e9') order by slug;
select slug, id, name, descr, descr_en from products where slug in ('caf-f5ed2','shop-165e9') order by slug, id;
