-- Shipping money, part 1: a free-delivery threshold the server enforces.
-- shops.free_ship_over = 0 means "off" (every existing shop keeps its current behaviour).
alter table public.shops add column if not exists free_ship_over numeric not null default 0;

-- the dashboard sets it; owner only, same shape as shop_pay_set
create or replace function public.shop_ship_set(p_slug text, p_free_over numeric)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare s shops%rowtype;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set free_ship_over = least(greatest(coalesce(p_free_over,0),0),1000000) where slug = s.slug;
  return jsonb_build_object('ok',true,'free_ship_over',least(greatest(coalesce(p_free_over,0),0),1000000));
end $function$;
grant execute on function public.shop_ship_set(text,numeric) to authenticated;

-- order_create: when the discounted subtotal reaches the threshold, delivery is free.
-- The rule lives on the server so the customer can never send a fee of their own.
do $$
declare d text; n text;
begin
  select pg_get_functiondef('public.order_create'::regproc) into d;
  if position('free_ship_over' in d) > 0 then raise notice 'order_create already patched'; return; end if;
  if position('v_total := greatest(0, v_sub - v_disc) + v_fee;' in d) = 0 then
    raise exception 'order_create: total line not found';
  end if;
  n := replace(d,
    'v_total := greatest(0, v_sub - v_disc) + v_fee;',
    'if v_fee > 0 and coalesce(s.free_ship_over,0) > 0 and (v_sub - v_disc) >= s.free_ship_over then v_fee := 0; end if; v_total := greatest(0, v_sub - v_disc) + v_fee;');
  execute n;
end $$;

-- the shop page needs the threshold to draw the cart progress bar
do $$
declare d text; n text;
begin
  select pg_get_functiondef('public.shop_public'::regproc) into d;
  if position('free_ship_over' in d) > 0 then raise notice 'shop_public already patched'; return; end if;
  if position($q$'min_order',coalesce(s.min_order,0)$q$ in d) = 0 then
    raise exception 'shop_public: min_order key not found';
  end if;
  n := replace(d, $q$'min_order',coalesce(s.min_order,0)$q$, $q$'min_order',coalesce(s.min_order,0),'free_ship_over',coalesce(s.free_ship_over,0)$q$);
  execute n;
end $$;
