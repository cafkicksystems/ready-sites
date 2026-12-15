/* A cancelled order gives its coupon use back — once, and only on a real cancellation.
   Rule (main, 2026-12-15): keep the increment at creation, because that is what stops two
   customers racing for the last use of a code. Release the use when the order reaches the
   terminal cancelled state.
   - Idempotent in the database: the release is guarded by orders.coupon_released, so a second
     call finds nothing to update and cannot hand out a use that was really spent.
   - Only status = 'cancelled' releases. No other status, no partial refund, nothing reversible.
   - Leaving cancelled back to a live status takes the use again, so cancel/un-cancel cannot farm
     the cap.
   - The per-phone used-before rule is unchanged: coupon_eval already ignores cancelled orders,
     so a released use goes to someone else, which is the point.
   Not applied to the database from this file's author: main's rule is that SQL lands with the
   release. Apply in one transaction, then run the two checks at the bottom. */
begin;

alter table public.orders add column if not exists coupon_released boolean not null default false;

CREATE OR REPLACE FUNCTION public.order_status(p_slug text, p_order bigint, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := lower(coalesce(p_status,'new')); v_row record;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug=p_slug and owner_user=auth.uid()) then return false; end if;
  if v not in ('new','preparing','ready','done','cancelled') then return false; end if;
  /* استخدام الكوبون بيرجع مرة واحدة بس لما الطلب يتلغي فعلاً، والعلامة على الطلب نفسه هي اللي
     بتضمن ده: التحديث مش بيحصل غير لو العلامة لسه false، فمفيش إرجاع مرتين مهما اتنادى الأمر.
     ولو الطلب رجع من الإلغاء لحالة شغالة، الاستخدام بيترجع يتحسب تاني عشان الحد الأقصى ما يتفتحش. */
  if v = 'cancelled' then
    update orders set coupon_released = true
      where id = p_order and slug = p_slug and coalesce(coupon,'') <> '' and coupon_released = false
      returning slug, coupon into v_row;
    if found then
      update coupons set used = greatest(0, coalesce(used,0) - 1)
        where slug = v_row.slug and upper(code) = upper(v_row.coupon);
    end if;
  else
    update orders set coupon_released = false
      where id = p_order and slug = p_slug and coalesce(coupon,'') <> '' and coupon_released = true
      returning slug, coupon into v_row;
    if found then
      update coupons set used = coalesce(used,0) + 1
        where slug = v_row.slug and upper(code) = upper(v_row.coupon);
    end if;
  end if;
  update orders set status_times = case when coalesce(status_times,'{}'::jsonb) ? v then status_times else coalesce(status_times,'{}'::jsonb) || jsonb_build_object(v, to_jsonb(now())) end, status=v, status_at=now() where id=p_order and slug=p_slug;
  return true;
end $function$;

/* After applying, these two should be true:
   select proname, pg_get_functiondef(oid) ilike '%coupon_released%' from pg_proc
     where proname='order_status';
   select count(*) from orders where coupon_released and status <> 'cancelled';  -- must be 0
*/
commit;
