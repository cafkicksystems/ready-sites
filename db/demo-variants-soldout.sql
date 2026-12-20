/* الديمو كان كله سعر واحد ومفيش خلص ومفيش خيارات، فمفيش حاجة بتختبر قايمة اختيارات
   ولا صنف خلص ولا سعر بيتغير مع الاختيار. بنحط على كافيه النخبة:
   - كابتشينو بخيارين بسعرين (وسط/كبير) مع الاسم الإنجليزي.
   - تشيز كيك مخلص.
   وبنحط نفس الخيار على محل الاختبار (fixture-cafe) عشان أقدر أكمل طلب حقيقي بخيار،
   لأن محلات الديمو بترفض الطلبات. مفيش محل حقيقي بيتلمس. */
update products
   set variants = '[{"name":"وسط","name_en":"Medium","price":65},{"name":"كبير","name_en":"Large","price":80}]'::jsonb
 where slug = 'shop-demo-elite' and name = 'كابتشينو'
   and coalesce(jsonb_array_length(coalesce(variants,'[]'::jsonb)),0) = 0;

update products
   set variants = '[{"name":"وسط","name_en":"Medium","price":65},{"name":"كبير","name_en":"Large","price":80}]'::jsonb
 where slug = 'shop-fixture-cafe' and name = 'كابتشينو'
   and coalesce(jsonb_array_length(coalesce(variants,'[]'::jsonb)),0) = 0;

update products set sold_out = true
 where slug = 'shop-demo-elite' and name = 'تشيز كيك' and coalesce(sold_out,false) = false;

