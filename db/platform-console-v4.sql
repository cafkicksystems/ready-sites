-- ReadySites console v4 (26 Dec 2026): the work queue, the shops list the brief draws,
-- and the shop page's own audit trail.
-- Additive on top of db/platform-console-v3.sql. Reversal: db/platform-console-v4-rollback.sql
begin;

/* ---------- 1. follow-up notes: the memory a shop row did not have ---------- */
create table if not exists public.platform_followups (
  id bigserial primary key,
  shop_slug text not null,
  channel text not null default 'whatsapp',
  note text not null default '',
  next_step text not null default '',
  next_at date,
  by_email text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists platform_followups_shop on public.platform_followups (shop_slug, created_at desc);
alter table public.platform_followups enable row level security;
revoke all on public.platform_followups from public, anon, authenticated;

/* الصلاحية: اللي بيقدر يوقف/يمدد هو اللي بيتابع. */
create or replace function public.console_followup_save(p_slug text, p jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if not (public.platform_can('stop_shops') or public.platform_can('edit_plan')) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  if not exists (select 1 from public.shops where slug = p_slug) then
    return jsonb_build_object('ok',false,'error','shop');
  end if;
  if coalesce(trim(p->>'note'),'') = '' and coalesce(trim(p->>'next_step'),'') = '' then
    return jsonb_build_object('ok',false,'error','empty');
  end if;
  insert into public.platform_followups(shop_slug, channel, note, next_step, next_at, by_email)
  values (p_slug,
    case when coalesce(p->>'channel','') in ('whatsapp','call','sms','email','visit') then p->>'channel' else 'whatsapp' end,
    left(coalesce(p->>'note',''),500), left(coalesce(p->>'next_step',''),200),
    nullif(coalesce(p->>'next_at',''),'')::date,
    lower(coalesce(auth.jwt()->>'email','')));
  perform public.platform_audit_log('followup', p_slug, jsonb_build_object('note', left(coalesce(p->>'note',''),120)));
  return jsonb_build_object('ok', true);
end $f$;
revoke all on function public.console_followup_save(text, jsonb) from public, anon;
grant execute on function public.console_followup_save(text, jsonb) to authenticated;

/* ---------- 2. one state word per subscription, and the date that caused it ----------
   شغال · قرب يخلص · واقف · مقفول — the brief's four words, computed in one place so the
   list, the queue and the shop page can never disagree. */
create or replace function public.shop_sub_state(s public.shops)
returns jsonb language sql stable as $f$
  select case
    when s.retired_at is not null then
      jsonb_build_object('state','closed','since', s.retired_at, 'reason','اتقفل')
    when s.sub_suspended_at is not null then
      jsonb_build_object('state','paused','since', s.sub_suspended_at, 'reason', coalesce(nullif(s.sub_suspended_note,''),'موقوف'))
    when s.sub_expires_at is not null and s.sub_expires_at <= now() then
      jsonb_build_object('state','down','since', s.sub_expires_at, 'reason','الاشتراك خلص')
    when s.sub_expires_at is null then
      jsonb_build_object('state','idle','since', null, 'reason','من غير اشتراك')
    when s.sub_expires_at <= now() + interval '7 days' then
      jsonb_build_object('state','soon','since', s.sub_expires_at, 'reason','قرب يخلص')
    else
      jsonb_build_object('state','live','since', s.sub_started_at, 'reason','شغال')
  end
$f$;

/* ---------- 3. النهارده: three lanes, each with the one action it allows ---------- */
create or replace function public.console_today()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_money boolean := public.platform_can('view_money');
begin
  if not public.platform_can('view_shops') then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok', true,
    'can_money', v_money,
    'can_review', public.platform_can('review_payments'),
    'can_stop', public.platform_can('stop_shops'),
    'can_plan', public.platform_can('edit_plan'),
    'at', now(),
    'strip', jsonb_build_object(
      'collected', case when v_money then coalesce((select sum(coalesce(p.approved_amount,p.amount))
          from public.shop_payments p where p.state='approved'
           and coalesce(p.reviewed_at,p.created_at) >= date_trunc('month', now())),0) end,
      'waiting', (select count(*) from public.shop_payments where state='pending'),
      'down', (select count(*) from public.shops s where s.retired_at is null
                 and (s.sub_suspended_at is not null or (s.sub_expires_at is not null and s.sub_expires_at <= now())))),
    /* lane 1 — money arrived and someone must decide */
    'payments', coalesce((select jsonb_agg(x order by x->>'created_at') from (
        select jsonb_build_object('id', p.id, 'shop', s.name, 'slug', p.shop_slug, 'handle', s.handle,
          'owner_email', public.platform_owner_email(s.owner_user), 'phone', coalesce(nullif(s.whatsapp,''), s.phone),
          'amount', case when v_money then coalesce(p.amount,0) end,
          'period_days', p.period_days, 'ref', p.payment_ref, 'has_proof', p.proof_path is not null,
          'created_at', p.created_at,
          'ends_after', case when p.period_days is not null
            then greatest(coalesce(s.sub_expires_at, now()), now()) + (p.period_days || ' days')::interval end,
          'waiting_days', floor(extract(epoch from (now() - p.created_at))/86400)::int) as x
        from public.shop_payments p join public.shops s on s.slug = p.shop_slug
        where p.state='pending' order by p.created_at limit 40) t), '[]'::jsonb),
    /* lane 2 — a date is coming */
    'expiring', coalesce((select jsonb_agg(x order by x->>'expires_at') from (
        select jsonb_build_object('slug', s.slug, 'shop', s.name, 'handle', s.handle,
          'owner_email', public.platform_owner_email(s.owner_user), 'phone', coalesce(nullif(s.whatsapp,''), s.phone),
          'expires_at', s.sub_expires_at,
          'days_left', ceil(extract(epoch from (s.sub_expires_at - now()))/86400)::int,
          'price', case when v_money then s.sub_price end, 'period_days', s.sub_period_days,
          'last_followup', (select max(f.created_at) from public.platform_followups f where f.shop_slug = s.slug)) as x
        from public.shops s
        where s.retired_at is null and s.sub_suspended_at is null
          and s.sub_expires_at is not null and s.sub_expires_at > now()
          and s.sub_expires_at <= now() + interval '7 days'
        order by s.sub_expires_at limit 40) t), '[]'::jsonb),
    /* lane 3 — a site is down */
    'down', coalesce((select jsonb_agg(x order by x->>'since') from (
        select jsonb_build_object('slug', s.slug, 'shop', s.name, 'handle', s.handle,
          'owner_email', public.platform_owner_email(s.owner_user), 'phone', coalesce(nullif(s.whatsapp,''), s.phone),
          'since', (public.shop_sub_state(s)->>'since'),
          'reason', public.shop_sub_state(s)->>'reason',
          'kind', public.shop_sub_state(s)->>'state',
          'days', floor(extract(epoch from (now() - coalesce((public.shop_sub_state(s)->>'since')::timestamptz, now())))/86400)::int,
          'price', case when v_money then s.sub_price end) as x
        from public.shops s
        where s.retired_at is null
          and (s.sub_suspended_at is not null or (s.sub_expires_at is not null and s.sub_expires_at <= now()))
        order by coalesce(s.sub_suspended_at, s.sub_expires_at) limit 40) t), '[]'::jsonb));
end $f$;
revoke all on function public.console_today() from public, anon;
grant execute on function public.console_today() to authenticated;

/* ---------- 4. المحلات: chips with counts, nearest end date first, paged, demos out ---------- */
create or replace function public.console_shops_page(p_query text default '', p_filter text default 'all',
                                                     p_include_demo boolean default false,
                                                     p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare q text; v_money boolean := public.platform_can('view_money');
        v_lim int := greatest(1, least(200, coalesce(p_limit,50)));
        v_off int := greatest(0, coalesce(p_offset,0));
        v_f text := coalesce(nullif(trim(p_filter),''),'all');
begin
  if not public.platform_can('view_shops') then return jsonb_build_object('ok',false,'error','auth'); end if;
  q := '%' || lower(coalesce(trim(p_query),'')) || '%';
  return (
    with base as (
      select s.*, public.shop_sub_state(s) as st,
             public.platform_owner_email(s.owner_user) as owner_email,
             (select count(*) from public.orders o where o.slug = s.slug) as orders_count
      from public.shops s
      where s.owner_user is not null
        and (p_include_demo or not coalesce(s.is_demo,false))
    ), searched as (
      select * from base
      where q = '%%' or lower(coalesce(name,'')) like q or lower(coalesce(handle,'')) like q
            or lower(coalesce(owner_email,'')) like q or coalesce(phone,'') like q
            or lower(coalesce(address,'')) like q
    ), counted as (
      select *,
        case when retired_at is not null then 'closed'
             when st->>'state' in ('paused','down') then 'down'
             when st->>'state' = 'soon' then 'soon'
             when st->>'state' = 'idle' then 'idle'
             else 'live' end as bucket
      from searched
    ), filtered as (
      select * from counted where v_f = 'all' or bucket = v_f
    )
    select jsonb_build_object(
      'ok', true, 'can_money', v_money, 'can_create', public.platform_can('create_shops'),
      'can_edit', public.platform_can('edit_shops'), 'can_close', public.platform_can('close_shops'),
      'filter', v_f, 'include_demo', p_include_demo,
      'total', (select count(*) from filtered),
      'all_total', (select count(*) from counted),
      'counts', jsonb_build_object(
        'all', (select count(*) from counted),
        'live', (select count(*) from counted where bucket='live'),
        'soon', (select count(*) from counted where bucket='soon'),
        'down', (select count(*) from counted where bucket='down'),
        'closed', (select count(*) from counted where bucket='closed'),
        'idle', (select count(*) from counted where bucket='idle'),
        'demos', (select count(*) from public.shops where coalesce(is_demo,false) and owner_user is not null)),
      'rows', coalesce((select jsonb_agg(x order by ord) from (
        select jsonb_build_object(
          'slug', f.slug, 'name', f.name, 'handle', f.handle, 'phone', f.phone,
          'owner_email', f.owner_email, 'state', f.st->>'state', 'reason', f.st->>'reason',
          'expires_at', f.sub_expires_at, 'started_at', f.sub_started_at,
          'days_left', case when f.sub_expires_at is not null then ceil(extract(epoch from (f.sub_expires_at - now()))/86400)::int end,
          'price', case when v_money then f.sub_price end, 'period_days', f.sub_period_days,
          'demo', coalesce(f.is_demo,false), 'orders_count', f.orders_count,
          'pending', (select count(*) from public.shop_payments p where p.shop_slug = f.slug and p.state='pending')
        ) as x,
        row_number() over (order by
          case when f.retired_at is not null then 2 else 1 end,
          f.sub_expires_at nulls last, f.created_at) as ord
        from filtered f
        order by
          case when f.retired_at is not null then 2 else 1 end,
          f.sub_expires_at nulls last, f.created_at
        limit v_lim offset v_off) t), '[]'::jsonb)
    ));
end $f$;
revoke all on function public.console_shops_page(text, text, boolean, integer, integer) from public, anon;
grant execute on function public.console_shops_page(text, text, boolean, integer, integer) to authenticated;

/* ---------- 5. the shop page carries its own history and follow-up ---------- */
create or replace function public.console_shop_audit(p_slug text, p_limit integer default 40)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
begin
  if not (public.platform_can('view_shops')) then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok', true, 'rows', coalesce((
    select jsonb_agg(jsonb_build_object('at', a.at, 'by', a.by_email, 'name', a.display_name,
             'action', a.action, 'detail', a.detail) order by a.at desc)
    from (select * from public.platform_audit where shop_slug = p_slug
           order by at desc limit greatest(1, least(200, coalesce(p_limit,40)))) a), '[]'::jsonb));
end $f$;
revoke all on function public.console_shop_audit(text, integer) from public, anon;
grant execute on function public.console_shop_audit(text, integer) to authenticated;

create or replace function public.console_followups(p_slug text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
begin
  if not public.platform_can('view_shops') then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok', true,
    'can_add', (public.platform_can('stop_shops') or public.platform_can('edit_plan')),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'at', f.created_at, 'by', f.by_email,
              'channel', f.channel, 'note', f.note, 'next_step', f.next_step, 'next_at', f.next_at)
              order by f.created_at desc)
            from (select * from public.platform_followups where shop_slug = p_slug
                   order by created_at desc limit 30) f), '[]'::jsonb));
end $f$;
revoke all on function public.console_followups(text) from public, anon;
grant execute on function public.console_followups(text) to authenticated;

commit;
