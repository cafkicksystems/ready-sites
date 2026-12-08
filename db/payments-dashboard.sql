-- Owner side of manual payments: set the instructions, then approve or reject the
-- receipt the customer uploaded. Both are owner-only (auth.uid() = shops.owner_user).
create or replace function public.shop_pay_set(p_slug text, p_methods text[], p_handle text, p_note text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare s shops%rowtype;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set pay = jsonb_build_object(
      'methods', coalesce(to_jsonb(p_methods), '[]'::jsonb),
      'handle',  coalesce(btrim(p_handle), ''),
      'note',    coalesce(btrim(p_note), '')
    ) where slug = s.slug;
  return jsonb_build_object('ok', true);
end $function$;
grant execute on function public.shop_pay_set(text,text[],text,text) to authenticated;

create or replace function public.shop_pay_queue(p_slug text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare s shops%rowtype; out jsonb;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return '[]'::jsonb; end if;
  if s.owner_user is distinct from auth.uid() then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'code',o.code,'total',o.total,'customer',o.customer,
      'created_at',o.created_at,'pay_state',o.pay_state,'pay_method',o.pay_method,
      'proof_path',o.proof_path,'has_proof',(o.proof_path <> '')) order by o.created_at desc),'[]'::jsonb)
    into out from orders o
    where o.slug = p_slug and coalesce(o.pay_method,'') <> ''
      and o.created_at > now() - interval '120 days';
  return out;
end $function$;
grant execute on function public.shop_pay_queue(text) to authenticated;
