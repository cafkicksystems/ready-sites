-- Fix: shop_save dropped every brand-new product.
--
-- shop_save(p_slug, p_shop, p_products) inserts products whose payload row has no
-- numeric id, then deletes "products not present in the payload". With an empty
-- id set, `id not in (select ...)` is true for every row, so the rows that were
-- just inserted got deleted in the same call: the dashboard showed "اتضف" and the
-- product was gone on reload. Existing products (which do carry ids) were kept.
--
-- The patch keeps rows created in the same transaction out of that delete.
-- Run once against the Supabase project (it is idempotent and raises if the
-- function body cannot be matched).

do $patch$
declare d text; d2 text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p where p.proname='shop_save' and p.pronamespace='public'::regnamespace;
  if d is null then raise exception 'no shop_save'; end if;
  if position('pg_current_xact_id' in d) > 0 then raise notice 'already patched'; return; end if;
  d2 := regexp_replace(d, 'id\s+not\s+in\s*\(select\s*\(x->>''id''\)::bigint.*?~\s*''\^\[0-9\]\+\$''\)', 'id not in (select (x->>''id'')::bigint from jsonb_array_elements(p_products) x where coalesce(x->>''id'','''') ~ ''^[0-9]+$'') and xmin::text <> pg_current_xact_id()::text');
  if d2 = d then raise exception 'anchor missing'; end if;
  execute d2;
  raise notice 'patched ok';
end $patch$;
