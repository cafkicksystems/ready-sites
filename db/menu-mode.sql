rollback;
begin;

alter table public.shops add column if not exists menu_only boolean not null default false;

create or replace function public.shop_menu_set(p_slug text, p_on boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $fn$
declare s shops%rowtype;
begin
  select * into s from shops where slug = p_slug or handle = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set menu_only = coalesce(p_on,false) where slug = s.slug;
  return jsonb_build_object('ok',true,'menu_only',coalesce(p_on,false));
end $fn$;
grant execute on function public.shop_menu_set(text,boolean) to authenticated;

-- a new shop made from the cafe or bakery template opens as a menu; the owner can switch it off.
-- existing shops are untouched: the trigger only fires on insert.
create or replace function public.shop_menu_default() returns trigger language plpgsql as $t$
begin
  if coalesce(new.menu_only,false) = false and new.template in ('cafe','bakery') then new.menu_only := true; end if;
  return new;
end $t$;
drop trigger if exists shop_menu_default on public.shops;
create trigger shop_menu_default before insert on public.shops for each row execute function public.shop_menu_default();

-- expose it to the storefront the same way cod_fee was exposed
do $pub$
declare d text; n text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname='shop_public';
  if position('menu_only' in d) > 0 then raise notice 'shop_public already has menu_only';
  else
    n := regexp_replace(d, $re$'cod_fee',coalesce\(s\.cod_fee,0\)$re$, $rp$'cod_fee',coalesce(s.cod_fee,0),'menu_only',coalesce(s.menu_only,false)$rp$);
    if position('menu_only' in n) = 0 then raise exception 'shop_public patch failed'; end if;
    execute n;
  end if;
end $pub$;

select (select count(*) from public.shops) as shops,
       (select count(*) from public.shops where menu_only) as menus,
       (select count(*) from public.shops where template in ('cafe','bakery')) as cafe_bakery;

commit;
