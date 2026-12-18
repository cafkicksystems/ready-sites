-- Return the saved line items on successful checkout and an exact retry, including older receipts.
-- Use the stored quantities and variant prices, not the cart or the current menu.
-- Keep the receipt, order writes, request matching and grants unchanged.
begin;

CREATE OR REPLACE FUNCTION public.order_create_attempt_v2(p_seen_total numeric, p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text, p_hp text DEFAULT NULL::text, p_attempt uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hash bytea;
  v_existing public.order_attempt_receipts%rowtype;
  v_result jsonb;
  v_items jsonb;
begin
  if p_attempt is null or nullif(p_slug,'') is null then return jsonb_build_object('error','attempt_invalid'); end if;
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('error','bot'); end if;
  v_hash := sha256(convert_to(jsonb_build_array(p_customer, p_phone, p_address, p_notes,
    p_items,p_pickup,p_area,extract(epoch from p_when),p_coupon,p_pay_method,p_mode,p_table)::text,'UTF8'));
  perform pg_advisory_xact_lock(hashtextextended('order-attempt:' || p_slug || ':' || p_attempt::text, 0));
  select * into v_existing from public.order_attempt_receipts where shop_slug=p_slug and attempt=p_attempt;
  if found then
    if v_existing.request_hash <> v_hash then return jsonb_build_object('error','attempt_mismatch'); end if;
    select items into v_items from public.orders where slug=p_slug and id=v_existing.order_id;
    if not found then
      return jsonb_build_object('error','attempt_removed');
    end if;
    return v_existing.result || jsonb_build_object('items',v_items);
  end if;
  if p_seen_total is null or p_seen_total < 0 or p_seen_total::text in ('NaN','Infinity','-Infinity') then
    return jsonb_build_object('ok',false,'error','checkout_refresh');
  end if;
  v_result := public.order_create_checked_v2(p_seen_total, p_slug,p_customer,p_phone,p_address,p_notes,
    p_items,p_pickup,p_area,p_when,p_coupon,p_pay_method,p_mode,p_table,p_hp);
  if nullif(v_result->>'code','') is not null then
    insert into public.order_attempt_receipts(shop_slug,attempt,request_hash,order_id,result)
    values(p_slug,p_attempt,v_hash,(v_result->>'id')::bigint,v_result);
    select items into v_items from public.orders where slug=p_slug and id=(v_result->>'id')::bigint;
    return v_result || jsonb_build_object('items',v_items);
  end if;
  return v_result;
end $function$;

notify pgrst, 'reload schema';
commit;
