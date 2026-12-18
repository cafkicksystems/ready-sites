-- Flowers, pharmacy and beauty demo copy, in one batch with the caf and the car wash.
--
-- Two of the three taglines carried a promise we cannot keep («توصيل سريع» at the pharmacy), and all
-- three demos had short filler descriptions instead of lines that say what the customer gets.
--
-- The taglines and the lines marked "office" below are the office's wording verbatim. The rest of
-- each eight are written in the same shape to fill the set, because the office gave examples for a
-- few items per shop and asked for eight. Nothing else changed.
--
-- Only these three slugs, only rows still holding the old text, nothing deleted, safe to run twice.

begin;

-- shop-d0e79 (flowers, handle wrd-alyasmyn)
update shops set tagline = 'بوكيهات وهدايا لكل مناسبة، والسعر قدامك.', tagline_en = 'Bouquets and gifts for every occasion, with the price in front of you.'
 where slug = 'shop-d0e79' and tagline = 'بوكيهات وهدايا لكل مناسبة';
update products set descr = 'ورد جوري أحمر، متلفّف بوكيه.', descr_en = 'Red roses, wrapped as a bouquet.'
 where slug = 'shop-d0e79' and id = 43 and descr = '12 وردة جوري';
update products set descr = 'توليب في بوكيه جاهز للتقديم.', descr_en = 'Tulips in a bouquet ready to hand over.'
 where slug = 'shop-d0e79' and id = 44 and descr = 'توليب وردي طازة';
update products set descr = 'دوار الشمس ملفوف بورق كرافت.', descr_en = 'Sunflowers wrapped in kraft paper.'
 where slug = 'shop-d0e79' and id = 45 and descr = 'ملفوف بورق كرافت';
update products set descr = 'هدية في بوكس، جاهزة تتقدم.', descr_en = 'A gift in a box, ready to give.'
 where slug = 'shop-d0e79' and id = 46 and descr = 'تغليف فاخر بشريط';
update products set descr = 'ورد ليلي أبيض في بوكيه للمناسبات.', descr_en = 'White lilies in a bouquet for occasions.'
 where slug = 'shop-d0e79' and id = 47 and descr = 'بوكيه أنيق للمناسبات';
update products set descr = 'أوركيد في أصيص، للبيت أو المكتب.', descr_en = 'An orchid in a pot, for home or office.'
 where slug = 'shop-d0e79' and id = 48 and descr = 'نبات يعيش شهور';
update products set descr = 'دبدوب مع كارت إهداء.', descr_en = 'A teddy with a gift card.'
 where slug = 'shop-d0e79' and id = 49 and descr = 'مع كارت إهداء';
update products set descr = 'بالونات هيليوم، جاهزة للحفلة.', descr_en = 'Helium balloons, ready for the party.'
 where slug = 'shop-d0e79' and id = 50 and descr = 'ربطة 10 بالونات';

-- shop-76689 (pharmacy, handle sydlya-alsfa)
update shops set tagline = 'أدوية ومنتجات عناية، وكل حاجة بسعرها.', tagline_en = 'Medicines and care products, every item priced on its own.'
 where slug = 'shop-76689' and tagline = 'أدوية ومنتجات عناية وتوصيل سريع';
update products set descr = 'فيتامينات للاستخدام اليومي.', descr_en = 'Vitamins for daily use.'
 where slug = 'shop-76689' and id = 51 and descr = '60 كبسولة';
update products set descr = 'كريم مرطب للوجه، من غير عطر.', descr_en = 'A face moisturiser, fragrance free.'
 where slug = 'shop-76689' and id = 52 and descr = 'بدون عطر لكل أنواع البشرة';
update products set descr = 'شامبو طبيعي للشعر الجاف والتالف.', descr_en = 'A natural shampoo for dry, damaged hair.'
 where slug = 'shop-76689' and id = 53 and descr = 'للشعر الجاف والتالف';
update products set descr = 'واقي شمس بدرجة حماية ٥٠.', descr_en = 'Sun protection at factor 50.'
 where slug = 'shop-76689' and id = 54 and descr = 'حماية عالية ضد الشمس';
update products set descr = 'فرشاة ومعجون للعناية اليومية.', descr_en = 'A brush and paste for daily care.'
 where slug = 'shop-76689' and id = 55 and descr = 'طقم عناية يومي';
update products set descr = 'معقم يدين، زجاجة ٢٥٠ مل.', descr_en = 'Hand sanitiser, a 250 ml bottle.'
 where slug = 'shop-76689' and id = 56 and descr = 'زجاجة 250 مل';
update products set descr = 'شنطة إسعافات للبيت أو العربية.', descr_en = 'A first aid kit for home or car.'
 where slug = 'shop-76689' and id = 57 and descr = 'مجهزة للبيت والسيارة';
update products set descr = 'حفاضات أطفال، عبوة اقتصادية.', descr_en = 'Nappies in an economy pack.'
 where slug = 'shop-76689' and id = 58 and descr = 'عبوة اقتصادية';

-- shop-5c44f (beauty, handle mrkz-lmsa-jmal)
update shops set tagline = 'عناية وجمال، وكل خدمة بسعرها.', tagline_en = 'Care and beauty, every service priced on its own.'
 where slug = 'shop-5c44f' and tagline = 'عناية وجمال في مكان واحد';
update products set descr = 'قص وتصفيف في زيارة واحدة.', descr_en = 'A cut and a blow-dry in one visit.'
 where slug = 'shop-5c44f' and id = 59 and descr = 'قص مع سيشوار';
update products set descr = 'مانيكير مع طلاء جل.', descr_en = 'A manicure with gel polish.'
 where slug = 'shop-5c44f' and id = 60 and descr = 'مع طلاء جل';
update products set descr = 'باديكير وتدليك.', descr_en = 'A pedicure and a massage.'
 where slug = 'shop-5c44f' and id = 61 and descr = 'تنظيف وتدليك';
update products set descr = 'تنظيف بشرة في جلسة.', descr_en = 'A face clean-up in one session.'
 where slug = 'shop-5c44f' and id = 62 and descr = 'تنظيف عميق وماسك';
update products set descr = 'مكياج لمناسبة، في المركز.', descr_en = 'Make-up for an occasion, done at the centre.'
 where slug = 'shop-5c44f' and id = 63 and descr = 'مكياج كامل للمناسبات';
update products set descr = 'صبغة شعر بلون تختاره.', descr_en = 'Hair colour in the shade you pick.'
 where slug = 'shop-5c44f' and id = 64 and descr = 'ألوان عالمية';
update products set descr = 'مساج استرخاء، جلسة ٤٥ دقيقة.', descr_en = 'A relaxation massage, 45 minutes.'
 where slug = 'shop-5c44f' and id = 65 and descr = 'جلسة 45 دقيقة';
update products set descr = 'تركيب رموش في جلسة.', descr_en = 'Lashes applied in one session.'
 where slug = 'shop-5c44f' and id = 66 and descr = 'رموش طبيعية';

commit;

select slug, tagline, tagline_en from shops where slug in ('shop-d0e79','shop-76689','shop-5c44f') order by slug;
select slug, id, name, descr, descr_en from products where slug in ('shop-d0e79','shop-76689','shop-5c44f') order by slug, id;
