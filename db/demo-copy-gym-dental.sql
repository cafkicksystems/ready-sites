-- Gym and dental demo copy, complete sets from the office, both languages.
--
-- The dental tagline was «ابتسامتك تهمنا», which says nothing; it now says what the clinic does and
-- that the price is written. The gym tagline gains its comma and the lines say what a member gets.
--
-- Only these two slugs, only rows still holding the old text, nothing deleted, safe to run twice.
-- The same strings went into app.js, so a new gym or dental clinic starts from this copy.

begin;

-- shop-f5490 (gym, handle jym-alqwa)
update shops set tagline = 'اشتراكات وحصص تدريب، لكل المستويات.', tagline_en = 'Memberships and training sessions, for every level.'
 where slug = 'shop-f5490' and tagline = 'اشتراكات وحصص تدريب لكل المستويات';
update products set descr = 'اشتراك شهر كامل في الجيم.', descr_en = 'A full month at the gym.'
 where slug = 'shop-f5490' and id = 67 and descr = 'دخول مفتوح للجيم';
update products set descr = 'جلسة تدريب مع مدرب.', descr_en = 'A training session with a coach.'
 where slug = 'shop-f5490' and id = 68 and descr = 'ساعة مع مدرب';
update products set descr = 'حصة يوجا جماعية.', descr_en = 'A group yoga class.'
 where slug = 'shop-f5490' and id = 69 and descr = 'حصة جماعية';
update products set descr = 'حصة بوكسينج جماعية.', descr_en = 'A group boxing class.'
 where slug = 'shop-f5490' and id = 70 and descr = 'تدريب على الملاكمة';
update products set descr = 'اشتراك في حمام السباحة.', descr_en = 'A swimming pool membership.'
 where slug = 'shop-f5490' and id = 71 and descr = 'دخول 3 مرات أسبوعيا';
update products set descr = 'دامبل ١٠ كجم للبيع.', descr_en = 'A 10 kg dumbbell for sale.'
 where slug = 'shop-f5490' and id = 72 and descr = 'زوج حديد مطلي';
update products set descr = 'بروتين واي، بيتباع في الجيم.', descr_en = 'Whey protein, sold at the gym.'
 where slug = 'shop-f5490' and id = 73 and descr = 'علبة 2 كجم';
update products set descr = 'حصة سبينينج جماعية.', descr_en = 'A group spin class.'
 where slug = 'shop-f5490' and id = 74 and descr = 'حصة جماعية بالموسيقى';

-- shop-68234 (dental, handle ayada-d-ahmd-llasnan)
update shops set tagline = 'كشف وعلاج وتجميل، والسعر مكتوب.', tagline_en = 'Check-ups, treatment and cosmetic work, with the price written down.'
 where slug = 'shop-68234' and tagline = 'ابتسامتك تهمنا';
update products set descr = 'كشف وفحص الأسنان.', descr_en = 'An examination of your teeth.'
 where slug = 'shop-68234' and id = 75 and descr = 'كشف شامل وخطة علاج';
update products set descr = 'تنظيف الجير في جلسة.', descr_en = 'Tartar cleaned off in one session.'
 where slug = 'shop-68234' and id = 76 and descr = 'جلسة تنظيف وتلميع';
update products set descr = 'تبييض في جلسة.', descr_en = 'Whitening in one session.'
 where slug = 'shop-68234' and id = 77 and descr = 'جلسة واحدة بالليزر';
update products set descr = 'تقويم، والخطة بتتحدد بعد الكشف.', descr_en = 'Braces, with the plan set after the examination.'
 where slug = 'shop-68234' and id = 78 and descr = 'شامل متابعة شهرية';
update products set descr = 'حشو للأسنان.', descr_en = 'A filling for the tooth.'
 where slug = 'shop-68234' and id = 79 and descr = 'حشو تجميلي بلون السن';
update products set descr = 'كشف للأطفال.', descr_en = 'A check-up for children.'
 where slug = 'shop-68234' and id = 80 and descr = 'بأسلوب لطيف وهادي';
update products set descr = 'أشعة بانوراما للأسنان.', descr_en = 'A panoramic X-ray of the teeth.'
 where slug = 'shop-68234' and id = 81 and descr = 'أشعة رقمية';
update products set descr = 'استشارة لتجميل الأسنان.', descr_en = 'A consultation on cosmetic work.'
 where slug = 'shop-68234' and id = 82 and descr = 'استشارة وخطة ابتسامة';

commit;

select slug, tagline, tagline_en from shops where slug in ('shop-f5490','shop-68234') order by slug;
select slug, id, name, descr, descr_en from products where slug in ('shop-f5490','shop-68234') order by slug, id;
