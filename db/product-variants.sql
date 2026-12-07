-- منتجات بخيارات (variants): عمود products.variants + تحديث الدوال التلاتة
-- applied on 2026-12-07. the old function bodies are kept in schema bak.fn_20261207 on the project.
-- shape: products.variants = [{"name":"وسط","price":45},{"name":"كبير","price":55}]
-- order items carry {"variant":"كبير"} and the price comes from the chosen variant, falling back to products.price.

alter table products add column if not exists variants jsonb;

do $mig$
declare d text; o text;
begin
  select pg_get_functiondef(p.oid) into o from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'shop_save';
  d := replace(o, 'insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out)', 'insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants)');
  if d = o then raise exception 'shop_save: insert columns not found'; end if;
  o := d;
  d := regexp_replace(o, 'else false end\)\s+from jsonb_array_elements\(p_products\) with ordinality', 'else false end), nullif(x->>''variants'','''')::jsonb from jsonb_array_elements(p_products) with ordinality');
  if d = o then raise exception 'shop_save: insert select list not found'; end if;
  o := d;
  d := regexp_replace(o, 'return true;\s*end \$function\$\s*$', $p$update products p set variants = nullif(x->>'variants','')::jsonb from jsonb_array_elements(p_products) x where coalesce(x->>'id','') ~ '^[0-9]+$' and p.id = (x->>'id')::bigint and p.slug = p_slug; return true; end $function$$p$);
  if d = o then raise exception 'shop_save: tail not found'; end if;
  execute d;

  select pg_get_functiondef(p.oid) into o from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'shop_public';
  d := replace(o, '''sold_out'',coalesce(p.sold_out,false)) order by p.sort, p.id)', '''sold_out'',coalesce(p.sold_out,false),''variants'',coalesce(p.variants,''[]''::jsonb)) order by p.sort, p.id)');
  if d = o then raise exception 'shop_public: product object not found'; end if;
  execute d;

  select pg_get_functiondef(p.oid) into o from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'order_create';
  d := regexp_replace(o, 'least\(coalesce\(\(x->>''qty''\)::int,0\),99\) as qty', 'least(coalesce((x->>''qty'')::int,0),99) as qty, nullif(trim(coalesce(x->>''variant'','''')),'''') as vk');
  if d = o then raise exception 'order_create: qty expr not found'; end if;
  o := d;
  d := regexp_replace(o, 'not coalesce\(p\.sold_out,false\)\s+where q\.qty > 0', 'not coalesce(p.sold_out,false) left join lateral (select e->>''name'' as vname, nullif(e->>''price'','''')::numeric as vprice from jsonb_array_elements(coalesce(p.variants,''[]''::jsonb)) e where q.vk is not null and (e->>''name'' = q.vk or e->>''key'' = q.vk) limit 1) v on true where q.qty > 0');
  if d = o then raise exception 'order_create: join site not found'; end if;
  o := d;
  d := regexp_replace(o, 'jsonb_build_object\(''id'',\s*p\.id,\s*''name'',\s*p\.name,\s*''price'',\s*p\.price,\s*''qty'',\s*q\.qty\)', 'jsonb_build_object(''id'',p.id,''name'',case when v.vname is null then p.name else p.name || '' ('' || v.vname || '')'' end,''price'',coalesce(v.vprice,p.price),''qty'',q.qty,''variant'',v.vname)');
  if d = o then raise exception 'order_create: item object not found'; end if;
  o := d;
  d := regexp_replace(o, 'sum\(p\.price\*q\.qty\)', 'sum(coalesce(v.vprice,p.price)*q.qty)');
  if d = o then raise exception 'order_create: sum expr not found'; end if;
  execute d;
end $mig$;
