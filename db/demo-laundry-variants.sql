/* تريد تاني في الديمو غير الكافيه: المغسلة. «غسيل 5 كيلو» بخيارين بسعرين
   (عادي 70 / مستعجل 100) عشان الكتالوج ما يبقاش كله كافيهات، والخيار يبان
   من الكارت لشيت الاختيار للسلة. محل الديمو بس، ومفيش أي محل حقيقي هنا. */
update products
   set variants = '[{"name":"عادي","name_en":"Standard","price":70},{"name":"مستعجل","name_en":"Express","price":100}]'::jsonb
 where slug = 'demo-laundry' and name = 'غسيل 5 كيلو'
   and coalesce(jsonb_array_length(coalesce(variants,'[]'::jsonb)),0) = 0;
