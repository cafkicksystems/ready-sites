-- paid-cancel queue: the owner answers whether the customer got the money back.
--
-- Before: booking_paid_cancel_done marked a queue row handled and stored only that. The owner's
-- actual answer about the money was never recorded, so the queue could not tell "refunded" from
-- "not refunded", and the row disappeared without a trace of what was decided.
--
-- After: the answer is stored per row, three-state — null unanswered, true refunded, false
-- explicitly not refunded — with the time it was answered, and answered rows move to a handled
-- list that shows the answer. The label stays neutral everywhere: the system never says the
-- money went back on its own.

begin;

alter table bookings add column if not exists refunded boolean;
alter table rental_bookings add column if not exists refunded boolean;

drop function if exists public.booking_paid_cancel_done(text, bigint, text);

CREATE OR REPLACE FUNCTION public.booking_paid_cancel_done(p_slug text, p_id bigint, p_kind text DEFAULT 'booking'::text, p_refunded boolean DEFAULT NULL::boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  if coalesce(p_kind,'booking') = 'rental' then
    update rental_bookings set paid_cancel_done_at = now(), refunded = p_refunded,
           refunded_at = case when p_refunded is true then now() else null end
     where id = p_id and slug = p_slug and paid_cancel and paid_cancel_done_at is null;
  else
    update bookings set paid_cancel_done_at = now(), refunded = p_refunded,
           refunded_at = case when p_refunded is true then now() else null end
     where id = p_id and slug = p_slug and paid_cancel and paid_cancel_done_at is null;
  end if;
  return found;
end $function$;

CREATE OR REPLACE FUNCTION public.booking_paid_cancels_handled(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare out jsonb;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return null; end if;
  select coalesce(jsonb_agg(x.j order by x.at desc nulls last), '[]'::jsonb) into out from (
    select b.paid_cancel_done_at as at, jsonb_build_object(
      'kind','booking','id',b.id,'code',b.code,'customer',b.customer,
      'date',b.b_date,'time',b.b_time,'total',b.total,'service',b.service_name,
      'refunded',b.refunded,'done_at',b.paid_cancel_done_at) as j
      from bookings b where b.slug = p_slug and b.paid_cancel and b.paid_cancel_done_at is not null
    union all
    select r.paid_cancel_done_at as at, jsonb_build_object(
      'kind','rental','id',r.id,'code',r.code,'customer',r.customer,
      'date',r.d_from,'to',r.d_to,'time',null,'total',r.total,
      'service',coalesce((select p.name from products p where p.id = r.product_id),''),
      'refunded',r.refunded,'done_at',r.paid_cancel_done_at) as j
      from rental_bookings r where r.slug = p_slug and r.paid_cancel and r.paid_cancel_done_at is not null
  ) x;
  return out;
end $function$;

grant execute on function public.booking_paid_cancel_done(text, bigint, text, boolean) to anon, authenticated;
grant execute on function public.booking_paid_cancels_handled(text) to anon, authenticated;

commit;
