/* إصلاح بيانات الديمو: إجمالي الطلب بيتخزن شامل رسوم التوصيل (زي ما order_create بيعمل)،
   وأنا زرعت ٨ طلبات توصيل بإجمالي من غير الرسوم، فصفحة تتبع العميل كانت بتطبع
   «التوصيل 15» وفوقها إجمالي مش محسوب فيه. التصحيح: الإجمالي = مجموع الأصناف + الرسوم + رسوم الدفع عند الاستلام − الخصم.
   مش بيلمس غير الصفوف اللي فيها نفس الخلل (إجمالي = مجموع الأصناف والرسوم أكبر من صفر). */
update orders o
   set total = sub + coalesce(o.fee,0) + coalesce(o.cod_fee,0) - coalesce(o.discount,0)
  from (select id, (select coalesce(sum((x->>'price')::numeric*(x->>'qty')::int),0) from jsonb_array_elements(items) x) as sub
          from orders where slug = 'shop-demo-elite') q
 where o.id = q.id
   and abs(o.total - q.sub) < 0.009
   and (coalesce(o.fee,0) + coalesce(o.cod_fee,0) - coalesce(o.discount,0)) <> 0;

with o as (
  select total, coalesce(fee,0) fee, coalesce(cod_fee,0) cod_fee, coalesce(discount,0) discount,
         (select coalesce(sum((x->>'price')::numeric*(x->>'qty')::int),0) from jsonb_array_elements(items) x) as sub
  from orders)
select 'orders='||count(*)::text||' mismatched='||count(*) filter (where abs(total-(sub+fee+cod_fee-discount))>0.009)::text as out from o;