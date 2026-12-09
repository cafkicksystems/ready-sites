-- Second half of the same fix: shop_save logged an unknown shop key and dropped it, so a wrong
-- name in a settings save returned true and changed nothing.
--
-- Before rejecting, the 'template' entries in shop_save_unknown_keys were traced: four hits, all
-- on throwaway slugs created tonight between 03:13 and 03:22, which were my own fixtures passing
-- template in the payload. The dashboard's real save shapes were read out of dashboard.html and
-- checked key by key against the allowlist -- {closed}, {theme, hero}, and the settings form patch
-- (name, tagline, lang, name_en, tagline_en, address_en, hours_en, phone, whatsapp, hours,
-- currency, address, schedule_on, prep_minutes, social, gallery, menu_order, delivery_fee,
-- min_order, delivery_areas) -- and every one of them is allowed. So nothing legitimate sends an
-- unknown shop key, and the guard can raise like the product one.
do $patch$
declare d text; d2 text; i1 int; i2 int; i3 int;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p
    where p.proname='shop_save' and p.pronamespace='public'::regnamespace;
  if position('raise exception ''shop_save: unknown shop keys' in d) > 0 then
    raise notice 'already patched'; return;
  end if;
  i1 := strpos(d, 'raise notice ''shop_save: unknown shop keys');
  if i1 = 0 then raise exception 'shop notice missing'; end if;
  d2 := substr(d, 1, i1 - 1) || 'raise exception ''shop_save: unknown shop keys: use the field names the editor sends (%)'', v_unknown;' || substr(d, i1 + 58);
  i2 := strpos(substr(d2, i1), 'insert into shop_save_unknown_keys');
  if i2 = 0 then raise exception 'shop insert missing'; end if;
  i3 := strpos(substr(d2, i1 + i2 - 1), ';');
  if i3 = 0 then raise exception 'no semicolon'; end if;
  d2 := substr(d2, 1, i1 + i2 - 2) || substr(d2, i1 + i2 - 1 + i3);
  execute d2;
  raise notice 'patched shop scope';
end $patch$;
