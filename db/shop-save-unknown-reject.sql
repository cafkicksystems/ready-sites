-- shop_save accepted a product key it did not know and dropped it in silence, so a wrong field
-- name (sold_out for soldOut) saved nothing and reported success. The guard already collected
-- unknown product keys and logged them; now it raises, so the first wrong name fails loudly.
-- The log insert goes with the notice: a raise rolls the transaction back, so it could never write.
--
-- The shop-scope guard is left as it was on purpose. shop_save_unknown_keys shows 'template'
-- arriving on shop saves, and rejecting shop keys today would break saving the settings form
-- until that is understood.
do $patch$
declare d text; d2 text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p
    where p.proname='shop_save' and p.pronamespace='public'::regnamespace;
  if d is null then raise exception 'no shop_save'; end if;
  if position('raise exception ''shop_save: unknown product keys' in d) > 0 then
    raise notice 'already patched'; return;
  end if;
  if position('unknown product keys' in d) = 0 then raise exception 'anchor missing'; end if;
  d2 := regexp_replace(d,
    'raise notice ''shop_save: unknown product keys %''[\s\S]{0,60}v_unknown;',
    'raise exception ''shop_save: unknown product keys: use the field names the editor sends (%)'', v_unknown;');
  if d2 = d then raise exception 'notice not replaced'; end if;
  d2 := regexp_replace(d2,
    '[\s]*insert into shop_save_unknown_keys \(slug, scope, key\) select p_slug, ''product''[\s\S]*?hits \+ 1;',
    '', 'g');
  execute d2;
  raise notice 'patched ok';
end $patch$;
