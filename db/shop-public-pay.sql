-- shop_public carries the owner's manual-payment instructions, so the storefront can show
-- "send to <number>" before an order exists and again on the confirmation screen.
-- Before this, shops.pay existed but no public reader, so the shop page could not show it.
do $$
declare d text; n text;
begin
  select pg_get_functiondef('public.shop_public'::regproc) into d;
  if position('''pay''' in d) > 0 then raise notice 'shop_public already has pay'; return; end if;
  if position($q$'cod_fee',coalesce(s.cod_fee,0)$q$ in d) = 0 then raise exception 'shop_public: cod_fee key not found'; end if;
  n := replace(d, $q$'cod_fee',coalesce(s.cod_fee,0)$q$, $q$'cod_fee',coalesce(s.cod_fee,0),'pay',coalesce(s.pay,'{}'::jsonb)$q$);
  if position('''pay''' in n) = 0 then raise exception 'shop_public patch failed'; end if;
  execute n;
end $$;
