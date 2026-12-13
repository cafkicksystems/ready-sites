-- One receipt per checkout attempt. The existing checked order path still decides whether to write.
create table if not exists public.order_attempt_receipts (
  shop_slug text not null references public.shops(slug) on delete cascade,
  attempt uuid not null,
  request_hash bytea not null,
  order_id bigint not null,
  result jsonb not null,
  primary key (shop_slug, attempt)
);
alter table public.order_attempt_receipts enable row level security;
revoke all on public.order_attempt_receipts from public, anon, authenticated;

create or replace function public.order_create_attempt(
  p_slug text, p_customer text, p_phone text, p_address text, p_notes text,
  p_items jsonb, p_pickup boolean default false, p_area text default null,
  p_when timestamptz default null, p_coupon text default null,
  p_pay_method text default 'cash', p_mode text default null, p_table text default null,
  p_hp text default null, p_attempt uuid default null
) returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare
  v_hash bytea;
  v_existing public.order_attempt_receipts%rowtype;
  v_result jsonb;
begin
  if p_attempt is null or nullif(p_slug,'') is null then return jsonb_build_object('error','attempt_invalid'); end if;
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('error','bot'); end if;
  v_hash := sha256(convert_to(jsonb_build_array(p_customer, p_phone, p_address, p_notes,
    p_items,p_pickup,p_area,extract(epoch from p_when),p_coupon,p_pay_method,p_mode,p_table)::text,'UTF8'));
  perform pg_advisory_xact_lock(hashtextextended('order-attempt:' || p_slug || ':' || p_attempt::text, 0));
  select * into v_existing from public.order_attempt_receipts where shop_slug=p_slug and attempt=p_attempt;
  if found then
    if v_existing.request_hash <> v_hash then return jsonb_build_object('error','attempt_mismatch'); end if;
    if not exists(select from public.orders where slug=p_slug and id=v_existing.order_id) then
      return jsonb_build_object('error','attempt_removed');
    end if;
    return v_existing.result;
  end if;
  v_result := public.order_create_checked(p_slug,p_customer,p_phone,p_address,p_notes,
    p_items,p_pickup,p_area,p_when,p_coupon,p_pay_method,p_mode,p_table,p_hp);
  if nullif(v_result->>'code','') is not null then
    insert into public.order_attempt_receipts(shop_slug,attempt,request_hash,order_id,result)
    values(p_slug,p_attempt,v_hash,(v_result->>'id')::bigint,v_result);
  end if;
  return v_result;
end $f$;
revoke all on function public.order_create_attempt(text,text,text,text,text,jsonb,boolean,text,timestamptz,text,text,text,text,text,uuid) from public;
grant execute on function public.order_create_attempt(text,text,text,text,text,jsonb,boolean,text,timestamptz,text,text,text,text,text,uuid) to anon, authenticated;
