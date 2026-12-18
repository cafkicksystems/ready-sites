-- Clothes, tailor, and the three demos that still say "test".
--
-- Clothes: the tagline promised both the newest fashion and the cheapest price, which nobody can
-- check. It now says who the shop is for and that each piece is priced. The office deliberately
-- wrote no item lines here: fabric, sizes and colours would be invented, and an invented size on a
-- clothing demo is the same lie as a speed promise. The names stay as they are.
--
-- Tailor: it had no tagline at all, so the page fell back to a boilerplate line, and its eight items
-- had short filler descriptions. Both replaced with the office's copy.
--
-- The test shops: three demo rows are named as tests, and one of them is a byte-for-byte duplicate
-- of the clothes demo. A demo called "test" undoes everything else, so they are retired, not
-- deleted: the row and its items stay, and the page they serve is the closed-shop page instead of a
-- shop. Undo is one update setting retired back to false.
--
-- Only these rows, only where the old value still holds, nothing deleted, safe to run twice.

begin;

-- clothes: tagline only, on the demo the catalog links
update shops set tagline = 'هدوم للراجل والست، وكل قطعة بسعرها.', tagline_en = 'Clothes for men and women, every piece priced on its own.'
 where slug = 'shop-726b4' and tagline = 'أحدث الموضة بأسعار مناسبة';

-- tailor: the tagline it never had, and the eight lines
update shops set tagline = 'تفصيل وتعديل، على مقاسك.', tagline_en = 'Cutting and alterations, to your measurements.'
 where slug = 'demo-tailor' and coalesce(tagline, '') = '';
update products set descr = 'بدلة تتفصل على مقاسك.', descr_en = 'A suit cut to your measurements.'
 where slug = 'demo-tailor' and id = 2506 and descr = 'قياسين وتجربة';
update products set descr = 'قميص يتفصل على مقاسك.', descr_en = 'A shirt cut to your measurements.'
 where slug = 'demo-tailor' and id = 2507 and descr = 'قماش على اختيارك';
update products set descr = 'فستان يتفصل على مقاسك.', descr_en = 'A dress cut to your measurements.'
 where slug = 'demo-tailor' and id = 2508 and descr = 'قياس وتجربة';
update products set descr = 'عباية تتفصل على مقاسك.', descr_en = 'An abaya cut to your measurements.'
 where slug = 'demo-tailor' and id = 2509 and descr = 'قص واسع ومريح';
update products set descr = 'تعديل طول أو مقاس البنطلون.', descr_en = 'Trousers shortened or taken in.'
 where slug = 'demo-tailor' and id = 2510 and descr = 'تقصير أو تضييق';
update products set descr = 'تضييق قميص على المقاس.', descr_en = 'A shirt taken in to fit.'
 where slug = 'demo-tailor' and id = 2511 and descr = 'تعديل من الجناب';
update products set descr = 'قماش قطني، بيتباع بالمتر.', descr_en = 'Cotton fabric, sold by the metre.'
 where slug = 'demo-tailor' and id = 2512 and descr = 'عرض 150 سم';
update products set descr = 'تركيب سحاب في القطعة.', descr_en = 'A zip fitted to the garment.'
 where slug = 'demo-tailor' and id = 2513 and descr = 'سحاب مخفي أو عادي';

-- supermarket: no tagline at all, so the page opened on the generated boilerplate line
update shops set tagline = 'بقالة وخضار وألبان، وكل حاجة بسعرها.', tagline_en = 'Groceries, vegetables and dairy, every item priced on its own.'
 where slug = 'demo-shop' and coalesce(tagline, '') = '';

-- the three that say "test": retired, not deleted
update shops set retired = true
 where slug in ('shop-70499','shop-0aa49','salon-test-1f919')
   and coalesce(retired, false) = false;

commit;

select slug, handle, name, coalesce(tagline,'') as tagline, coalesce(retired, false) as retired from shops
 where slug in ('shop-726b4','shop-70499','shop-0aa49','salon-test-1f919','demo-tailor','demo-shop') order by slug;
select id, name, descr, descr_en from products where slug = 'demo-tailor' order by id;
