/* Rollback for db/coupon-release.sql: restore the previous order_status body and drop the flag.
   Dropping the column first is not required; leaving it is harmless. */
begin;
CREATE OR REPLACE FUNCTION public.order_status(p_slug text, p_order bigint, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := lower(coalesce(p_status,'new'));
begin
  if auth.uid() is null or not exists (select 1 from shops where slug=p_slug and owner_user=auth.uid()) then return false; end if;
  if v not in ('new','preparing','ready','done','cancelled') then return false; end if;
  update orders set status_times = case when coalesce(status_times,'{}'::jsonb) ? v then status_times else coalesce(status_times,'{}'::jsonb) || jsonb_build_object(v, to_jsonb(now())) end, status=v, status_at=now() where id=p_order and slug=p_slug;
  return true;
end $function$
;

alter table public.orders drop column if exists coupon_released;

commit;
