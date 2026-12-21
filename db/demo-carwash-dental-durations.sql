-- ديمو المغسلة والعيادة: خدمات حقيقية كانت dur_min = 0، فمنتقي المواعيد كان
-- بيقول «الخدمة دي مش متظبط لها مدة» بدل ما يعرض مواعيد. اتظبطوا 30 دقيقة زي
-- باقي خدمات نفس المحل (اتطبق على الإنتاج 2026-12-21 13:50 توقيت القاهرة).
-- ملاحظة: products.slug هو slug المحل مش الهاندل — mgsla-alnkba = shop-165e9،
-- ayada-d-ahmd-llasnan = shop-68234. الاشتراكات والمنتجات بالمتر/العلبة سايبينها 0.
update products set dur_min = 30
 where active and coalesce(dur_min, 0) = 0
   and ((slug = 'shop-165e9' and name in ('حماية سيراميك','ديتيلينج كامل'))
     or (slug = 'shop-68234' and name = 'تقويم أسنان'));

select slug, name, dur_min from products
 where slug in ('shop-165e9','shop-68234') and active and coalesce(dur_min,0) = 0
 order by slug, sort;
