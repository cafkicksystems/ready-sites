-- Security: dashboard-only (owner) functions that were also executable by `anon`.
--
-- All five guard with `owner_user is distinct from auth.uid()`. That check fails OPEN
-- for a row whose owner_user is null when the caller has no uid: `null is distinct from
-- null` is false, so the guard passes. The 17 demo shops have owner_user = null, so an
-- unauthenticated visitor could change their payment/menu/cod/shipping settings and read
-- their pay queue. Proven live: an anon REST call to shop_ship_set on shop-en01 returned
-- {"ok": true, "free_ship_over": 0}.
--
-- The default PUBLIC grant on a new function is what made them anon-executable; revoking
-- from `anon` alone does nothing while PUBLIC holds it. Revoke from PUBLIC, then grant
-- back to authenticated (the dashboard session) and service_role.
--
-- Every caller in app.js is a dashboard call (rpc(name, args, true) = authed). Nothing on
-- the storefront calls these five.

revoke execute on function public.shop_cod_set(text, numeric) from public, anon;
grant execute on function public.shop_cod_set(text, numeric) to authenticated, service_role;

revoke execute on function public.shop_menu_set(text, boolean) from public, anon;
grant execute on function public.shop_menu_set(text, boolean) to authenticated, service_role;

revoke execute on function public.shop_pay_set(text, text[], text, text) from public, anon;
grant execute on function public.shop_pay_set(text, text[], text, text) to authenticated, service_role;

revoke execute on function public.shop_ship_set(text, numeric) from public, anon;
grant execute on function public.shop_ship_set(text, numeric) to authenticated, service_role;

revoke execute on function public.shop_pay_queue(text) from public, anon;
grant execute on function public.shop_pay_queue(text) to authenticated, service_role;
