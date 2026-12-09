-- خيار خلص: variants[i].sold داخل jsonb الموجود، من غير عمود جديد
-- applied on 2026-12-09. rollback: restore the two bodies from bak.fn_20261209v.
-- shape: products.variants = [{"name":"وسط","price":45},{"name":"كبير","price":55,"sold":true}]
-- order_create / order_create_checked بيرفضوا الخيار اللي عليه sold ويرجعوا اسمه،
-- والمنتج بيفضل يتطلب من الخيارات التانية.

do $mig$
declare d text; o text; v_hit int := 0;
  r record;
  v_check text := $c$
  /* خيار خلص: العميل ممكن يبعت خيار عليه sold من سلة قديمة أو من بره الواجهة — السيرفر هو الحكم */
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
  v_marker text := 'if v_sold is not null then return jsonb_build_object(''ok'',false,''error'',''sold_out'',''names'',v_sold); end if;';
begin
  create schema if not exists bak;
  create table if not exists bak.fn_20261209v (proname text primary key, body text, saved_at timestamptz default now());

  /* order_create_checked مجرد غلاف بيرفض التكرار وبينادي order_create — الفحص بيتحط في order_create */
  for r in select p.oid, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname in ('order_create','order_create_checked') order by p.proname loop
    o := pg_get_functiondef(r.oid);
    insert into bak.fn_20261209v(proname, body) values (r.proname, o)
      on conflict (proname) do update set body = excluded.body, saved_at = now();
    if position('from jsonb_array_elements(p_items) x' in o) = 0 then continue; end if;
    if position('خيار خلص: السلة القديمة' in o) > 0 then continue; end if;   -- اتظبط قبل كده
    if position(v_marker in o) > 0 then
      d := replace(o, v_marker, v_marker || v_check);
    else
      /* النسخة اللي مالهاش المتغير v_sold: نحط الفحص بعد فحص المنتج اللي خلص أو قبل حساب الإجمالي */
      d := replace(o, 'select jsonb_agg(jsonb_build_object(''id'',p.id,', v_check || '  select jsonb_agg(jsonb_build_object(''id'',p.id,');
      if d = o then
        d := replace(o, 'v_total := greatest(0,', v_check || '  v_total := greatest(0,');
      end if;
    end if;
    if d = o then continue; end if;
    execute d;
    v_hit := v_hit + 1;
  end loop;

  if v_hit = 0 then raise exception 'variant sold check: no order function patched'; end if;
end $mig$;
