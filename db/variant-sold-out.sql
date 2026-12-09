do $mig$
declare
  r record; o text; d text; lines text[]; i int; idx int; v_hit int := 0;
  v_check text := $c$  /* خيار خلص: السلة القديمة أو طلب من بره الواجهة — السيرفر هو الحكم */
  if exists (
    select 1 from (select distinct (x->>'id')::bigint as id, nullif(trim(coalesce(x->>'variant','')),'') as vk
                     from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int,0) > 0) q
      join products p on p.id = q.id and p.slug = p_slug
     where q.vk is not null and exists (
       select 1 from jsonb_array_elements(coalesce(p.variants,'[]'::jsonb)) e
        where (e->>'name' = q.vk or e->>'key' = q.vk) and coalesce((e->>'sold')::boolean,false))
  ) then
    return jsonb_build_object('ok',false,'error','sold_out','names',(
      select jsonb_agg(p.name || ' (' || q.vk || ')')
        from (select distinct (x->>'id')::bigint as id, nullif(trim(coalesce(x->>'variant','')),'') as vk
                from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int,0) > 0) q
        join products p on p.id = q.id and p.slug = p_slug
       where q.vk is not null and exists (
         select 1 from jsonb_array_elements(coalesce(p.variants,'[]'::jsonb)) e
          where (e->>'name' = q.vk or e->>'key' = q.vk) and coalesce((e->>'sold')::boolean,false))));
  end if;
$c$;
begin
  create schema if not exists bak;
  create table if not exists bak.fn_20261209v2 (proname text primary key, body text, saved_at timestamptz default now());

  for r in select p.oid, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname in ('order_create','order_create_checked') order by p.proname loop
    o := pg_get_functiondef(r.oid);
    if position('خيار خلص: السلة القديمة' in o) > 0 then continue; end if;
    if position('p_items' in o) = 0 or position('p_slug' in o) = 0 then continue; end if;

    insert into bak.fn_20261209v2(proname, body) values (r.proname, o)
      on conflict (proname) do update set body = excluded.body, saved_at = now();

    lines := regexp_split_to_array(o, E'\n');
    idx := null;
    /* آخر سطر بيرفض منتج خلص: الفحص بتاعنا بيتحط بعده بالظبط */
    for i in 1 .. array_length(lines,1) loop
      if lines[i] like '%sold_out%' and lines[i] like '%return jsonb_build_object%' then idx := i; end if;
    end loop;
    if idx is null then
      for i in 1 .. array_length(lines,1) loop
        if lines[i] like '%v_items%' and lines[i] like '%select jsonb_agg%' then idx := i - 1; exit; end if;
      end loop;
    end if;
    if idx is null or idx < 1 then continue; end if;

    d := array_to_string(lines[1:idx], E'\n') || E'\n' || v_check || array_to_string(lines[idx+1:array_length(lines,1)], E'\n');
    if d = o then continue; end if;
    execute d;
    v_hit := v_hit + 1;
  end loop;

  if v_hit = 0 then raise exception 'variant sold check: nothing patched'; end if;
  raise notice 'patched % order function(s)', v_hit;
end $mig$;

select p.proname,
       (position('خيار خلص: السلة القديمة' in pg_get_functiondef(p.oid)) > 0) as variant_check_landed,
       (position('sold_out' in pg_get_functiondef(p.oid)) > 0) as product_check_kept,
       length(pg_get_functiondef(p.oid)) as body_len
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('order_create','order_create_checked')
 order by 1;
