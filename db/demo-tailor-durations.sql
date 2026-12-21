-- ديمو الخياط: خدمات التفصيل كانت dur_min = 0، فمنتقي المواعيد كان بيقول
-- «الخدمة دي مش متظبط لها مدة» بدل ما يعرض مواعيد. اتظبطوا 30 دقيقة زي باقي
-- خدمات الديمو (اتطبق على الإنتاج 2026-12-21 13:46 توقيت القاهرة).
-- «متر قماش قطني» سايبناه 0: ده منتج بالمتر مش موعد.
update products
   set dur_min = 30
 where slug = 'demo-tailor'
   and active
   and coalesce(dur_min, 0) = 0
   and name in ('تفصيل بدلة','تفصيل قميص','تفصيل فستان','تفصيل عباية');

select name, dur_min from products where slug = 'demo-tailor' and active order by sort;
