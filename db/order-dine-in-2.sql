-- Two follow-ups to order-dine-in.sql.
-- 1. The archive has its own address column, so its rows can be told apart too instead of staying null.
-- 2. shop_dine_in_set was created with the default grant to PUBLIC; anon has no business calling it
--    (it refuses anyway, but it should not be reachable at all).

update public.orders_archive
   set svc_mode = case when address = 'استلام من الفرع' then 'pickup' else 'delivery' end
 where svc_mode is null;

revoke execute on function public.shop_dine_in_set(text, boolean) from anon;
revoke execute on function public.shop_dine_in_set(text, boolean) from public;

notify pgrst, 'reload schema';
