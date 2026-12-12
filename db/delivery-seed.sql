-- a new shop starts with its niche's delivery numbers instead of 0 / 0 / no areas,
-- and the dashboard only pre-fills while the owner has never saved that panel.
alter table public.shops add column if not exists delivery_set boolean not null default false;

create or replace function public.shops_delivery_seed() returns trigger
language plpgsql as $$
declare d jsonb;
begin
  if coalesce(new.delivery_set,false) then return new; end if;
  if coalesce(new.delivery_fee,0) = 0 and coalesce(new.min_order,0) = 0
     and jsonb_array_length(coalesce(new.delivery_areas,'[]'::jsonb)) = 0 then
    d := public.delivery_defaults(new.template);
    new.delivery_fee := coalesce((d->>'fee')::numeric, 0);
    new.min_order    := coalesce((d->>'min')::numeric, 0);
  end if;
  return new;
end $$;

drop trigger if exists shops_delivery_seed_trg on public.shops;
create trigger shops_delivery_seed_trg before insert on public.shops
  for each row execute function public.shops_delivery_seed();
