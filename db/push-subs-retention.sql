-- Retention: the application never deletes a subscription row. REVIEW ONLY, not applied.
--
-- Unsubscribe and automatic pruning DEACTIVATE. Only the deliberate shop erase deletes, and that
-- path is left exactly as it is: it is the stated exception, and sweeping it up here would change
-- the one operation whose whole purpose is removal.
--
-- Every function below keeps its signature, its owner and its privileges: CREATE OR REPLACE
-- preserves all three, and this file issues no grant and no revoke. The deployed ACLs are preserved
-- as recorded: push_mark and push_sub_drop carry an explicit PUBLIC entry (=X/postgres) and
-- push_targets / push_targets_row grant only postgres and service_role. Nothing here tidies that,
-- adds an anon entry, or removes the PUBLIC entry: both would change live access on their system.
--
-- PRUNING ALREADY EXISTS. The live push_mark deletes a row once fails reaches five; this file does
-- not introduce pruning, it changes what pruning does with the row. The bodies are the committed
-- snapshots we hold (db/live-functions-2026-12-15-after-invariant.sql), with the verb changed and
-- the readers narrowed to active rows; nothing else is rewritten.

-- FAIL CLOSED ON IDENTITY. CREATE OR REPLACE only replaces a function whose exact signature
-- already exists; if it does not, PostgreSQL CREATES it, with EXECUTE to PUBLIC. This file replaces
-- four functions and must never add one: a newly created push_mark callable by PUBLIC would
-- deactivate subscriptions, and a newly created reader would hand out delivery material. So each
-- replacement is preceded by a check that the signature exists, and a missing one aborts the whole
-- transaction. The deployed identities are now known from their catalog capture (one overload each);
-- the two-argument push_mark is ASSERTED ABSENT rather than left unmentioned, because it was never
-- live and recreating it would add a PUBLIC-callable function that deactivates by endpoint with no
-- secret.
begin;

do $pre$
declare missing text[] := array[]::text[];
begin
  /* the four identities the deployed database has, exactly one overload each */
  if to_regprocedure('public.push_sub_drop(text)') is null then missing := missing || array['push_sub_drop(text)']::text[]; end if;
  if to_regprocedure('public.push_mark(text,boolean,text)') is null then missing := missing || array['push_mark(text,boolean,text)']::text[]; end if;
  if to_regprocedure('public.push_targets_row(text,bigint)') is null then missing := missing || array['push_targets_row(text,bigint)']::text[]; end if;
  if to_regprocedure('public.push_targets(text,text)') is null then missing := missing || array['push_targets(text,text)']::text[]; end if;
  if array_length(missing,1) is not null then
    raise exception 'retention refused: % does not exist in this database. This file replaces existing functions only and will not create one. Nothing has been changed.', array_to_string(missing, ', ');
  end if;
  /* and the two-argument push_mark must NOT be here. The deployed form takes the secret and refuses
     when it is null; the older two-argument form was never live. Recreating it would add a function
     that deactivates by endpoint with no secret, which is exactly the widening this file forbids. */
  if to_regprocedure('public.push_mark(text,boolean)') is not null then
    raise exception 'retention refused: public.push_mark(text,boolean) exists in this database. The deployed form is push_mark(text,boolean,text); the two-argument form must not be created, and this file will not replace one either. Nothing has been changed.';
  end if;
end $pre$;

-- 1. unsubscribe: deactivate the same rows it used to delete, same scope, same answer
create or replace function public.push_sub_drop(p_endpoint text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  /* active = false, not delete: the row is the record that this device once subscribed, and a
     re-registration by the same owner reactivates it. The caller sees the same ok it always saw. */
  update push_subs p
     set active = false
    from shops s
   where p.endpoint = left(p_endpoint,600)
     and s.slug = p.slug
     and s.owner_user = auth.uid();
  return jsonb_build_object('ok',true);
end $function$;

-- 2. pruning: a device that fails five times is deactivated, not erased
create or replace function public.push_mark(p_endpoint text, p_ok boolean, p_secret text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if nullif(trim(coalesce(p_secret,'')),'') is null then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  update push_subs set last_ok = case when p_ok then now() else last_ok end,
                       fails   = case when p_ok then 0 else fails + 1 end
   where endpoint = left(p_endpoint,600) and secret = p_secret;
  if not found then return jsonb_build_object('ok',false,'error','auth'); end if;
  update push_subs set active = false
   where endpoint = left(p_endpoint,600) and secret = p_secret and fails >= 5;
  return jsonb_build_object('ok',true);
end $function$;

-- 3. the readers: a row that is not active is not a subscription to send to
create or replace function public.push_targets_row(p_kind text, p_id bigint)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_slug text; v_code text; v_subs jsonb;
begin
  if p_kind = 'booking' then
    select b.slug, b.code into v_slug, v_code from bookings b where b.id = p_id;
  else
    select o.slug, o.code into v_slug, v_code from orders o where o.id = p_id;
  end if;
  if v_slug is null then return null; end if;
  select coalesce(jsonb_agg(jsonb_build_object('endpoint',p.endpoint,'p256dh',p.p256dh,'auth',p.auth,'secret',p.secret)),'[]'::jsonb)
    into v_subs from push_subs p where p.slug = v_slug and p.active is true;
  return jsonb_build_object('slug', v_slug, 'code', v_code, 'subs', v_subs);
end $function$;

create or replace function public.push_targets(p_code text, p_phone text)
returns jsonb
language sql
security definer
set search_path to 'public'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('endpoint',p.endpoint,'p256dh',p.p256dh,'auth',p.auth,'secret',p.secret)),'[]'::jsonb)
  from push_subs p
  join orders o on o.slug = p.slug
  where upper(o.code) = upper(trim(coalesce(p_code,'')))
    and norm_phone(o.phone) is not distinct from norm_phone(p_phone)
    and o.created_at > now() - interval '1 day'
    and p.active is true;
$function$;

commit;
