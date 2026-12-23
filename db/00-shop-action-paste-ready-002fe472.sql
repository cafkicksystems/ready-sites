-- ============================================================================
-- ملف واحد، يتلزق زي ما هو في Supabase ← SQL Editor ← New query ← Run.
-- مفيش أي حاجة تانية محتاجة تتنفّذ، ومفيش ملفات ولا أوامر shell.
-- كله معاملة واحدة: لو وقف على أي خطأ، مفيش حاجة اتغيّرت خالص.
-- لو وقف، ابعت رسالة الخطأ زي ما هي — فيها اسم الدالة، وتوقيعها، والأنكور اللي كان بيدوّر عليه،
-- وسطور من الجسم المنشور نفسه عشان نعرف شكله الحقيقي.
-- ============================================================================

-- shop action: the owner's explicit button behaviour (2026-12-23)
--
-- WHAT THIS IS
-- Today the button behaviour is a consequence of the activity: shops_kind_sync derives
-- shops.kind from shops.template on insert or template change (db/shop-kind-guard.sql:33-44),
-- and every guard and reader follows kind. This migration adds shops.action, the owner's own
-- choice of booking / order / cart, and makes kind follow it when it is set.
--
-- THE RULE, at the shop level
--   action is null  -> kind = public.shop_kind(template). Byte for byte today's behaviour.
--   action set      -> kind = public.shop_kind_for(template, action). action wins.
--
-- THE RULE, at the item level (section 9, added after his correction)
--   A barber sells a haircut appointment and also clippers; the clippers go to the cart. So the
--   item decides its own button, the shop action is only the default for items that set none,
--   and one shop can take bookings and orders at the same time.
--   item action set   -> that item's kind
--   item action null  -> the shop's kind (its action, else shop_kind(template))
--   The four guards compare against the items' effective kind instead of the shop kind. kind
--   stays the shop's default and the value every reader still shows. rental_book is left alone:
--   a rental is rented by date range, not by item, so rentals stay whole-shop.
--
-- WHAT THIS FILE DOES NOT DO
-- It does not touch public.shop_kind. The deployed body is newer than db/shop-kind-guard.sql:
-- shop_kind('tailor') returns 'booking' live, while the committed file classifies tailor as
-- 'order'. Re-shipping that file's body would silently regress live shops: every tailor shop
-- would flip from booking to order on its next template write, booking_create would start
-- answering wrong_kind for it, and the bookings already on it would point at a flow that no
-- longer exists. That is the one line to remember before editing this file.
-- It does not rewrite the two kind readers wholesale; section 7 patches them by anchor and
-- refuses to run if the anchor is not there.
--
-- Run inside one transaction. Every step is additive and idempotent.
--
-- THE WAY BACK: shop-action-down.sql puts the database back exactly as it was. It restores from
-- the snapshot this file takes in section 0, and it has to: the deployed bodies of these functions
-- are not in any committed file, so a down file written from the committed sources would restore
-- the wrong bodies and look like it worked. The snapshot is one row in public.shop_action_rollback,
-- created inside this transaction, so an aborted run leaves no table behind either.

begin;

-- ---------------------------------------------------------------------------
-- 0. the pre-state, captured before anything changes
--
--    shop-action-down.sql puts the database back exactly as it was, and it can only do that
--    from a snapshot: the deployed bodies of these functions are not in any committed file
--    (shop_public's is newer than the migration that last shipped it, and section 10 exists
--    precisely because we do not know the deployed shapes). A down file written from the
--    committed sources would restore the wrong bodies and look like it worked.
--
--    So the up file records what it is about to replace, in one row, and the down file
--    restores from it. On conflict do nothing: a second run of this file keeps the first
--    snapshot, which is the true pre-state, instead of overwriting it with a migrated one.
-- ---------------------------------------------------------------------------
create table if not exists public.shop_action_rollback (
  id int primary key,
  captured_at timestamptz not null default now(),
  functions jsonb not null,
  trigger_def text,
  trigger_present boolean not null,
  col_shops_action boolean not null,
  col_products_action boolean not null
);

insert into public.shop_action_rollback
  (id, functions, trigger_def, trigger_present, col_shops_action, col_products_action)
select 1,
  (select coalesce(jsonb_agg(jsonb_build_object(
            'name', p.proname,
            'args', pg_get_function_identity_arguments(p.oid),
            'def', pg_get_functiondef(p.oid),
            'comment', obj_description(p.oid, 'pg_proc'),
            /* pg_get_functiondef carries neither the owner nor the grants, so a down file built
               from it alone restores the body and silently changes who owns it and who may call it */
            'owner', pg_get_userbyid(p.proowner),
            'acl', case when p.proacl is null then null else
                     (select coalesce(jsonb_agg(jsonb_build_object(
                               'grantee', case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end,
                               'priv', a.privilege_type,
                               'grantable', a.is_grantable)), '[]'::jsonb)
                        from aclexplode(p.proacl) a) end)), '[]'::jsonb)
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('shop_create','shop_public','shops_kind_sync','order_create',
                        'order_create_checked','booking_create','booking_create_multi',
                        'shop_kind_for','shop_action_set','item_action','item_kind',
                        'items_refuse','product_action_set')),
  (select pg_get_triggerdef(t.oid)
     from pg_trigger t join pg_class c on c.oid = t.tgrelid
     join pg_namespace ns on ns.oid = c.relnamespace
    where ns.nspname = 'public' and c.relname = 'shops'
      and t.tgname = 'shops_kind_sync' and not t.tgisinternal limit 1),
  exists(select 1 from pg_trigger t join pg_class c on c.oid = t.tgrelid
          join pg_namespace ns on ns.oid = c.relnamespace
          where ns.nspname = 'public' and c.relname = 'shops'
            and t.tgname = 'shops_kind_sync' and not t.tgisinternal),
  exists(select 1 from information_schema.columns
          where table_schema = 'public' and table_name = 'shops' and column_name = 'action'),
  exists(select 1 from information_schema.columns
          where table_schema = 'public' and table_name = 'products' and column_name = 'action')
on conflict (id) do nothing;

/* THE SNAPSHOT IS SOURCE CODE, NOT DATA. It holds pg_get_functiondef for the order path and the
   storefront; a table in the public schema is reachable through PostgREST unless it is closed,
   so it is closed here: row level security on, no policy, and every grant taken away from the
   roles a browser request can carry. The migration itself reads it as the owning role, which
   row level security does not restrict. */
alter table public.shop_action_rollback enable row level security;
revoke all on public.shop_action_rollback from public;
do $do$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'revoke all on public.shop_action_rollback from anon';
  end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    execute 'revoke all on public.shop_action_rollback from authenticated';
  end if;
end $do$;

-- ---------------------------------------------------------------------------
-- 1. the column
-- ---------------------------------------------------------------------------
alter table shops add column if not exists action text;

do $do$ begin
  if not exists (select 1 from pg_constraint where conname = 'shops_action_chk') then
    alter table shops add constraint shops_action_chk
      check (action is null or action in ('booking','order','cart'));
  end if;
end $do$;

/* the item's own behaviour. Created here rather than in section 9 because section 7's payload
   patch has to be able to name products.action: a function body is validated when it is
   created, so the column must exist before the reader that returns it is replaced.
   Section 9 repeats this statement with "if not exists", so each section still reads alone. */
alter table products add column if not exists action text;

do $do$ begin
  if not exists (select 1 from pg_constraint where conname = 'products_action_chk') then
    alter table products add constraint products_action_chk
      check (action is null or action in ('booking','order','cart'));
  end if;
end $do$;

-- ---------------------------------------------------------------------------
-- 2. the effective kind
--    booking on a rental template stays rental: units are rented by date range and must not
--    turn into appointment slots. order and cart are the same transaction kind.
-- ---------------------------------------------------------------------------
create or replace function public.shop_kind_for(p_template text, p_action text)
returns text
language sql stable as $f$
  select case
    when coalesce(p_action,'') = '' then public.shop_kind(p_template)
    when p_action = 'booking' then
      (case when public.shop_kind(p_template) = 'rental' then 'rental' else 'booking' end)
    when p_action in ('order','cart') then 'order'
    else public.shop_kind(p_template) end
$f$;
-- Volatility: declared stable, not immutable, on purpose. The committed public.shop_kind is
-- immutable, but the deployed body is newer than the committed file and I cannot read its
-- volatility from outside. A stable function may call an immutable one; an immutable one that
-- calls a stable one is a lie and can be cached wrongly. stable costs nothing here: it is
-- evaluated per row in the trigger and is never used in an index expression.
--
-- DECISION, written down so it is not discovered later: booking on a rental template resolves to
-- rental. An owner who picks booking and later switches the template to a rental activity becomes
-- a rental shop. That is deliberate: the units are rented by date range, and an appointment flow
-- over rental units would leave the units with no way to be booked. The alternative, keeping
-- booking and hiding the date range, would strand every rental unit on the shop.

-- ---------------------------------------------------------------------------
-- 3. backfill assertion: no existing row may change kind.
--    Runs BEFORE the trigger swap below, on purpose: a surprise count stops the migration
--    before anything is attached to the table. Every existing shop has action null, so this
--    must be zero. If it is not, the exception names the count and nothing is committed.
-- ---------------------------------------------------------------------------
do $do$
declare n int; v_slugs text;
begin
  select count(*) into n from shops where kind is distinct from public.shop_kind_for(template, action);
  if n > 0 then
    select string_agg(slug, ', ' order by slug) into v_slugs
      from (select slug from shops where kind is distinct from public.shop_kind_for(template, action) order by slug limit 5) x;
    raise exception 'shop-action: % existing shops would change kind; refusing to migrate. First rows: %', n, v_slugs;
  end if;
end $do$;

-- ---------------------------------------------------------------------------
-- 4. the trigger learns about action
--    kind is written here and nowhere else. Any writer that changes template or action gets
--    the right kind in the same statement, so the column and the trigger cannot drift.
-- ---------------------------------------------------------------------------
create or replace function public.shops_kind_sync() returns trigger
language plpgsql as $f$
begin
  /* OLD is unassigned on INSERT, so it is never referenced on that branch. */
  if tg_op = 'INSERT' then
    new.kind := public.shop_kind_for(new.template, new.action);
  elsif new.template is distinct from old.template or new.action is distinct from old.action then
    new.kind := public.shop_kind_for(new.template, new.action);
  end if;
  return new;
end $f$;

drop trigger if exists shops_kind_sync on shops;
create trigger shops_kind_sync before insert or update of template, action on shops
for each row execute function public.shops_kind_sync();

-- ---------------------------------------------------------------------------
-- 5. the owner-only update
--    Modelled on shop_kind_set, not on shop_save: it is a validated path of its own, the way
--    the type panel is. Same blockers payload shape so the dashboard can render a refusal with
--    the code it already has.
--    order <-> cart keeps the transaction kind and is always allowed.
--    booking <-> order/cart changes it and needs the shop to be empty of anything that would
--    be stranded: the exact predicate shop_kind_set uses.
-- ---------------------------------------------------------------------------
create or replace function public.shop_action_set(p_slug text, p_action text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  s shops;
  v_act text := nullif(trim(coalesce(p_action,'')), '');
  v_sam int; v_own int; v_ord int; v_bk int; v_rn int;
  v_from text; v_to text; v_menu_cleared boolean := false;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s.slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;

  if v_act is not null and v_act not in ('booking','order','cart') then
    return jsonb_build_object('ok', false, 'error', 'action');
  end if;

  if coalesce(s.action,'') = coalesce(v_act,'') then
    return jsonb_build_object('ok', true, 'action', s.action, 'kind', s.kind, 'unchanged', true);
  end if;

  v_from := coalesce(s.kind, public.shop_kind(s.template));
  v_to   := public.shop_kind_for(s.template, v_act);

  /* same transaction kind: no data can be stranded, no blockers needed */
  if v_to = v_from then
    update shops set action = v_act, updated_at = now() where slug = p_slug;
    return jsonb_build_object('ok', true, 'action', v_act, 'kind', v_to, 'unchanged_kind', true);
  end if;

  /* the transaction kind changes: the predicate from shop_kind_set, reused not rewritten */
  select count(*) filter (where from_template), count(*) filter (where not from_template)
    into v_sam, v_own from products where slug = p_slug;
  select count(*) into v_ord from orders where slug = p_slug;
  select count(*) into v_bk  from bookings where slug = p_slug;
  select count(*) into v_rn  from rental_bookings where slug = p_slug;

  if v_ord > 0 or v_bk > 0 or v_rn > 0 or v_own > 0 then
    return jsonb_build_object(
      'ok', false, 'error', 'not_empty',
      'blockers', jsonb_build_object('orders', v_ord, 'bookings', v_bk, 'rentals', v_rn,
                                     'products', v_own, 'sample_products', v_sam),
      'from_kind', v_from, 'to_kind', v_to);
  end if;

  v_menu_cleared := v_to <> 'order' and coalesce(s.menu_only, false);
  update shops set action = v_act,
                    menu_only = case when v_to = 'order' then menu_only else false end,
                    updated_at = now()
   where slug = p_slug;
  select * into s from shops where slug = p_slug;
  return jsonb_build_object('ok', true, 'action', s.action, 'kind', s.kind,
                            'menu_cleared', v_menu_cleared, 'sample_products', v_sam);
end $$;

revoke execute on function public.shop_action_set(text, text) from public, anon;
grant execute on function public.shop_action_set(text, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 6. the create contract
--    shop_create has two committed bodies (db/shop-create-idempotent.sql and
--    db/shop-lifecycle.sql:249-281) and the deployed one is not established from outside.
--    Rather than pick and risk changing which shop a legacy multi-shop owner gets back, this
--    rewrites whichever body is deployed: it takes the current 3-argument definition, asserts
--    its anchors, adds p_action and the insert column, and re-creates it. If any anchor is
--    missing it raises and changes nothing, so it cannot silently do the wrong thing.
--    The existing return, the existing-shop no-op and the allocation are untouched.
-- ---------------------------------------------------------------------------
do $do$
declare
  v_def text;
  v_new text;
  v_have4 boolean;
  v_actual text;
begin
  select exists(select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'public' and p.proname = 'shop_create' and p.pronargs = 4) into v_have4;
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'shop_create' and p.pronargs = 3;
  if v_def is null then
    /* already migrated: the 4-argument form is there and the old overload is gone */
    if v_have4 then
      raise notice 'shop-action: shop_create already carries p_action; skipping';
      return;
    end if;
    raise exception E'shop-action stopped: public.shop_create(p_template text, p_name text, p_theme jsonb) was not found in this database, and the 4-argument form is not there either.\n  nothing was applied. Send this message back as it is.';
  end if;

  v_new := v_def;

  /* signature: add the fourth parameter with a default, so old callers keep working */
  if position('(p_template text, p_name text, p_theme jsonb)' in v_new) = 0 then
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%p_template%', '%v_slug%', '%login required%', '%owner_user%', '%handle%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
    raise exception E'shop-action stopped: public.shop_create was not patched because its signature anchor is not in the deployed body.\n  function: public.shop_create(p_template text, p_name text, p_theme jsonb)\n  expected anchor: (p_template text, p_name text, p_theme jsonb)\n%  nothing was applied. Send this message back as it is.', v_actual;
  end if;
  v_new := replace(v_new,
    '(p_template text, p_name text, p_theme jsonb)',
    '(p_template text, p_name text, p_theme jsonb, p_action text DEFAULT NULL)');

  /* declare: the action, normalised once */
  if position('declare v_slug text;' in v_new) = 0 then
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%p_template%', '%v_slug%', '%login required%', '%owner_user%', '%handle%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
    raise exception E'shop-action stopped: public.shop_create was not patched because its declare anchor is not in the deployed body.\n  function: public.shop_create(p_template text, p_name text, p_theme jsonb)\n  expected anchor: declare v_slug text;\n%  nothing was applied. Send this message back as it is.', v_actual;
  end if;
  v_new := replace(v_new,
    'declare v_slug text;',
    'declare v_act text := nullif(trim(coalesce(p_action,'''')),''''); v_slug text;');

  /* validate before anything is created: a rental template cannot take an order action,
     because its units are rented by date and there is no order flow for them */
  if position('if v_uid is null then raise exception ''login required'' using errcode=''28000''; end if;' in v_new) = 0 then
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%p_template%', '%v_slug%', '%login required%', '%owner_user%', '%handle%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
    raise exception E'shop-action stopped: public.shop_create was not patched because its auth anchor is not in the deployed body.\n  function: public.shop_create(p_template text, p_name text, p_theme jsonb)\n  expected anchor: if v_uid is null then raise exception ''login required'' using errcode=''28000''; end if;\n%  nothing was applied. Send this message back as it is.', v_actual;
  end if;
  v_new := replace(v_new,
    'if v_uid is null then raise exception ''login required'' using errcode=''28000''; end if;',
    'if v_uid is null then raise exception ''login required'' using errcode=''28000''; end if;'
    || E'\n  if v_act is not null and v_act not in (''booking'',''order'',''cart'') then raise exception ''bad_action'' using errcode=''22023''; end if;'
    || E'\n  if v_act in (''order'',''cart'') and public.shop_kind(coalesce(p_template,''shop'')) = ''rental'' then raise exception ''bad_action_rental'' using errcode=''22023''; end if;');

  /* insert: carry the choice; the trigger derives kind from it */
  if position('owner_user, handle)' in v_new) = 0 or position('v_uid, v_h);' in v_new) = 0 then
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%p_template%', '%v_slug%', '%login required%', '%owner_user%', '%handle%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
    raise exception E'shop-action stopped: public.shop_create was not patched because its insert anchor is not in the deployed body.\n  function: public.shop_create(p_template text, p_name text, p_theme jsonb)\n  expected anchors: owner_user, handle)  and  v_uid, v_h);\n%  nothing was applied. Send this message back as it is.', v_actual;
  end if;
  v_new := replace(v_new, 'owner_user, handle)', 'owner_user, handle, action)');
  v_new := replace(v_new, 'v_uid, v_h);', 'v_uid, v_h, v_act);');

  execute v_new;
end $do$;

/* one entry point only: the 3-argument overload would make PostgREST ambiguous */
drop function if exists public.shop_create(text, text, jsonb);

-- ---------------------------------------------------------------------------
-- 7. the readers
--    kind is read in more than one place. Every reader below must expose the stored column,
--    not recompute it from template, or the storefront will disagree with itself.
--
--    7a. shop_public — patched here by anchor. It is the payload the storefront consumes.
--        (The deployed body is newer than db/pickup-only.sql:298-328; the anchor is the one
--        line that computes kind, which both versions share.)
--        Two replacements, both strictly additive:
--          7a-1 the shop object gains 'action' next to the stored kind.
--          7a-2 each product gains its own 'action', anchored on the first of three product
--               keys that exists in the body. Without it the storefront cannot see an item's
--               behaviour and silently falls back to the shop's, and the dashboard editor
--               cannot show what an item is set to.
--    7b. the lifecycle reader (db/shop-lifecycle.sql:138-168, kind at :157) — NOT patched
--        here: its exact body is not in hand. Patch by hand: replace the expression
--        public.shop_kind(s.template) with s.kind in that function's kind field, and add
--        'action', s.action next to it. Then run the verification query at the end of this
--        file; it lists every shop where an unpatched reader would be wrong.
--    7c. order_create / order_create_attempt / _v2, booking_create / booking_create_multi —
--        untouched. They guard on s.kind, which is now the effective kind.
--    7d. rental_book — untouched, and not verified: its body is not in the packets.
-- ---------------------------------------------------------------------------
do $do$
declare
  v_def text;
  v_new text;
  v_anchor text;
  v_hit text;
  v_actual text;
  v_anchors text[] := array[
    '''sold_out'',coalesce(p.sold_out,false)',
    '''variants'',coalesce(p.variants,''[]''::jsonb)',
    '''sort'',p.sort'
  ];
begin
  select pg_get_functiondef(p.oid) into v_def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'shop_public' and p.pronargs = 1;
  if v_def is null then
    raise exception E'shop-action stopped: public.shop_public(p_slug text) was not found in this database.\n  nothing was applied. Send this message back as it is.';
  end if;
  v_new := v_def;

  /* 7a-1: the shop object carries the stored kind and the owner's action */
  if position('''kind'',s.kind,''action'',s.action' in v_new) > 0 then
    raise notice 'shop-action: shop_public already exposes kind and action; skipping that half';
  elsif position('''kind'',public.shop_kind(s.template)' in v_new) = 0 then
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%kind%', '%action%', '%products%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
    raise exception E'shop-action stopped: public.shop_public was not patched because its kind anchor is not in the deployed body.\n  function: public.shop_public(p_slug text)\n  expected anchor: ''kind'',public.shop_kind(s.template)\n%  nothing was applied. Send this message back as it is.', v_actual;
  else
    v_new := replace(v_new, '''kind'',public.shop_kind(s.template)', '''kind'',s.kind,''action'',s.action');
  end if;

  /* 7a-2: every product carries its own action, so the storefront can render the item's
     button and the dashboard editor can show what the item is set to. Strictly additive:
     one new key, no existing key renamed or reshaped, so an old client reads the payload
     it read before. Without this key the page falls back to the shop's behaviour for every
     item and the item layer is invisible, which is a silent failure and not an error. */
  if position('''action'',p.action' in v_new) > 0 then
    raise notice 'shop-action: shop_public products already carry action; skipping that half';
  else
    v_hit := null;
    foreach v_anchor in array v_anchors loop
      if position(v_anchor in v_new) > 0 then v_hit := v_anchor; exit; end if;
    end loop;
    if v_hit is null then
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%kind%', '%action%', '%products%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
      raise exception E'shop-action stopped: public.shop_public was not patched because no product anchor is in the deployed body.\n  function: public.shop_public(p_slug text)\n  anchors tried: ''sold_out'',coalesce(p.sold_out,false) | ''variants'',coalesce(p.variants,''[]''::jsonb) | ''sort'',p.sort\n%  nothing was applied. Send this message back as it is.', v_actual;
    end if;
    v_new := replace(v_new, v_hit, '''action'',p.action,' || v_hit);
  end if;

  execute v_new;
end $do$;

-- ---------------------------------------------------------------------------
-- 8. the dashboard's type panel reads kind back from shop_kind_set; nothing to change there.
--    One line does need it: shop_kind_set decides whether to clear menu_only with
--    public.shop_kind(v_tpl). With an explicit action the effective kind is different, so that
--    decision must use the same function the trigger uses. Patch by hand, in
--    public.shop_kind_set (current body lives in db/shop-menu-forced.sql):
--      replace  public.shop_kind(v_tpl) <> 'order'      ->  public.shop_kind_for(v_tpl, s.action) <> 'order'
--      replace  case when public.shop_kind(v_tpl) = 'order' then menu_only else false end
--            ->  case when public.shop_kind_for(v_tpl, s.action) = 'order' then menu_only else false end
--    Both occurrences are in the same function; the verification query below catches a miss.
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- 9. THE ITEM LAYER
--
--    His words: a barber sells an appointment for a haircut and also sells products, like
--    clippers, and the clippers obviously go to the cart. So the item decides its own button,
--    the shop supplies the default, and one shop can take bookings and orders at the same time.
--
--    THE LEGACY INVARIANT, stated once and enforced below by construction:
--    for a shop with no shop action and no item action, item_action() returns
--    public.shop_kind(template) for every item, which is exactly what every guard and every
--    reader uses today. No existing shop changes behaviour, and it is the coalesce chain that
--    guarantees it, not a special case bolted on for old rows.
-- ---------------------------------------------------------------------------
-- the column and its check constraint are created in section 1, because the payload patch in
-- section 7 has to name the column before it can return it. Repeated here with "if not exists"
-- so this section reads on its own.
alter table products add column if not exists action text;

do $do$ begin
  if not exists (select 1 from pg_constraint where conname = 'products_action_chk') then
    alter table products add constraint products_action_chk
      check (action is null or action in ('booking','order','cart'));
  end if;
end $do$;

-- the behaviour of one item: its own action, else the shop's, else the template's derivation
create or replace function public.item_action(p_slug text, p_id bigint)
returns text
language sql stable as $f$
  select coalesce(
    (select nullif(trim(coalesce(p.action,'')),'') from products p where p.slug = p_slug and p.id = p_id),
    (select nullif(trim(coalesce(s.action,'')),'') from shops s where s.slug = p_slug),
    public.shop_kind((select s.template from shops s where s.slug = p_slug)))
$f$;

-- the transaction kind that behaviour implies: cart and order are the same kind, booking on a
-- rental template is rental. This is what the guards compare, so the guards never look at the
-- shop kind again.
create or replace function public.item_kind(p_slug text, p_id bigint)
returns text
language sql stable as $f$
  select public.shop_kind_for((select s.template from shops s where s.slug = p_slug),
                              public.item_action(p_slug, p_id))
$f$;

-- does any item in this request resolve to a kind other than the one being submitted?
create or replace function public.items_refuse(p_slug text, p_items jsonb, p_want text)
returns boolean
language sql stable as $f$
  select exists (
    select 1
      from jsonb_array_elements(coalesce(p_items,'[]'::jsonb)) e
      cross join lateral (select nullif(trim(coalesce(e->>'id','')),'')::bigint as pid) x
     where x.pid is not null
       and public.item_kind(p_slug, x.pid) is distinct from p_want)
$f$;

-- item-level assertion: no product may resolve to a kind other than its shop's at apply time.
-- Runs after the column exists and before any guard is rewritten.
do $do$
declare n int; v_slugs text;
begin
  select count(*) into n
    from products p join shops s on s.slug = p.slug
   where p.action is not null
     and public.item_kind(p.slug, p.id) is distinct from coalesce(s.kind, public.shop_kind(s.template));
  if n > 0 then
    select string_agg(q.x, ', ' order by q.x) into v_slugs from (
      select p.slug || '#' || p.id as x
        from products p join shops s on s.slug = p.slug
       where p.action is not null
         and public.item_kind(p.slug, p.id) is distinct from coalesce(s.kind, public.shop_kind(s.template))
       order by 1 limit 5) q;
    raise exception 'shop-action: % products would change kind; refusing to migrate. First: %', n, v_slugs;
  end if;
end $do$;

-- the owner-only setter for one item: its own column, its own validation, its own ownership check.
-- It does not touch shop_save and does not depend on the shape of that writer.
create or replace function public.product_action_set(p_slug text, p_id bigint, p_action text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  s shops;
  v_act text := nullif(trim(coalesce(p_action,'')), '');
  v_kind text;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s.slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  if v_act is not null and v_act not in ('booking','order','cart') then
    return jsonb_build_object('ok', false, 'error', 'action');
  end if;
  if not exists (select 1 from products where slug = p_slug and id = p_id) then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  /* RENTALS ARE WHOLE-SHOP. A unit is rented from one date to another; it is not an appointment
     and not an order, so on a rental shop the item cannot be given another behaviour.
     A shop that both rents units and sells products is a third case nobody asked for, and it is
     deliberately not invented here. */
  if coalesce(s.kind,'') = 'rental' and v_act is not null and v_act <> 'booking' then
    return jsonb_build_object('ok', false, 'error', 'rental_shop');
  end if;
  update products set action = v_act where slug = p_slug and id = p_id;
  v_kind := public.item_kind(p_slug, p_id);
  return jsonb_build_object('ok', true, 'id', p_id, 'action', v_act, 'kind', v_kind);
end $$;

revoke execute on function public.product_action_set(text, bigint, text) from public, anon;
grant execute on function public.product_action_set(text, bigint, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 10. THE FOUR GUARDS: from the shop kind to the items' kind
--
--    Each rewrite is done by anchor on the deployed body and refuses if the shape is not what
--    this file expects. The refusal keeps error 'wrong_kind' and the same jsonb shape: the
--    storefront renders that message, and db/shop-kind-guard.sql:355 is a self-test that greps
--    the function bodies for the string 'wrong_kind'. Losing it would fail the build and would
--    look like a cosmetic rename.
--
--    kind keeps its column, its constraint, its derivation and its readers; it stops being the
--    permission and becomes the shop's default, which is what the owner described.
-- ---------------------------------------------------------------------------

-- 10a. order_create
do $do$
declare v_def text; v_new text; v_args text; v_actual text;
  a_constant text;
  r_constant text;
begin
  a_constant := $anc$  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce(s.kind,'order') <> 'order' then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce(s.kind,'order'));
  end if;$anc$;
  r_constant := $rep$  /* كل صنف بيحل لسلوكه هو: الحجز أو الإيجار جوه طلب مرفوض، والقالب آخر الخيط */
  if public.items_refuse(p_slug, p_items, 'order') then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce(s.kind,'order'));
  end if;$rep$;
  select pg_get_functiondef(p.oid), pg_get_function_arguments(p.oid) into v_def, v_args
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.proname='order_create' and p.pronargs=13;
  if v_def is null then
    raise exception E'shop-action stopped: public.order_create was not found in this database with the expected argument count.\n  looked for: public.order_create with 13 arguments\n  nothing was applied. Send this message back as it is.';
  end if;
  if position(a_constant in v_def) = 0 then
    if position('items_refuse' in v_def) > 0 then raise notice 'shop-action: public.order_create is already item-guarded; skipping';
    else
    if position('wrong_kind' in v_def) = 0 then
      v_actual := E'  what the deployed body says:\n    the body contains no ''wrong_kind'' at all — this function is shaped differently from every variant we know.\n';
    else
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%wrong_kind%', '%kind%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
    end if;
      raise exception E'shop-action stopped: public.order_create was not patched because its guard anchor is not in the deployed body.\n  function: public.order_create(%)\n  expected anchor: %\n%  nothing was applied. Send this message back as it is.',
        v_args, left(replace(a_constant, E'\n', ' '), 240), v_actual;
    end if;
  else
    v_new := replace(v_def, a_constant, r_constant);
    execute v_new;
  end if;
end $do$;

-- 10b. order_create_checked, the wrapper the client actually calls
do $do$
declare v_def text; v_new text; a_constant text; r_constant text; v_args text; v_actual text;
begin
  a_constant := $anc$  select coalesce(kind,'order') into v_kind from shops where slug = p_slug;
  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce(v_kind,'order') <> 'order' then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce(v_kind,'order'));
  end if;$anc$;
  r_constant := $rep$  select coalesce(kind,'order') into v_kind from shops where slug = p_slug;
  /* كل صنف بيحل لسلوكه هو، مش لسلوك المحل: نفس حكم order_create بالظبط */
  if public.items_refuse(p_slug, p_items, 'order') then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce(v_kind,'order'));
  end if;$rep$;
  select pg_get_functiondef(p.oid), pg_get_function_arguments(p.oid) into v_def, v_args
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.proname='order_create_checked';
  if v_def is null then
    raise exception E'shop-action stopped: public.order_create_checked was not found in this database with the expected argument count.\n  looked for: public.order_create_checked\n  nothing was applied. Send this message back as it is.';
  end if;
  if position(a_constant in v_def) = 0 then
    if position('items_refuse' in v_def) > 0 then raise notice 'shop-action: public.order_create_checked is already item-guarded; skipping';
    else
    if position('wrong_kind' in v_def) = 0 then
      v_actual := E'  what the deployed body says:\n    the body contains no ''wrong_kind'' at all — this function is shaped differently from every variant we know.\n';
    else
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%wrong_kind%', '%kind%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
    end if;
      raise exception E'shop-action stopped: public.order_create_checked was not patched because its guard anchor is not in the deployed body.\n  function: public.order_create_checked(%)\n  expected anchor: %\n%  nothing was applied. Send this message back as it is.',
        v_args, left(replace(a_constant, E'\n', ' '), 240), v_actual;
    end if;
  else
    v_new := replace(v_def, a_constant, r_constant);
    execute v_new;
  end if;
end $do$;

-- 10c. booking_create, one service
do $do$
declare v_def text; v_new text; a_constant text; r_constant text; v_args text; v_actual text;
begin
  a_constant := $anc$  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce((select kind from shops where slug = p_slug),'order') <> 'booking' then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce((select kind from shops where slug = p_slug),'order'));
  end if;$anc$;
  r_constant := $rep$  /* الخدمة نفسها لازم تكون حجز: صنف طلب أو إيجار جوه موعد مرفوض */
  if public.items_refuse(p_slug, jsonb_build_array(jsonb_build_object('id', p_service)), 'booking') then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce((select kind from shops where slug = p_slug),'order'));
  end if;$rep$;
  select pg_get_functiondef(p.oid), pg_get_function_arguments(p.oid) into v_def, v_args
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.proname='booking_create';
  if v_def is null then
    raise exception E'shop-action stopped: public.booking_create was not found in this database with the expected argument count.\n  looked for: public.booking_create\n  nothing was applied. Send this message back as it is.';
  end if;
  if position(a_constant in v_def) = 0 then
    if position('items_refuse' in v_def) > 0 then raise notice 'shop-action: public.booking_create is already item-guarded; skipping';
    else
    if position('wrong_kind' in v_def) = 0 then
      v_actual := E'  what the deployed body says:\n    the body contains no ''wrong_kind'' at all — this function is shaped differently from every variant we know.\n';
    else
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%wrong_kind%', '%kind%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
    end if;
      raise exception E'shop-action stopped: public.booking_create was not patched because its guard anchor is not in the deployed body.\n  function: public.booking_create(%)\n  expected anchor: %\n%  nothing was applied. Send this message back as it is.',
        v_args, left(replace(a_constant, E'\n', ' '), 240), v_actual;
    end if;
  else
    v_new := replace(v_def, a_constant, r_constant);
    execute v_new;
  end if;
end $do$;

-- 10d. booking_create_multi, the one the storefront calls
do $do$
declare v_def text; v_new text; a_constant text; r_constant text; v_args text; v_actual text;
begin
  a_constant := $anc$  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce((select kind from shops where slug = p_slug),'order') <> 'booking' then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce((select kind from shops where slug = p_slug),'order'));
  end if;$anc$;
  r_constant := $rep$  /* كل خدمة في الحجز لازم تكون حجز */
  if public.items_refuse(p_slug, p_services, 'booking') then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce((select kind from shops where slug = p_slug),'order'));
  end if;$rep$;
  select pg_get_functiondef(p.oid), pg_get_function_arguments(p.oid) into v_def, v_args
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
   where n.nspname='public' and p.proname='booking_create_multi';
  if v_def is null then
    raise exception E'shop-action stopped: public.booking_create_multi was not found in this database with the expected argument count.\n  looked for: public.booking_create_multi\n  nothing was applied. Send this message back as it is.';
  end if;
  if position(a_constant in v_def) = 0 then
    if position('items_refuse' in v_def) > 0 then raise notice 'shop-action: public.booking_create_multi is already item-guarded; skipping';
    else
    if position('wrong_kind' in v_def) = 0 then
      v_actual := E'  what the deployed body says:\n    the body contains no ''wrong_kind'' at all — this function is shaped differently from every variant we know.\n';
    else
      select string_agg(format('    %s| %s', t.ln, left(btrim(t.l), 200)), E'\n' order by t.ln) into v_actual
        from (select ln, l from (select row_number() over () as ln, u.l as l
                                 from unnest(string_to_array(v_def, E'\n')) as u(l)) z
               where l ilike any (array['%wrong_kind%', '%kind%']) limit 40) t;
      v_actual := E'  what the deployed body says:\n' || coalesce(v_actual, '    (no line in the body mentions it)') || E'\n';
    end if;
      raise exception E'shop-action stopped: public.booking_create_multi was not patched because its guard anchor is not in the deployed body.\n  function: public.booking_create_multi(%)\n  expected anchor: %\n%  nothing was applied. Send this message back as it is.',
        v_args, left(replace(a_constant, E'\n', ' '), 240), v_actual;
    end if;
  else
    v_new := replace(v_def, a_constant, r_constant);
    execute v_new;
  end if;
end $do$;

-- 10e. rental_book is NOT rewritten. Rentals stay whole-shop and keep guarding on the shop kind,
--     for the reason written above product_action_set.

notify pgrst, 'reload schema';

commit;

-- ---------------------------------------------------------------------------
-- VERIFICATION (run after the migration, and again after each manual patch above)
-- ---------------------------------------------------------------------------
-- 1. nothing changed for shops with no explicit action
--    select count(*) from shops where action is null and kind is distinct from public.shop_kind(template);   -- 0
-- 2. the shops whose readers disagree until 7b is patched: the template kind no longer matches
--    the stored kind only where an owner chose otherwise, so any row here is a shop that must
--    be checked in the storefront
--    select slug, template, action, kind, public.shop_kind(template) as template_kind
--      from shops where kind is distinct from public.shop_kind(template);
-- 3. the storefront payload carries both
--    select public.shop_public((select slug from shops limit 1))->'shop'->>'kind'   as kind,
--           public.shop_public((select slug from shops limit 1))->'shop'->>'action' as action;
