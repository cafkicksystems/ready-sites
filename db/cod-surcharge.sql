rollback;
begin;

alter table public.shops  add column if not exists cod_fee numeric not null default 0;
alter table public.orders add column if not exists cod_fee numeric not null default 0;

create or replace function public.shop_cod_set(p_slug text, p_fee numeric)
returns jsonb language plpgsql security definer set search_path to 'public' as $fn$
declare s shops%rowtype; v numeric;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  v := least(greatest(coalesce(p_fee,0),0),1000000);
  update shops set cod_fee = v where slug = s.slug;
  return jsonb_build_object('ok',true,'cod_fee',v);
end $fn$;
grant execute on function public.shop_cod_set(text,numeric) to authenticated;

do $pub$
declare d text; n text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname='shop_public';
  if position('cod_fee' in d) > 0 then raise notice 'shop_public already has cod_fee';
  else
    n := regexp_replace(d, $re$'free_ship_over',coalesce\(s\.free_ship_over,0\)$re$, $rp$'free_ship_over',coalesce(s.free_ship_over,0),'cod_fee',coalesce(s.cod_fee,0)$rp$);
    if position('cod_fee' in n) = 0 then raise exception 'shop_public patch failed'; end if;
    execute n;
  end if;
end $pub$;

do $mig$
declare d text; n text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname='order_create'
     and pg_get_function_identity_arguments(p.oid) like '%p_coupon%';
  if d is null then raise exception 'order_create not found'; end if;
  if position('p_pay_method' in d) > 0 then raise notice 'order_create already patched'; return; end if;

  n := d;
  n := regexp_replace(n, $re$\)(\s*)RETURNS jsonb$re$, $rp$, p_pay_method text DEFAULT 'cash'::text)\1RETURNS jsonb$rp$);
  n := regexp_replace(n, $re$v_coupon\s+text\s*:=\s*'';$re$, $rp$v_coupon text := ''; v_cod numeric := 0;$rp$);
  n := regexp_replace(n, $re$v_total\s*:=\s*greatest\(0,\s*v_sub\s*-\s*v_disc\)\s*\+\s*v_fee;$re$,
        $rp$if not coalesce(p_pickup,false) and lower(coalesce(p_pay_method,'cash')) = 'cod' and coalesce(s.cod_fee,0) > 0 then v_cod := coalesce(s.cod_fee,0); end if; v_total := greatest(0, v_sub - v_disc) + v_fee + v_cod;$rp$);
  n := regexp_replace(n, $re$insert into orders\(slug, code, customer, phone, address, notes, items, total, fee, area, when_at, when_text, discount, coupon\)$re$,
        $rp$insert into orders(slug, code, customer, phone, address, notes, items, total, fee, area, when_at, when_text, discount, coupon, cod_fee)$rp$);
  n := regexp_replace(n, $re$v_disc, v_coupon\)(\s*)returning id into v_id$re$, $rp$v_disc, v_coupon, v_cod)\1returning id into v_id$rp$);
  n := regexp_replace(n, $re$'coupon', v_coupon\)$re$, $rp$'coupon', v_coupon, 'cod_fee', v_cod)$rp$);

  if position('p_pay_method text DEFAULT' in n) = 0 then raise exception 'signature patch failed'; end if;
  if position('v_cod numeric := 0' in n) = 0 then raise exception 'declare patch failed'; end if;
  if position('+ v_fee + v_cod' in n) = 0 then raise exception 'total patch failed'; end if;
  if position('discount, coupon, cod_fee' in n) = 0 then raise exception 'insert patch failed'; end if;
  if position('''cod_fee'', v_cod' in n) = 0 then raise exception 'return patch failed'; end if;

  execute n;
  drop function public.order_create(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text);
  grant execute on function public.order_create(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text) to anon, authenticated;
end $mig$;

commit;
