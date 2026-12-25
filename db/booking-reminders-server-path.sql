-- Booking reminders: a narrow server-only sender, per-subscription outcomes, two signals.
--
-- REVIEW ONLY. Nothing here is applied. The role and the configuration are provisioning steps
-- outside this file; this file only defines objects. No live system was contacted to write it.
--
-- WHY
-- The reminder post carried no server authentication, so it fell to the endpoint's browser
-- path, which resolves subscriptions by order code. A booking's code resolved nothing, the
-- endpoint answered "nothing to send", and the writer recorded the reminder as sent, with no
-- later transition. The signal that should have shown it counted a state this failure never
-- produced, so the dashboard read as healthy.
--
-- WHAT THIS BUILDS
--   1. booking_reminder_deliveries: one row per subscription per attempt, written pending
--      before the provider is called and settled once.
--   2. booking_reminder_claim(booking_id): validates the booking from the database, expires
--      stale pending work, refuses when the attempt is in flight, exhausted or already
--      complete, and claims the whole eligible set in one transaction. The caller names a
--      booking and nothing else.
--   3. booking_reminder_report(booking_id, attempt, results): one result per subscription,
--      checked and written atomically against the current attempt, returning an explicit
--      applied count. It may be called repeatedly for one attempt (paging); each call settles
--      rows still pending and reports how many it settled.
--   4. booking_reminder_summary(booking_id): the booking's state, derived from the durable
--      rows over the whole claimed set, using the best evidence per subscription.
--   5. booking_reminder_eligible(slug): what the scheduler would act on, in one definition, used
--      by the scheduler and by the shop's own view.
--   5b. booking_reminders_fire(): the scheduler. Enforces the approved destination, reserves
--      its slot before enqueueing, and settles from durable state rather than from a response.
--   6. booking_reminder_gap(slug) and booking_reminder_health(slug, hours): the shop line and
--      the shop's own view. There is no operator view: no operator function, route, role or
--      setting exists in this change.
--
-- POLICIES, AS GIVEN
--   Expiry:  a pending attempt with no authoritative outcome expires to unknown at the earlier
--            of the booking's start time or fifteen minutes after the reservation. Unknown,
--            never failed and never sent. Expired work does not block a new eligible attempt
--            while the booking is still due, and an expired attempt never counts as a send.
--   Retries: one initial attempt plus at most two retries per booking, each its own attempt
--            row. Retry only while the booking is still due, and only after an unknown or
--            failed outcome, including subscriptions inside a partial result. Never retry
--            unexpired pending work. Never reuse or overwrite an earlier outcome.
--   Paging:  the claimed set is fixed at claim time. Every claimed subscription is processed
--            and settled, paging until the set is exhausted even if an earlier page fails.
--            Sent only when every claimed subscription has explicit acceptance; failed only when
--            every subscription has explicit refusal; otherwise partial. Partial never finishes
--            the booking early. An empty subscription set is not sent.
--   Evidence is cumulative across attempts: a subscription accepted on attempt one is accepted on
--            attempt two, and completion is judged over the whole claimed set using the best
--            evidence for each subscription, not over the subset the latest retry touched.
--
-- STATES
--   pending  the attempt is in flight; nothing is claimed about it
--   sent     the provider acknowledged acceptance for that subscription, nothing more
--   failed   the provider refused, or an error was received
--   unknown  no answer, a lost answer, a timeout, an unreadable result, or an expired pending
--            row. No answer is never failed.
--   blocked  the destination was refused before any request was made: not https, a redirect,
--            or an address that is not public. A refusal is not a delivery failure and is never
--            counted as one.
--   Acceptance is never device delivery.
--
-- REVERSAL - this patch ships no rollback
--   There is nothing here to run, and it is not presented as runnable. Reversing this patch
--   needs an authorized exact baseline: the previous body of booking_reminders_fire, which
--   exists today with a different definition, and the ACLs that went with it. The repository
--   dumps are candidates, not a baseline, and have not been compared against an approved exact
--   state. Dropping the objects this file adds would leave the project with no scheduler at
--   all and would discard delivery history, so it is a demolition, not a reversal. Do not
--   reverse anything without that baseline.

-- 1. configuration, written by provisioning, never by this file ---------------------------
create table if not exists public.app_config(name text primary key, value text not null);
alter table public.app_config enable row level security;
revoke all on public.app_config from public, anon, authenticated;

-- 2. per-subscription outcomes ------------------------------------------------------------
create table if not exists public.booking_reminder_deliveries(
  id bigserial primary key,
  booking_id bigint not null,
  attempt int not null,
  endpoint text not null,
  /* the immutable subscription row this attempt reserved. Every later step keys on it: resolution,
     settlement and the report. The endpoint is kept for the historical rows and for reading, never
     for identity. */
  sub_id bigint,
  /* the shop the row was claimed for, persisted with the reservation. The resolver compares against
     this, not against whatever the caller says the shop is. */
  slug text,
  /* withdrawn: the subscription was reserved for this attempt and was gone, or belonged to another
     shop, by the time the claim resolved it. Its own outcome: not accepted, not a provider
     refusal, and it never lets the booking read as sent. */
  state text not null check (state in ('pending','sent','failed','unknown','blocked','disallowed','withdrawn','unverified')),
  provider_status int,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (booking_id, attempt, sub_id)
);
alter table public.booking_reminder_deliveries enable row level security;
revoke all on public.booking_reminder_deliveries from public, anon, authenticated;

-- delivery attempts are counted by booking_reminder_deliveries.attempt; the scheduler's own
-- transport posts are a different thing and get their own counter, so a lost transport answer
-- never spends a delivery attempt that policy allows
alter table public.booking_reminders add column if not exists attempts int not null default 0;
alter table public.booking_reminders add column if not exists posts int not null default 0;

-- 3. one definition of expiry, used everywhere ---------------------------------------------
--    A pending row expires at the earlier of the booking's start and fifteen minutes after the
--    row was written. Nothing else expires, and an expired row is unknown, never failed.
create or replace function public.booking_reminder_effective(
  p_state text, p_created_at timestamptz, p_start timestamptz)
returns text language sql stable as $fn$
  select case
           when p_state = 'pending'
                and now() >= least(coalesce(p_start, p_created_at + interval '15 minutes'),
                                   p_created_at + interval '15 minutes')
           then 'unknown'
           else p_state
         end
$fn$;
revoke all on function public.booking_reminder_effective(text,timestamptz,timestamptz) from public, anon, authenticated;

-- 4. the claim ------------------------------------------------------------------------------
--    Order of decisions, all inside one transaction under the booking's row lock:
--      expired pending work is settled to unknown first, so it cannot block;
--      unexpired pending work refuses as in_flight;
--      attempt 3 or more refuses as retries_exhausted;
--      a booking whose every claimed subscription is accepted refuses as sent;
--      no eligible subscriber refuses as no_subscribers;
--      otherwise a new attempt claims the whole eligible set.
create or replace function public.booking_reminder_claim(p_booking_id bigint)
returns jsonb language plpgsql security definer set search_path to 'public' as $fn$
declare
  b record;
  v_start timestamptz;
  v_latest int;
  v_attempt int;
  v_ids bigint[];
  v_eps text[];
  v_subs jsonb;
  v_sum text;
  v_withdrawn int := 0;
begin
  select bk.id, bk.slug, bk.status, bk.phone, bk.service_name, bk.b_time::time as t, bk.b_date
    into b
    from bookings bk where bk.id = p_booking_id
    for update;

  if b.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if b.status not in ('new','confirmed') then return jsonb_build_object('ok', false, 'error', 'not_open'); end if;
  if length(regexp_replace(coalesce(b.phone,''),'\D','','g')) < 8 then
    return jsonb_build_object('ok', false, 'error', 'no_phone');
  end if;
  v_start := (b.b_date + b.t) at time zone 'Africa/Cairo';
  -- one definition of due, shared with the scheduler: the booking must not have started
  if v_start < now() or v_start > now() + public.booking_reminder_due_scope() then
    return jsonb_build_object('ok', false, 'error', 'not_due');
  end if;

  -- expiry: settle what has no authoritative outcome, so it neither blocks nor counts as sent
  update booking_reminder_deliveries d
     set state = 'unknown', updated_at = now()
   where d.booking_id = p_booking_id
     and d.state = 'pending'
     and public.booking_reminder_effective(d.state, d.created_at, v_start) = 'unknown';

  select max(attempt) into v_latest from booking_reminder_deliveries where booking_id = p_booking_id;

  if exists (select 1 from booking_reminder_deliveries d
              where d.booking_id = p_booking_id and d.state = 'pending') then
    return jsonb_build_object('ok', true, 'claimed', false, 'reason', 'in_flight', 'attempt', v_latest);
  end if;

  if coalesce(v_latest, 0) >= 3 then
    return jsonb_build_object('ok', true, 'claimed', false, 'reason', 'retries_exhausted', 'attempt', v_latest,
                              'summary', public.booking_reminder_summary(p_booking_id));
  end if;

  v_sum := public.booking_reminder_summary(p_booking_id);
  if v_sum = 'sent' then
    return jsonb_build_object('ok', true, 'claimed', false, 'reason', 'sent', 'attempt', v_latest, 'summary', v_sum);
  end if;

  -- the claimed set: every eligible subscriber without cumulative acceptance and without a
  -- non-retryable destination refusal
  select array_agg(id order by id), array_agg(endpoint order by id)
    into v_ids, v_eps
    from (select p.id, p.endpoint
            from push_subs p
           where p.slug = b.slug
             and p.active is true
             and coalesce(p.fails,0) < 5
             and not exists (select 1 from booking_reminder_deliveries d
                              where d.booking_id = p_booking_id
                                and d.state in ('sent','disallowed')
                                and (d.sub_id = p.id or (d.sub_id is null and d.endpoint = p.endpoint)))) s;

  if v_ids is null or array_length(v_ids,1) = 0 then
    return jsonb_build_object('ok', true, 'claimed', false, 'reason', 'no_subscribers',
                              'attempt', v_latest, 'summary', v_sum);
  end if;

  v_attempt := coalesce(v_latest, 0) + 1;

  /* The reserved set is persisted from the arrays the selection produced, not from a second read of
     push_subs. A row erased between the selection and this insert would otherwise be counted in
     claimed_count and leave no durable row to withdraw: the count and the durable set would come
     from two different reads of a table that can change in between. */
  insert into booking_reminder_deliveries(booking_id, attempt, endpoint, sub_id, slug, state)
    select p_booking_id, v_attempt, e.ep, e.id, b.slug, 'pending'
      from unnest(v_ids, v_eps) as e(id, ep)
    on conflict (booking_id, attempt, sub_id) do nothing;

  /* The reserved set is fixed above. This is the claim-time read: the endpoints are read back with
     the shop predicate, so a subscription that has moved to another shop is not handed to this
     shop's sender. Whatever was reserved and is not resolved here is settled as `withdrawn` in the
     durable rows rather than left pending or quietly dropped: it is not accepted, it is not a
     provider refusal, and it keeps the booking from reading as sent. A move that happens after
     this statement is not detected; nothing between here and the fetch can see it. */
  /* the id goes out as a string: a JSON number is a float64 in most clients, and a bigint past 2^53
     would not survive the round trip. The identity has to be exact or it is not an identity. */
  select coalesce(jsonb_agg(jsonb_build_object('id', p.id::text, 'slug', p.slug,
                                                'endpoint', p.endpoint, 'p256dh', p.p256dh, 'auth', p.auth)
                            order by p.id), '[]'::jsonb)
    into v_subs
    from push_subs p
    where p.id = any(v_ids) and p.slug = b.slug and p.active is true;

  update booking_reminder_deliveries d
     set state = 'withdrawn', updated_at = now()
   where d.booking_id = p_booking_id
     and d.attempt = v_attempt
     and d.state = 'pending'
     and not exists (select 1 from jsonb_array_elements(v_subs) x
                      where (x->>'id')::bigint = d.sub_id);
  get diagnostics v_withdrawn = row_count;

  return jsonb_build_object(
    'ok', true,
    'claimed', true,
    'attempt', v_attempt,
    'claimed_count', array_length(v_ids,1),
    /* reserved, and not resolvable at the claim-time read: already settled as withdrawn */
    'withdrawn', v_withdrawn,
    -- the lease: the sender must not start, or continue, past this instant
    'expires_at', least(v_start, now() + interval '15 minutes'),
    'targets', v_subs,
    'payload', jsonb_build_object(
      'title', 'تذكير بموعدك',
      'body', coalesce(b.service_name,'') || ' — ' || to_char(b.t,'HH24:MI'),
      'url', '/dashboard?site=' || b.slug,
      -- one tag per booking, not per attempt: a retry after an unknown outcome replaces the
      -- earlier notification in the tray instead of stacking a second one beside it
      'tag', 'reminder-' || b.id::text
    )
  );
end $fn$;
revoke all on function public.booking_reminder_claim(bigint) from public, anon, authenticated;

-- 5. the report: atomic check and write, current attempt only, explicit applied count --------
create or replace function public.booking_reminder_report(p_booking_id bigint, p_attempt int, p_results jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $fn$
declare
  r record;
  v_state text;
  v_latest int;
  v_first timestamptz;
  v_start timestamptz;
  n int := 0;
begin
  perform 1 from bookings where id = p_booking_id for update;

  select max(attempt) into v_latest from booking_reminder_deliveries where booking_id = p_booking_id;
  if v_latest is distinct from p_attempt then
    return jsonb_build_object('ok', true, 'applied', 0, 'stale', true, 'expired', false);
  end if;

  -- expiry gates the write: a report against an expired attempt is refused, so a late answer
  -- can never settle work whose lease is gone
  select min(created_at) into v_first
    from booking_reminder_deliveries where booking_id = p_booking_id and attempt = p_attempt;
  select (b.b_date + b.b_time::time) at time zone 'Africa/Cairo' into v_start
    from bookings b where b.id = p_booking_id;
  if v_first is null or now() >= least(v_start, v_first + interval '15 minutes') then
    return jsonb_build_object('ok', true, 'applied', 0, 'stale', false, 'expired', true,
                              'summary', public.booking_reminder_summary(p_booking_id));
  end if;

  for r in select value from jsonb_array_elements(coalesce(p_results, '[]'::jsonb)) loop
    v_state := case lower(coalesce(r.value->>'result',''))
                 when 'accepted' then 'sent'
                 when 'refused'  then 'failed'
                 when 'blocked'  then 'blocked'
                 when 'disallowed' then 'disallowed'
                 when 'withdrawn' then 'withdrawn'
                 when 'unverified' then 'unverified'
                 else 'unknown' end;
    update booking_reminder_deliveries
       set state = v_state,
           provider_status = nullif(r.value->>'status','')::int,
           updated_at = now()
     where booking_id = p_booking_id
       and attempt = p_attempt
       /* by row id when the sender sends one, which is what it does now; the endpoint comparison is
          kept for a sender that predates the column and only ever matched within this attempt */
       and (sub_id = nullif(r.value->>'sub_id','')::bigint
            or (r.value->>'sub_id' is null and sub_id is null and endpoint = r.value->>'endpoint'))
       and state = 'pending';
    if found then n := n + 1; end if;
  end loop;

  return jsonb_build_object('ok', true, 'applied', n, 'stale', false, 'expired', false,
                            'summary', public.booking_reminder_summary(p_booking_id));
end $fn$;
revoke all on function public.booking_reminder_report(bigint,int,jsonb) from public, anon, authenticated;

-- 5b. expiry, applied to one attempt ---------------------------------------------------------
--     The sender calls this when its lease is gone: every subscription it never reached becomes
--     unknown in the durable rows, so nothing is left looking like it is still in flight and
--     nothing is silently dropped.
create or replace function public.booking_reminder_expire_attempt(p_booking_id bigint, p_attempt int)
returns int language plpgsql security definer set search_path to 'public' as $fn$
declare
  n int := 0;
  v_start timestamptz;
begin
  select (b.b_date + b.b_time::time) at time zone 'Africa/Cairo' into v_start
    from bookings b where b.id = p_booking_id;

  update booking_reminder_deliveries d
     set state = 'unknown', updated_at = now()
   where d.booking_id = p_booking_id
     and d.attempt = p_attempt
     and d.state = 'pending'
     and public.booking_reminder_effective(d.state, d.created_at, v_start) = 'unknown';
  get diagnostics n = row_count;
  return n;
end $fn$;
revoke all on function public.booking_reminder_expire_attempt(bigint,int) from public, anon, authenticated;

-- 6. the booking's state, from durable rows, over the whole claimed set ---------------------
--    Per subscription the best evidence wins: any acceptance anywhere beats a later refusal or an
--    unknown, so a retry that only re-attempts the failures is never read as a fresh start.
create or replace function public.booking_reminder_summary(p_booking_id bigint)
returns text language sql stable security definer set search_path to 'public' as $fn$
  with ev as (
    select d.endpoint,
           bool_or(d.state = 'sent') as accepted,
           bool_or(public.booking_reminder_effective(d.state, d.created_at, v_start.start_at) = 'pending') as waiting,
           bool_or(public.booking_reminder_effective(d.state, d.created_at, v_start.start_at) = 'failed') as refused,
           bool_or(public.booking_reminder_effective(d.state, d.created_at, v_start.start_at) = 'unknown'
                  or d.state = 'unverified') as unsure,
           bool_or(public.booking_reminder_effective(d.state, d.created_at, v_start.start_at) = 'blocked') as refused_dest,
           bool_or(d.state = 'disallowed') as not_approved,
           bool_or(d.state = 'withdrawn') as gone
      from booking_reminder_deliveries d
      cross join (
        select (b.b_date + b.b_time::time) at time zone 'Africa/Cairo' as start_at
          from bookings b where b.id = p_booking_id
      ) v_start
     where d.booking_id = p_booking_id
     group by d.endpoint
  )
  select case
           when count(*) = 0 then 'nothing_attempted'
           when bool_and(accepted) then 'sent'
           when bool_and(gone) then 'withdrawn'
           when bool_or(waiting) then 'pending'
           when bool_and(not accepted and refused and not waiting and not unsure and not refused_dest and not not_approved) then 'failed'
           when bool_and(not accepted and unsure and not waiting and not refused and not refused_dest and not not_approved) then 'unknown'
           when bool_and(not accepted and refused_dest and not waiting and not refused and not unsure and not not_approved) then 'blocked'
           when bool_and(not accepted and not_approved and not waiting and not refused and not unsure and not refused_dest) then 'disallowed'
           else 'partial'
         end
    from ev
$fn$;
revoke all on function public.booking_reminder_summary(bigint) from public, anon, authenticated;

-- 6b. one due scope, in one place -------------------------------------------------------------
--     Everything that speaks of a booking being due reads this: the claim, the scheduler, the
--     shop's line and both views. It used to be three literals and one of them said thirty
--     minutes, which let a view call a shop healthy over a booking the sender had not reached.
create or replace function public.booking_reminder_due_scope()
returns interval language sql immutable as $fn$
  select interval '60 minutes'
$fn$;
revoke all on function public.booking_reminder_due_scope() from public, anon, authenticated;

-- 6c. what the scheduler will act on, in one place ---------------------------------------------
--     The same predicates the scheduler posts on: inside the due horizon, open, a phone it can
--     reach, retries left, nothing in flight, not already sent, the shop has a live subscription,
--     and no transport slot already spent. The scheduler iterates this; the owner's view counts
--     this. One definition, so the banner cannot report a population the sender does not serve.
create or replace function public.booking_reminder_eligible(p_slug text default null)
returns table(id bigint, slug text, code text, due_at timestamptz)
language sql stable security definer set search_path to 'public' as $fn$
  select b.id, b.slug, b.code, (b.b_date + b.b_time::time) at time zone 'Africa/Cairo' as due_at
    from bookings b
   where (p_slug is null or b.slug = p_slug)
     and b.status in ('new','confirmed')
     and b.phone is not null
     and length(regexp_replace(coalesce(b.phone,''),'\D','','g')) >= 8
     and ((b.b_date + b.b_time::time) at time zone 'Africa/Cairo')
         between now() and now() + public.booking_reminder_due_scope()
     and coalesce((select max(d.attempt) from booking_reminder_deliveries d where d.booking_id = b.id), 0) < 3
     and not exists (
       select 1 from booking_reminder_deliveries d
        where d.booking_id = b.id
          and public.booking_reminder_effective(
                d.state, d.created_at, ((b.b_date + b.b_time::time) at time zone 'Africa/Cairo')) = 'pending')
     and public.booking_reminder_summary(b.id) <> 'sent'
     -- the reservation's own gates: the slot only takes a booking whose transport budget is not
     -- spent and whose stored result is one the conflict update allows
     and coalesce((select x.posts from booking_reminders x where x.booking_id = b.id), 0) < 5
     and coalesce((select x.result from booking_reminders x where x.booking_id = b.id), '')
         in ('', 'unknown', 'failed', 'partial', 'pending', 'nothing_attempted')
     and not exists (select 1 from booking_reminders x
                      where x.booking_id = b.id and (x.sent_at is not null or x.result like 'posted:%'))
     -- and at least one subscription the claim would actually take: below the failure threshold and
     -- not already accepted or refused for this booking
     and exists (
       select 1 from push_subs p
        where p.slug = b.slug
          and p.active is true
          and coalesce(p.fails,0) < 5
          and not exists (select 1 from booking_reminder_deliveries d
                           where d.booking_id = b.id
                             and d.state in ('sent','disallowed')
                             and (d.sub_id = p.id or (d.sub_id is null and d.endpoint = p.endpoint))))
$fn$;
revoke all on function public.booking_reminder_eligible(text) from public, anon, authenticated;

-- 7. the scheduler --------------------------------------------------------------------------
--    Three things in order: the destination is enforced against the approved literal, the slot
--    is reserved durably before anything is enqueued, and the booking's result is derived from
--    the durable rows rather than from what a response said.
create or replace function public.booking_reminders_fire()
returns int language plpgsql security definer set search_path to 'public' as $fn$
declare
  r record;
  n int := 0;
  v_key text;
  v_endpoint text;
  v_due timestamptz;
  v_req bigint;
  v_row bigint;
  v_status int;
  v_sum text;
begin
  select value into v_key from app_secrets where name = 'reminder_key';
  select value into v_endpoint from app_config where name = 'reminder_endpoint';

  -- fail closed on the approved destination and on the key; nothing posted, nothing written
  if coalesce(v_endpoint,'') <> 'https://readysites-eg.pages.dev/api/reminder' then return 0; end if;
  if coalesce(v_key,'') = '' then return 0; end if;

  -- settle what an earlier run posted
  for r in
    select id, booking_id, result, posts, created_at from booking_reminders
    where result like 'posted:%' and sent_at is null
  loop
    v_status := null;
    select status_code into v_status from net._http_response where id = substr(r.result, 8)::bigint;

    if v_status is null and r.posts < 5 and r.created_at > now() - interval '1 hour' then
      -- no answer yet: free the slot for another transport post. The counter is spent by the
      -- reservation that makes the post, not here, so one lost answer costs one post.
      update booking_reminders set result = null
       where id = r.id and result = r.result;
      continue;
    end if;

    -- an answer came, or none ever will: the durable rows decide, not the response
    v_sum := public.booking_reminder_summary(r.booking_id);
    -- nothing_attempted means the post never reached a claim: that is not a delivery attempt
    -- and it must leave the slot free, or one early transport failure ends the booking forever
    update booking_reminders
       set result = case when v_sum = 'nothing_attempted' then null else v_sum end,
           sent_at = case when v_sum = 'sent' then now() else null end
     where id = r.id and result = r.result;
  end loop;

  -- post what is due, reserving the slot before enqueueing
  for r in select e.id, e.slug, e.code, e.due_at from public.booking_reminder_eligible(null) e
  loop
    v_due := r.due_at;
    v_row := null;

    insert into booking_reminders(booking_id, slug, code, due_at, result, attempts, posts)
      values (r.id, r.slug, r.code, v_due, 'reserved', 0, 1)
      on conflict (booking_id) do update
        set result = 'reserved', posts = booking_reminders.posts + 1
        where booking_reminders.sent_at is null
          and booking_reminders.posts < 5
          and (booking_reminders.result is null
               or booking_reminders.result in ('unknown','failed','partial','pending','nothing_attempted'))
      returning id into v_row;

    if v_row is null then continue; end if;

    begin
      v_req := net.http_post(
        url := v_endpoint,
        body := jsonb_build_object('kind', 'booking_reminder', 'id', r.id),
        headers := jsonb_build_object('Content-Type','application/json', 'X-Reminder-Key', v_key),
        timeout_milliseconds := 5000);
      update booking_reminders set result = 'posted:' || v_req
       where id = v_row and result = 'reserved';
    exception when others then
      -- the post never left: release the slot so a later run can try again
      update booking_reminders set result = null where id = v_row and result = 'reserved';
    end;

    n := n + 1;
  end loop;

  return n;
end $fn$;
revoke all on function public.booking_reminders_fire() from authenticated, anon;

-- 8. the shop's line: how many due bookings are not confirmed -------------------------------
create or replace function public.booking_reminder_gap(p_slug text)
returns integer language sql security definer set search_path to 'public' as $fn$
  select count(*)::int
  from bookings b
  where b.slug = p_slug
    and exists (select 1 from shops s where s.slug = b.slug and s.owner_user = auth.uid())
    and b.status in ('new','confirmed')
    and length(regexp_replace(coalesce(b.phone,''),'\D','','g')) >= 8
    and ((b.b_date + b.b_time::time) at time zone 'Africa/Cairo') between now() and now() + public.booking_reminder_due_scope()
    and public.booking_reminder_summary(b.id) <> 'sent'
$fn$;
revoke all on function public.booking_reminder_gap(text) from public, anon;
grant execute on function public.booking_reminder_gap(text) to authenticated;

-- 9. the shop's own view: the eligible set, and the attempts that were made ------------------
--     Two populations, deliberately: `due` is what the scheduler would act on right now, counted
--     through booking_reminder_eligible, so it cannot report a booking the sender will never
--     serve; the attempt counts are what was tried over the last p_hours, which is history and a
--     different axis. The per-booking rows sum to `due`; the attempt rows do not.
create or replace function public.booking_reminder_health(p_slug text, p_hours int default 24)
returns jsonb language plpgsql security definer set search_path to 'public' as $fn$
declare v_out jsonb;
begin
  if auth.uid() is null or not exists (select 1 from shops s where s.slug = p_slug and s.owner_user = auth.uid()) then
    return null;
  end if;

  with el as (
    select e.id from public.booking_reminder_eligible(p_slug) e
  ), hist as (
    select b.id
      from bookings b
     where b.slug = p_slug and b.status in ('new','confirmed')
       and ((b.b_date + b.b_time::time) at time zone 'Africa/Cairo')
           between now() - make_interval(hours => greatest(p_hours,1))
               and now() + public.booking_reminder_due_scope()
  ), rec as (
    select public.booking_reminder_effective(d.state, d.created_at,
             (b.b_date + b.b_time::time) at time zone 'Africa/Cairo') as st,
           d.state as raw
      from booking_reminder_deliveries d
      join bookings b on b.id = d.booking_id
     where d.booking_id in (select id from hist)
  ), bk as (
    select public.booking_reminder_summary(id) as s from el
  )
  select jsonb_build_object(
           'window_hours', greatest(p_hours,1),
           'due_scope_minutes', (extract(epoch from public.booking_reminder_due_scope())/60)::int,
           'due', (select count(*) from el),
           'pending', (select count(*) from rec where st = 'pending'),
           'sent',    (select count(*) from rec where st = 'sent'),
           'failed',  (select count(*) from rec where st = 'failed'),
           'unknown', (select count(*) from rec where st = 'unknown'),
           'blocked', (select count(*) from rec where st = 'blocked'),
           'disallowed', (select count(*) from rec where st = 'disallowed'),
           'withdrawn',  (select count(*) from rec where raw = 'withdrawn'),
           'bookings_sent',    (select count(*) from bk where s = 'sent'),
           'bookings_partial', (select count(*) from bk where s = 'partial'),
           'bookings_pending', (select count(*) from bk where s = 'pending'),
           'bookings_unknown', (select count(*) from bk where s = 'unknown'),
           'bookings_failed',  (select count(*) from bk where s = 'failed'),
           'bookings_blocked', (select count(*) from bk where s = 'blocked'),
           'bookings_disallowed', (select count(*) from bk where s = 'disallowed'),
           'bookings_withdrawn',  (select count(*) from bk where s = 'withdrawn'),
           'bookings_nothing_attempted', (select count(*) from bk where s = 'nothing_attempted'))
    into v_out;

  v_out := v_out || jsonb_build_object('state',
    case
      when (v_out->>'due')::int = 0 then 'nothing_due'
      when (v_out->>'bookings_pending')::int > 0 then 'pending'
      when (v_out->>'bookings_unknown')::int > 0 then 'unknown'
      when (v_out->>'bookings_partial')::int > 0 then 'partial'
      when (v_out->>'bookings_withdrawn')::int > 0 then 'withdrawn'
      when (v_out->>'bookings_blocked')::int > 0 then 'blocked'
      when (v_out->>'bookings_disallowed')::int > 0 then 'disallowed'
      when (v_out->>'bookings_failed')::int > 0 then 'failed'
      when (v_out->>'bookings_nothing_attempted')::int = (v_out->>'due')::int then 'nothing_attempted'
      /* no 'confirmed' branch: the eligible set excludes anything already accepted, so a shop with
         nothing outstanding has due = 0 and reads nothing_due. A state that cannot occur is not
         written down as if it could. */
      else 'incomplete'
    end);
  return v_out;
end $fn$;
revoke all on function public.booking_reminder_health(text,int) from public, anon;
grant execute on function public.booking_reminder_health(text,int) to authenticated;
