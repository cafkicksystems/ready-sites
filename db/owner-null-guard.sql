-- Defence in depth for the same five owner-only functions.
--
-- `owner_user is distinct from auth.uid()` is null-safe: for a caller WITH a uid and an
-- ownerless row it is true, so it denies (verified live: a signed-in non-owner calling
-- shop_ship_set on demo shop-en01 got {"ok":false,"error":"auth"}). It only fails open
-- when both sides are null, i.e. a caller with no uid. The anon grant is gone
-- (db/anon-exec-revoke.sql), so that path is closed at the grant.
--
-- This adds the explicit null-owner denial so the fence does not depend on the grant, and
-- so a future caller role without a uid cannot reach an ownerless row. No behaviour change
-- for an owned row: owner_user is not null there, so the added disjunct is false.

do $$
declare r record; d text;
begin
  for r in select p.oid from pg_proc p join pg_namespace n on n.oid=p.pronamespace
           where n.nspname='public'
             and p.proname in ('shop_cod_set','shop_menu_set','shop_pay_set','shop_ship_set','shop_pay_queue') loop
    d := pg_get_functiondef(r.oid);
    if d like '%if s.owner_user is distinct from auth.uid() then%' and d not like '%owner_user is null or%' then
      d := replace(d, 'if s.owner_user is distinct from auth.uid() then', 'if s.owner_user is null or s.owner_user is distinct from auth.uid() then');
      execute d;
    end if;
  end loop;
end $$;
