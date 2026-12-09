-- منتجات القالب: عمود products.from_template
-- applied on 2026-12-09. rollback: restore the two bodies from bak.fn_20261209, then drop the column.
-- shape: a row seeded from a template carries from_template = true. The dashboard checklist
-- stops counting those rows as the owner's own content. Nothing a customer sees changes:
-- shop_public lists its columns one by one and never includes this column.

alter table products add column if not exists from_template boolean not null default false;

do $mig$
declare d text; o text;
begin
  create schema if not exists bak;
  create table if not exists bak.fn_20261209 (proname text primary key, body text, saved_at timestamptz default now());

  select pg_get_functiondef(p.oid) into o from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'shop_save';
  if o is null then raise exception 'shop_save not found'; end if;
  insert into bak.fn_20261209(proname, body) values ('shop_save', o)
    on conflict (proname) do update set body = excluded.body, saved_at = now();

  -- 1) المفتاح الجديد يتقبل بدل ما يتسجل كمفتاح مجهول
  d := replace(o, '''soldOut'',''variants'',''name_en'',''descr_en'',''category_en'');',
                  '''soldOut'',''variants'',''name_en'',''descr_en'',''category_en'',''fromTemplate'');');
  if d = o then raise exception 'shop_save: product key list not found'; end if;
  o := d;

  -- 2) التحديث: العلم بيتحفظ زي ما هو، ولو المالك غيّر الاسم أو الصورة الصف بقى صفه
  d := replace(o,
    'sold_out = (case when coalesce(x->>''soldOut'','''') in (''true'',''false'') then (x->>''soldOut'')::boolean else p.sold_out end), name_en',
    'sold_out = (case when coalesce(x->>''soldOut'','''') in (''true'',''false'') then (x->>''soldOut'')::boolean else p.sold_out end), from_template = case when coalesce(x->>''fromTemplate'','''') in (''true'',''false'') then (x->>''fromTemplate'')::boolean when p.from_template and (coalesce(x->>''name'','''') is distinct from coalesce(p.name,'''') or coalesce(x->>''image'','''') is distinct from coalesce(p.image,'''')) then false else p.from_template end, name_en');
  if d = o then raise exception 'shop_save: update list not found'; end if;
  o := d;

  -- 3) الإدخال: صف جديد من غير المفتاح = صف المالك، مش صف قالب
  d := replace(o, 'insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants,name_en,descr_en,category_en)',
                  'insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants,name_en,descr_en,category_en,from_template)');
  if d = o then raise exception 'shop_save: insert columns not found'; end if;
  o := d;

  d := replace(o, 'nullif(x->>''descr_en'',''''), nullif(x->>''category_en'','''') from jsonb_array_elements(p_products) with ordinality as t(x, ord)',
    'nullif(x->>''descr_en'',''''), nullif(x->>''category_en'',''''), (case when coalesce(x->>''fromTemplate'','''') in (''true'',''false'') then (x->>''fromTemplate'')::boolean else false end) from jsonb_array_elements(p_products) with ordinality as t(x, ord)');
  if d = o then raise exception 'shop_save: insert select list not found'; end if;
  o := d;

  if position('from_template' in o) = 0 or position('fromTemplate' in o) = 0 then raise exception 'shop_save: patch did not land'; end if;
  execute o;

  select pg_get_functiondef(p.oid) into o from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'shop_admin';
  if o is null then raise exception 'shop_admin not found'; end if;
  insert into bak.fn_20261209(proname, body) values ('shop_admin', o)
    on conflict (proname) do update set body = excluded.body, saved_at = now();

  -- 4) الداشبورد بيقرا المنتجات من shop_admin: المفتاح يرجعلها camelCase زي ما بتبعت،
  --    والعمود الخام ميتشالش عشان الحفظ ميعتبرهوش مفتاح مجهول
  d := replace(o, 'jsonb_agg(to_jsonb(p) order by p.sort,p.id)',
    'jsonb_agg((to_jsonb(p) - ''from_template'') || jsonb_build_object(''fromTemplate'', coalesce(p.from_template,false)) order by p.sort,p.id)');
  if d = o then raise exception 'shop_admin: product agg not found'; end if;
  o := d;
  if position('fromTemplate' in o) = 0 then raise exception 'shop_admin: patch did not land'; end if;
  execute o;
end $mig$;

-- عرض تعليم الصفوف القديمة (من غير تعليم): القالب اتحفظ قبل العمود، ومش بنلمس محلات حد

-- تكميل بعد التطبيق: تغيير الاسم لوحده مش بيخلي الصورة صورة المالك،
-- فالصف بيفضل صف قالب لحد ما الصورة نفسها تتغير.
do $mig2$
declare d text; o text;
begin
  select pg_get_functiondef(p.oid) into o from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'shop_save';
  d := replace(o, 'when p.from_template and (coalesce(x->>''name'','''') is distinct from coalesce(p.name,'''') or coalesce(x->>''image'','''') is distinct from coalesce(p.image,'''')) then false',
                  'when p.from_template and coalesce(x->>''image'','''') is distinct from coalesce(p.image,'''') then false');
  if d = o then raise exception 'shop_save: clear condition not found'; end if;
  execute d;
end $mig2$;
