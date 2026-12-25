-- Provisioning, not migration. Reviewed separately and run by an operator.
--
-- This file creates the reminder sender's identity, grants it exactly four functions, and
-- records the approved destination. It creates no operator identity, and there is no operator
-- function for it to grant anything on. It deliberately does not handle the key: no secret is
-- passed on a command line, in a psql variable, in shell history or in a process list. The key
-- is set through the deployment's own secret store, and this file only validates afterwards
-- that it is present.
--
-- The destination is a literal, not a parameter. A provisioning script that forwards a
-- credential to whatever address someone types is a script that can be talked into sending
-- that credential somewhere else, so there is no address here to type.

-- 1. the identity: no login, no table privileges, the four functions the sender calls
do $do$
begin
  if not exists (select 1 from pg_roles where rolname = 'reminder_sender') then
    create role reminder_sender nologin;
  end if;
end $do$;

grant execute on function public.booking_reminder_claim(bigint) to reminder_sender;
grant execute on function public.booking_reminder_report(bigint, int, jsonb) to reminder_sender;
grant execute on function public.booking_reminder_summary(bigint) to reminder_sender;
grant execute on function public.booking_reminder_expire_attempt(bigint, int) to reminder_sender;

-- PostgREST assumes the role named in the credential's role claim
do $do$
begin
  if exists (select 1 from pg_roles where rolname = 'authenticator') then
    execute 'grant reminder_sender to authenticator';
  end if;
end $do$;

-- NO OPERATOR SURFACE. There is no operator identity in this project that a server can verify,
-- and inventing one to protect a diagnostic is not a trade worth making. So there is no operator
-- function to grant at all: the migration does not define one, and this file creates no operator
-- role, no grant, no membership and no setting. A shop sees its own state through
-- booking_reminder_health, which gates on ownership of that shop and nothing else.

-- 2. the destination: the approved production host, written as a literal
insert into public.app_config(name, value)
  values ('reminder_endpoint', 'https://readysites-eg.pages.dev/api/reminder')
  on conflict (name) do update set value = excluded.value;

-- 3. validation only: reports which slots are present and whether the destination is the
--    approved one, never a value. A false means the sender will fail closed, which is the
--    intended behaviour rather than a silent send.
select
  exists(select 1 from app_config
          where name = 'reminder_endpoint'
            and value = 'https://readysites-eg.pages.dev/api/reminder') as endpoint_pinned,
  exists(select 1 from app_secrets where name = 'reminder_key' and value <> '')  as key_present,
  has_function_privilege('reminder_sender', 'public.booking_reminder_claim(bigint)', 'execute') as sender_can_claim,
  (select count(*) from pg_roles where rolname = 'reminder_operator') = 0 as operator_surface_absent;
