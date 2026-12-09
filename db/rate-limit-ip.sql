-- A per-IP backstop on the five public write paths.
--
-- The caps that already existed count real rows per shop and per phone number the visitor types.
-- Nothing counted the address, so one visitor rotating phone numbers could burn a shop's 300/hour
-- and lock out its real customers. This adds a cheap ceiling of 60 writes/hour per IP on top of the
-- existing caps. The per-shop and per-phone caps stay the primary fence; this one is a backstop and
-- is deliberately loose (mobile networks put many people behind one address).
--
-- Which header, and why it is not the obvious one:
--   * cf-connecting-ip is set by the edge and a client that sends its own is refused with 403 by
--     Cloudflare before the request reaches Postgres. This is the address we trust first.
--   * sb-forwarded-for is set by Supabase's proxy, same value.
--   * x-forwarded-for is APPENDED to: a client sending `X-Forwarded-For: 203.0.113.9` arrives as
--     "203.0.113.9,<real ip>". The FIRST entry is the client's own text, so reading it (as the first
--     version of this function did) is bypassable by rotating a header. Read the LAST entry instead.
--     Proven live: an order placed with that header recorded 203.0.113.9 in rl_hits; after the fix
--     the same order recorded the real address, and a rotated header no longer evades the cap.
--
-- Nothing here costs money and there is no challenge service: no Turnstile, no third party. A
-- visitor with a pool of real addresses and a paid proxy can still get past an IP ceiling; that is
-- stated rather than solved, because the only real fix for it is a paid challenge.
--
-- The table is additive, private (RLS on, no policies, no grants) and pruned inside the same call
-- that writes to it. When request.headers is absent (a direct SQL session, a service context) the
-- guard returns the row untouched instead of pretending to count.

create table if not exists public.rl_hits (
  ip text not null,
  ts timestamptz not null default now()
);
create index if not exists rl_hits_ip_ts on public.rl_hits (ip, ts desc);
alter table public.rl_hits enable row level security;
revoke all on public.rl_hits from anon, authenticated;

create or replace function public.rl_guard() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare v_h json; v_ip text; v_x text; v_n int;
begin
  v_h := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json;
  v_ip := btrim(coalesce(nullif(v_h->>'cf-connecting-ip',''), nullif(v_h->>'sb-forwarded-for',''), ''));
  if v_ip = '' then
    -- last entry is the one the edge appended; earlier entries are client-supplied
    v_x := coalesce(v_h->>'x-forwarded-for','');
    /* string_to_array('', ',') is an empty array, so element 1 is NULL, not ''. Without the
       coalesce this fell through with v_ip = NULL and the insert below failed the not-null
       constraint: any write with no request headers (a SQL session, a service context) was
       rejected with 23502 instead of passing. Found on 2026-12-09 while seeding a fixture. */
    v_ip := btrim(coalesce((string_to_array(v_x, ','))[greatest(array_upper(string_to_array(v_x, ','), 1), 1)], ''));
  end if;
  if coalesce(v_ip,'') = '' then return new; end if;

  delete from public.rl_hits where ip = v_ip and ts < now() - interval '2 hours';

  select count(*) into v_n from public.rl_hits where ip = v_ip and ts > now() - interval '1 hour';
  if v_n >= 60 then
    raise exception 'rate_limited: too many writes from this address' using errcode = 'P0001';
  end if;

  insert into public.rl_hits (ip, ts) values (v_ip, now());
  return new;
end $$;

drop trigger if exists rl_guard_orders on public.orders;
create trigger rl_guard_orders before insert on public.orders for each row execute function public.rl_guard();

drop trigger if exists rl_guard_bookings on public.bookings;
create trigger rl_guard_bookings before insert on public.bookings for each row execute function public.rl_guard();

drop trigger if exists rl_guard_rentals on public.rental_bookings;
create trigger rl_guard_rentals before insert on public.rental_bookings for each row execute function public.rl_guard();

drop trigger if exists rl_guard_leads on public.leads;
create trigger rl_guard_leads before insert on public.leads for each row execute function public.rl_guard();

drop trigger if exists rl_guard_reviews on public.reviews;
create trigger rl_guard_reviews before insert on public.reviews for each row execute function public.rl_guard();
