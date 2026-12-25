-- Booking reminders: the owner gets a push an hour before an appointment.
--
-- Applied to the live project (qsowtwpnpgbvfhdpeeox) on 2026-12-11, before this
-- file existed. It is recorded here so the state is reproducible.
--
-- 2026-12-25: PROPOSED ALIGNMENT. NOT APPLIED. The destination below named a preview
-- deployment. The production host readysites-eg.pages.dev was confirmed live on the reviewer's
-- side and has not been verified by us. This changes the committed text only and no deployed
-- function. Reverting it reverts that text and nothing else.
--
-- All of it is additive: one new table, two new functions, two extensions
-- (pg_net, pg_cron) and one cron job. Nothing is dropped and no existing row is
-- touched. Rollback is at the bottom.
--
-- The timezone line matters: b_date + b_time::time is a naive timestamp, so it
-- has to be pinned to Africa/Cairo before it can be compared with now().
-- Without it the window never matches and the job silently sends nothing.

create extension if not exists pg_net;
create extension if not exists pg_cron;

create table if not exists public.booking_reminders(
  id bigserial primary key,
  booking_id bigint not null unique,
  slug text not null,
  code text,
  due_at timestamptz not null,
  sent_at timestamptz,
  result text,
  created_at timestamptz not null default now()
);

create or replace function public.push_ready(p_slug text)
returns boolean language sql security definer set search_path to 'public' as $fn$
  select exists(select 1 from push_subs s where s.slug = p_slug and coalesce(s.fails,0) < 5)
$fn$;

create or replace function public.booking_reminders_fire()
returns int language plpgsql security definer set search_path to 'public' as $fn$
declare r record; n int := 0;
begin
  for r in
    select b.id, b.slug, b.code, b.phone, b.service_name, b.b_date, b.b_time
    from bookings b
    where b.status in ('new','confirmed')
      and b.phone is not null and length(regexp_replace(b.phone,'\D','','g')) >= 8
      and (b.b_date + b.b_time::time) between now() and now() + interval '60 minutes'
      and not exists (select 1 from booking_reminders x where x.booking_id = b.id and x.sent_at is not null)
      and not exists (select 1 from booking_reminders x where x.booking_id = b.id and x.result = 'no_subs')
  loop
    if public.push_ready(r.slug) then
      perform net.http_post(
        url := 'https://readysites-eg.pages.dev/api/push-notify',
        body := jsonb_build_object('code', r.code, 'phone', r.phone, 'slug', r.slug,
                 'title', 'تذكير بموعدك', 'text', coalesce(r.service_name,'') || ' — ' || to_char(r.b_time::time,'HH24:MI')),
        headers := '{"Content-Type":"application/json"}'::jsonb
      );
      insert into booking_reminders(booking_id, slug, code, due_at, sent_at, result)
        values (r.id, r.slug, r.code, (r.b_date + r.b_time::time), now(), 'queued')
        on conflict (booking_id) do update set sent_at = now(), result = 'queued';
      n := n + 1;
    else
      insert into booking_reminders(booking_id, slug, code, due_at, result)
        values (r.id, r.slug, r.code, (r.b_date + r.b_time::time), 'no_subs')
        on conflict (booking_id) do update set result = 'no_subs' where booking_reminders.sent_at is null;
    end if;
  end loop;
  return n;
end $fn$;

grant execute on function public.push_ready(text) to authenticated, anon;
revoke all on function public.booking_reminders_fire() from authenticated, anon;

-- ----

create or replace function public.booking_reminders_fire()
returns int language plpgsql security definer set search_path to 'public' as $fn$
declare r record; n int := 0;
begin
  for r in
    select b.id, b.slug, b.code, b.phone, b.service_name, b.b_date, b.b_time
    from bookings b
    where b.status in ('new','confirmed')
      and b.phone is not null and length(regexp_replace(b.phone,'\D','','g')) >= 8
      and ((b.b_date + b.b_time::time) at time zone 'Africa/Cairo') between now() and now() + interval '60 minutes'
      and not exists (select 1 from booking_reminders x where x.booking_id = b.id and x.sent_at is not null)
      and not exists (select 1 from booking_reminders x where x.booking_id = b.id and x.result = 'no_subs')
  loop
    if public.push_ready(r.slug) then
      perform net.http_post(
        url := 'https://readysites-eg.pages.dev/api/push-notify',
        body := jsonb_build_object('code', r.code, 'phone', r.phone, 'slug', r.slug,
                 'title', 'تذكير بموعدك', 'text', coalesce(r.service_name,'') || ' — ' || to_char(r.b_time::time,'HH24:MI')),
        headers := '{"Content-Type":"application/json"}'::jsonb
      );
      insert into booking_reminders(booking_id, slug, code, due_at, sent_at, result)
        values (r.id, r.slug, r.code, ((r.b_date + r.b_time::time) at time zone 'Africa/Cairo'), now(), 'queued')
        on conflict (booking_id) do update set sent_at = now(), result = 'queued';
      n := n + 1;
    else
      insert into booking_reminders(booking_id, slug, code, due_at, result)
        values (r.id, r.slug, r.code, ((r.b_date + r.b_time::time) at time zone 'Africa/Cairo'), 'no_subs')
        on conflict (booking_id) do update set result = 'no_subs' where booking_reminders.sent_at is null;
    end if;
  end loop;
  return n;
end $fn$;

select public.booking_reminders_fire() as sent, (select count(*) from public.booking_reminders where slug like 'reminder-state-barber%') logged, (select result from public.booking_reminders where slug like 'reminder-state-barber%' limit 1) result;

-- The cron job (id 1, name booking-reminders-10m) is scheduled with:
--   select cron.schedule('booking-reminders-10m', '*/10 * * * *',
--                        'select public.booking_reminders_fire()');
--
-- Rollback, if this ever has to go:
--   select cron.unschedule('booking-reminders-10m');
--   drop function if exists public.booking_reminders_fire();
--   drop function if exists public.push_ready(text);
--   drop table if exists public.booking_reminders;
