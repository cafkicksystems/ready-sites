-- booking_reminders_fire: repoint the reminder push off the preview deployment.
--
-- The live function posts to https://preview-tpl.ready-sites.pages.dev/api/push-notify,
-- which is served by a preview deployment outside Cloudflare's protected 100 and under the
-- 30-day retention: earliest break 11 January 2027 (an estimate, not an outage date).
-- This points it at the production host instead.
--
-- PROVENANCE: built from the deployed definition captured read-only from the project at
-- 16:32 EET on 2026-12-23, with exactly one line changed — the url. The committed file
-- db/booking-reminders.sql carries the same function with the preview URL at lines 48 and
-- 86, and its URL differs from the live one (preview-tpl.readysites-eg vs
-- preview-tpl.ready-sites), so the deployed body is the source used here, not the repo.
--
-- Nothing else in the body is altered: same trigger window, same push_ready gate, same
-- booking_reminders bookkeeping, same security definer and search_path.
--
-- WINDOW: no downtime; a CREATE OR REPLACE takes effect for the next cron fire
-- (booking-reminders-10m, every 10 minutes). Rollback at the bottom restores the exact
-- previous body, and can be run at any time after this.

CREATE OR REPLACE FUNCTION public.booking_reminders_fire()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$


-- ---------------------------------------------------------------------------
-- ROLLBACK: the exact definition as deployed before this change (captured 16:32 EET
-- 2026-12-23). Run it as-is to put the preview URL back.
--
-- CREATE OR REPLACE FUNCTION public.booking_reminders_fire()
--  RETURNS integer
--  LANGUAGE plpgsql
--  SECURITY DEFINER
--  SET search_path TO 'public'
-- AS $function$
-- declare r record; n int := 0;
-- begin
--   for r in
--     select b.id, b.slug, b.code, b.phone, b.service_name, b.b_date, b.b_time
--     from bookings b
--     where b.status in ('new','confirmed')
--       and b.phone is not null and length(regexp_replace(b.phone,'\D','','g')) >= 8
--       and ((b.b_date + b.b_time::time) at time zone 'Africa/Cairo') between now() and now() + interval '60 minutes'
--       and not exists (select 1 from booking_reminders x where x.booking_id = b.id and x.sent_at is not null)
--       and not exists (select 1 from booking_reminders x where x.booking_id = b.id and x.result = 'no_subs')
--   loop
--     if public.push_ready(r.slug) then
--       perform net.http_post(
--         url := 'https://preview-tpl.ready-sites.pages.dev/api/push-notify',
--         body := jsonb_build_object('code', r.code, 'phone', r.phone, 'slug', r.slug,
--                  'title', 'تذكير بموعدك', 'text', coalesce(r.service_name,'') || ' — ' || to_char(r.b_time::time,'HH24:MI')),
--         headers := '{"Content-Type":"application/json"}'::jsonb
--       );
--       insert into booking_reminders(booking_id, slug, code, due_at, sent_at, result)
--         values (r.id, r.slug, r.code, ((r.b_date + r.b_time::time) at time zone 'Africa/Cairo'), now(), 'queued')
--         on conflict (booking_id) do update set sent_at = now(), result = 'queued';
--       n := n + 1;
--     else
--       insert into booking_reminders(booking_id, slug, code, due_at, result)
--         values (r.id, r.slug, r.code, ((r.b_date + r.b_time::time) at time zone 'Africa/Cairo'), 'no_subs')
--         on conflict (booking_id) do update set result = 'no_subs' where booking_reminders.sent_at is null;
--     end if;
--   end loop;
--   return n;
-- end $function$
-- 
