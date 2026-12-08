-- order_track carries the payment state and the shop's payment instructions, so the
-- tracking page can show "بانتظار تأكيد الدفع" and where to send the money.
create or replace function public.order_track(p_code text, p_phone text) returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare o orders%rowtype; s shops%rowtype; v_phone text;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  select * into o from orders where upper(code) = upper(trim(p_code)) and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4) order by created_at desc limit 1;
  if o.id is null then return null; end if;
  select * into s from shops where slug = o.slug;
  return jsonb_build_object('code',o.code,'status',o.status,'status_at',o.status_at,'created_at',o.created_at,
    'total',o.total,'items',o.items,'address',o.address,'fee',o.fee,'area',o.area,'when_text',o.when_text,
    'pay_state',o.pay_state,'pay_method',o.pay_method,'has_proof',(o.proof_path <> ''),
    'shop',jsonb_build_object('name',s.name,'slug',s.slug,'phone',s.phone,'whatsapp',s.whatsapp,'currency',s.currency,'handle',s.handle));
end $function$;

-- the checkout needs the payment instructions before an order exists
create or replace function public.shop_pay(p_slug text) returns jsonb language sql stable security definer set search_path to 'public' as $function$
  select jsonb_build_object(
    'methods', coalesce(s.pay->'methods','[]'::jsonb),
    'handle', coalesce(s.pay->>'handle',''),
    'note', coalesce(s.pay->>'note','')
  )
  from shops s where s.slug = p_slug;
$function$;
