-- ReadySites console v5 (26 Dec 2026): the payment review screen's facts, and every shop in the
-- list even when it has no owner account.
-- Additive on top of db/platform-console-v4.sql. Reversal: db/platform-console-v5-rollback.sql
begin;

/* ---------- 1. المحلات shows every shop, owner or not ---------- */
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
      where (p_include_demo or not coalesce(s.is_demo,false))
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
        'demos', (select count(*) from public.shops where coalesce(is_demo,false))),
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

/* ---------- 2. one payment request, with everything the decision needs ----------
   The review screen must be able to say, before the button: what the package costs, what the
   end date becomes, whether the reference was used before, and whether the proof is there. */
create or replace function public.console_payment(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_money boolean := public.platform_can('view_money'); p public.shop_payments; s public.shops;
        v_ends timestamptz; v_dup integer := 0; v_price numeric;
begin
  if not public.platform_can('view_shops') then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into p from public.shop_payments where id = p_id;
  if not found then return jsonb_build_object('ok',false,'error','payment'); end if;
  select * into s from public.shops where slug = p.shop_slug;
  v_price := s.sub_price;
  v_ends := greatest(coalesce(s.sub_expires_at, now()), now())
            + (greatest(1, coalesce(p.period_days, s.sub_period_days, 30)) || ' days')::interval;
  if nullif(trim(coalesce(p.payment_ref,'')),'') is not null then
    select count(*) into v_dup from public.shop_payments q
     where q.id <> p.id and trim(coalesce(q.payment_ref,'')) = trim(p.payment_ref)
       and q.state <> 'rejected';
  end if;
  return jsonb_build_object('ok', true,
    'can_review', public.platform_can('review_payments'),
    'can_money', v_money,
    'payment', jsonb_build_object('id', p.id, 'state', p.state,
      'amount', case when v_money then p.amount end,
      'approved_amount', case when v_money then p.approved_amount end,
      'period_days', p.period_days, 'ref', p.payment_ref, 'proof_path', p.proof_path,
      'created_at', p.created_at, 'payer_phone', p.payer_phone,
      'note', p.note, 'review_note', p.review_note, 'reviewed_at', p.reviewed_at,
      'reviewed_by', p.reviewed_by, 'method', p.method),
    'shop', jsonb_build_object('slug', s.slug, 'name', s.name, 'handle', s.handle,
      'owner_email', public.platform_owner_email(s.owner_user), 'phone', coalesce(nullif(s.whatsapp,''), s.phone),
      'template', s.template, 'state', public.shop_sub_state(s)->>'state',
      'reason', public.shop_sub_state(s)->>'reason',
      'expires_at', s.sub_expires_at, 'price', case when v_money then v_price end,
      'period_days', s.sub_period_days, 'required', s.sub_required,
      'orders_count', (select count(*) from public.orders o where o.slug = s.slug)),
    'facts', jsonb_build_object(
      'amount', case when v_money then p.amount end,
      'price', case when v_money then v_price end,
      'amount_matches', case when v_price is null or v_price <= 0 then null
                            when p.amount is null then false else p.amount = v_price end,
      'ref', p.payment_ref,
      'ref_used_before', v_dup,
      'has_proof', p.proof_path is not null,
      'ends_after', v_ends,
      'days', greatest(1, coalesce(p.period_days, s.sub_period_days, 30)),
      'waiting_hours', floor(extract(epoch from (now() - p.created_at))/3600)::int),
    'history', coalesce((select jsonb_agg(jsonb_build_object('at', a.at, 'by', a.by_email, 'action', a.action)
              order by a.at desc)
            from (select * from public.platform_audit where shop_slug = s.slug
                   order by at desc limit 6) a), '[]'::jsonb));
end $f$;
revoke all on function public.console_payment(bigint) from public, anon;
grant execute on function public.console_payment(bigint) to authenticated;

commit;
