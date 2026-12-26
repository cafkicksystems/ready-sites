-- ReadySites console v11 (26 Dec 2026): the email code as a second step next to TOTP.
-- The code itself is never stored: only its sha256 hash. Ten minutes, five attempts, one send
-- per minute and five per hour. It is only offered after a password sign-in, and TOTP stays the
-- primary factor — the email code is the second way in and the way back when the phone is gone.
begin;

create table if not exists public.console_email_codes (
  id bigserial primary key,
  user_id uuid not null,
  email text not null default '',
  code_hash text not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  attempts integer not null default 0,
  consumed_at timestamptz
);
create index if not exists console_email_codes_user_idx on public.console_email_codes(user_id, created_at desc);
alter table public.console_email_codes enable row level security;
revoke all on public.console_email_codes from public, anon, authenticated;

/* تسجيل كود جديد: الحد ١ في الدقيقة و٥ في الساعة، والصلاحية ١٠ دقايق */
create or replace function public.console_email_code_store(p_hash text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_uid uuid := auth.uid(); v_email text := lower(coalesce(auth.jwt()->>'email',''));
begin
  if v_uid is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  if not public.platform_can('view_shops') then return jsonb_build_object('ok',false,'error','auth'); end if;
  if length(coalesce(p_hash,'')) < 32 then return jsonb_build_object('ok',false,'error','hash'); end if;
  if exists (select 1 from public.console_email_codes
             where user_id = v_uid and created_at > now() - interval '1 minute') then
    return jsonb_build_object('ok', false, 'error', 'too_soon', 'retry_in', 60);
  end if;
  if (select count(*) from public.console_email_codes
      where user_id = v_uid and created_at > now() - interval '1 hour') >= 5 then
    return jsonb_build_object('ok', false, 'error', 'too_many', 'retry_in', 3600);
  end if;
  delete from public.console_email_codes where user_id = v_uid and (consumed_at is not null or expires_at < now() - interval '1 day');
  insert into public.console_email_codes(user_id, email, code_hash, expires_at)
  values (v_uid, v_email, p_hash, now() + interval '10 minutes');
  return jsonb_build_object('ok', true, 'expires_in', 600, 'email', v_email);
end $f$;
revoke all on function public.console_email_code_store(text) from public, anon;
grant execute on function public.console_email_code_store(text) to authenticated;

/* التحقق: ٥ محاولات للأحدث بس، وبعدها الكود بيتقفل */
create or replace function public.console_email_code_check(p_hash text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_uid uuid := auth.uid(); c public.console_email_codes;
begin
  if v_uid is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into c from public.console_email_codes
    where user_id = v_uid and consumed_at is null order by created_at desc limit 1;
  if not found then return jsonb_build_object('ok',false,'error','no_code'); end if;
  if c.expires_at < now() then return jsonb_build_object('ok',false,'error','expired'); end if;
  if c.attempts >= 5 then return jsonb_build_object('ok',false,'error','too_many_attempts'); end if;
  if c.code_hash = lower(coalesce(p_hash,'')) then
    update public.console_email_codes set consumed_at = now() where id = c.id;
    return jsonb_build_object('ok', true);
  end if;
  update public.console_email_codes set attempts = attempts + 1 where id = c.id;
  return jsonb_build_object('ok', false, 'error', 'code', 'left', 4 - c.attempts);
end $f$;
revoke all on function public.console_email_code_check(text) from public, anon;
grant execute on function public.console_email_code_check(text) to authenticated;

commit;
