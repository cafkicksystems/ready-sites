-- Putting an existing shop on a subscription, from the console.
--
-- The first real client may be a store that is already running, not one born after today, so the
-- console needs a deliberate way to start charging a shop that exists. This is that one action:
-- we pick the shop, set the amount and the period, and confirm against the shop's name and handle.
-- It records who did it and when, in a log we can read back later.
begin;

create table if not exists public.platform_audit (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  by_email text not null default '',
  action text not null,
  shop_slug text not null default '',
  detail jsonb not null default '{}'::jsonb
);
create index if not exists platform_audit_shop_idx on public.platform_audit(shop_slug, at desc);
alter table public.platform_audit enable row level security;
revoke all on public.platform_audit from public, anon, authenticated;

create or replace function public.platform_shop_subscribe(p_slug text, p_price numeric, p_period_days int)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare s shops; v_price numeric; v_days int; v_by text;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  v_price := coalesce(p_price, 0);
  if v_price <= 0 then return jsonb_build_object('ok',false,'error','price'); end if;
  v_days := greatest(1, least(3650, coalesce(p_period_days, 30)));
  select * into s from shops where slug = p_slug for update;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  if s.retired_at is not null or s.erase_pending then return jsonb_build_object('ok',false,'error','closed'); end if;
  v_by := coalesce(auth.jwt()->>'email','');
  update shops set sub_required = true, sub_price = v_price, sub_period_days = v_days, updated_at = now()
   where slug = s.slug;
  insert into platform_audit(by_email, action, shop_slug, detail)
  values (v_by, 'subscribe', s.slug,
          jsonb_build_object('price', v_price, 'period_days', v_days, 'name', s.name, 'handle', s.handle));
  return jsonb_build_object('ok',true,'price',v_price,'period_days',v_days,
                            'live', public.shop_paid_ok(s.slug));
end $f$;
revoke all on function public.platform_shop_subscribe(text,numeric,int) from public, anon;
grant execute on function public.platform_shop_subscribe(text,numeric,int) to authenticated;

create or replace function public.platform_audit_recent(p_limit int default 200)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok', true,
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'at', a.at, 'by', a.by_email, 'action', a.action, 'shop_slug', a.shop_slug,
        'detail', a.detail) order by a.id desc)
      from (select * from platform_audit order by id desc limit greatest(1, least(1000, coalesce(p_limit,200)))) a), '[]'::jsonb));
end $f$;
revoke all on function public.platform_audit_recent(int) from public, anon;
grant execute on function public.platform_audit_recent(int) to authenticated;

commit;
