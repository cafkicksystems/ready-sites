-- delivery economics: a typo stop on the numbers a shop sets, and per-niche starting numbers.
-- The order path already recomputes prices, the minimum, area fees and the total on the server;
-- this file is only about what an owner can store, and about never showing him a blank box.

-- ceilings, chosen to stop a typo, not to set policy:
--   delivery fee   0..500   (a real Cairo delivery is 10-60; 500 is a distant-area fee, 999999 is a typo)
--   minimum order  0..5000  (above any normal cart; still lets a wholesale shop set a real floor)
--   cod surcharge  0..200   (a surcharge, not a second delivery fee)
--   area fee       0..500, at most 20 areas, names unique after trimming, each name <= 60 chars
create or replace function public.shops_delivery_clamp() returns trigger
language plpgsql as $$
declare a jsonb; seen text[] := '{}'; out_a jsonb := '[]'::jsonb; nm text; fe numeric;
begin
  new.delivery_fee := least(greatest(coalesce(new.delivery_fee,0),0), 500);
  new.min_order    := least(greatest(coalesce(new.min_order,0),0), 5000);
  new.cod_fee      := least(greatest(coalesce(new.cod_fee,0),0), 200);
  if jsonb_typeof(coalesce(new.delivery_areas,'[]'::jsonb)) = 'array' then
    for a in select * from jsonb_array_elements(new.delivery_areas) loop
      nm := btrim(coalesce(a->>'name',''));
      continue when nm = '' or length(nm) > 60;
      continue when lower(nm) = any(seen);
      seen := seen || lower(nm);
      fe := least(greatest(coalesce(nullif(a->>'fee','')::numeric,0),0), 500);
      out_a := out_a || jsonb_build_object('name', nm, 'fee', fe);
      exit when jsonb_array_length(out_a) >= 20;
    end loop;
  end if;
  new.delivery_areas := out_a;
  return new;
end $$;

drop trigger if exists shops_delivery_clamp_trg on public.shops;
create trigger shops_delivery_clamp_trg before insert or update of delivery_fee, min_order, cod_fee, delivery_areas on public.shops
  for each row execute function public.shops_delivery_clamp();

-- what a new shop starts with, per niche, so the box is never 0 / 0 / empty.
-- the owner sees these as his own numbers and edits them; nothing here is enforced anywhere else.
create or replace function public.delivery_defaults(p_template text) returns jsonb
language sql stable as $$
  select case coalesce(p_template,'')
    when 'cafe'     then jsonb_build_object('fee',15,'min',50)
    when 'shop'     then jsonb_build_object('fee',20,'min',100)
    when 'bakery'   then jsonb_build_object('fee',20,'min',80)
    when 'pharmacy' then jsonb_build_object('fee',15,'min',0)
    when 'flowers'  then jsonb_build_object('fee',25,'min',0)
    when 'clothes'  then jsonb_build_object('fee',30,'min',0)
    when 'elec'     then jsonb_build_object('fee',30,'min',0)
    else jsonb_build_object('fee',20,'min',0)
  end;
$$;
revoke all on function public.delivery_defaults(text) from public;
grant execute on function public.delivery_defaults(text) to anon, authenticated;
