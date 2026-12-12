-- A recovery link must stop working once it has been used to set a password.
-- Supabase revokes the refresh token on a global logout, but the access token that came
-- in the link stays valid for about an hour, so the same link could be replayed.
-- This records the moment of the last reset per user, and the reset page refuses any
-- link whose token was issued before it.
rollback;
begin;

create table if not exists public.password_resets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  reset_at timestamptz not null default now()
);
alter table public.password_resets enable row level security;
revoke all on public.password_resets from public, anon, authenticated;

create or replace function public.rs_password_reset_mark() returns boolean
language plpgsql security definer set search_path to 'public' as $f$
declare u uuid := auth.uid();
begin
  if u is null then return false; end if;
  insert into public.password_resets(user_id, reset_at) values (u, now())
    on conflict (user_id) do update set reset_at = now();
  return true;
end $f$;
revoke all on function public.rs_password_reset_mark() from public, anon;
grant execute on function public.rs_password_reset_mark() to authenticated;

-- true when the link's token was issued after the last completed reset
create or replace function public.rs_link_still_valid(p_issued_at timestamptz) returns boolean
language sql stable security definer set search_path to 'public' as $f$
  select coalesce(
    (select p_issued_at >= r.reset_at from public.password_resets r where r.user_id = auth.uid()),
    true);
$f$;
revoke all on function public.rs_link_still_valid(timestamptz) from public, anon;
grant execute on function public.rs_link_still_valid(timestamptz) to authenticated;

commit;
