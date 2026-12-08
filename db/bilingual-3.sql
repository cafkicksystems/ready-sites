-- متجر بلغتين (شريحة 3): shop_save يحفظ الاسم والوصف والقسم بالإنجليزي، ولغة المحل.
-- الحقول الجديدة اختيارية: لو المفتاح مش موجود في الطلب القيمة القديمة بتفضل زي ما هي،
-- ولو موجود وفاضي يبقى المستخدم بيمسحها. لغة المحل بتتقبل 'ar' أو 'en' بس.
do $mig$
declare d text; o text; n int;
begin
  select pg_get_functiondef(p.oid) into o from pg_proc p join pg_namespace n2 on n2.oid = p.pronamespace
    where n2.nspname = 'public' and p.proname = 'shop_save';
  if o is null then raise exception 'shop_save not found'; end if;

  -- 1) أعمدة الإدخال
  n := (length(o) - length(replace(o, 'insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants)', ''))) / length('insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants)');
  if n <> 1 then raise exception 'shop_save: insert columns found % times', n; end if;
  o := replace(o,
    'insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants)',
    'insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants,name_en,descr_en,category_en)');

  -- 2) قيم الإدخال (آخر عمود قبل from)
  n := (length(o) - length(replace(o, 'nullif(x->>''variants'','''')::jsonb from jsonb_array_elements(p_products) with ordinality', ''))) / length('nullif(x->>''variants'','''')::jsonb from jsonb_array_elements(p_products) with ordinality');
  if n <> 1 then raise exception 'shop_save: insert select tail found % times', n; end if;
  o := replace(o,
    'nullif(x->>''variants'','''')::jsonb from jsonb_array_elements(p_products) with ordinality',
    'nullif(x->>''variants'','''')::jsonb, nullif(x->>''name_en'',''''), nullif(x->>''descr_en'',''''), nullif(x->>''category_en'','''') from jsonb_array_elements(p_products) with ordinality');

  -- 3) التحديث: بعد sold_out مباشرة
  n := (length(o) - length(replace(o, 'else p.sold_out end)', ''))) / length('else p.sold_out end)');
  if n <> 1 then raise exception 'shop_save: update tail found % times', n; end if;
  o := replace(o,
    'else p.sold_out end)',
    'else p.sold_out end), name_en = case when x ? ''name_en'' then nullif(x->>''name_en'','''') else p.name_en end, descr_en = case when x ? ''descr_en'' then nullif(x->>''descr_en'','''') else p.descr_en end, category_en = case when x ? ''category_en'' then nullif(x->>''category_en'','''') else p.category_en end');

  -- 4) لغة المحل
  n := (length(o) - length(replace(o, 'hero = coalesce(p_shop->>''hero'', hero),', ''))) / length('hero = coalesce(p_shop->>''hero'', hero),');
  if n <> 1 then raise exception 'shop_save: shops hero line found % times', n; end if;
  o := replace(o,
    'hero = coalesce(p_shop->>''hero'', hero),',
    'hero = coalesce(p_shop->>''hero'', hero), lang = case when coalesce(p_shop->>''lang'','''') in (''ar'',''en'') then p_shop->>''lang'' else lang end,');

  execute o;
end $mig$;
