-- ReadySites console v7 (26 Dec 2026): the shop's link (handle) — one place that decides
-- whether a name is free, a reserved-word table instead of hardcoded lists, and alternatives
-- that are verified free at the moment they are shown.
-- Reversal: db/platform-console-v7-rollback.sql
begin;

/* ---------- الأسماء المحجوزة: مسارات الموقع نفسه + كلمات ممنوعة ---------- */
create table if not exists public.shop_reserved_links (
  word text primary key,
  note text not null default ''
);
alter table public.shop_reserved_links enable row level security;
revoke all on public.shop_reserved_links from public, anon, authenticated;

insert into public.shop_reserved_links(word, note) values
  ('s','مسار صفحات المحلات'), ('p','صفحة العرض العامة'), ('api',''), ('site',''),
  ('dashboard','لوحة صاحب المحل'), ('platform','لوحة الإدارة'), ('admin',''), ('app',''),
  ('index',''), ('login',''), ('signup',''), ('register',''), ('join',''), ('renew',''),
  ('shop',''), ('shops',''), ('order',''), ('orders',''), ('booking',''), ('bookings',''),
  ('card',''), ('begin',''), ('build',''), ('contact',''), ('checkout',''), ('pay',''),
  ('robots',''), ('sitemap',''), ('functions',''), ('assets',''), ('img',''), ('fonts',''),
  ('scripts',''), ('db',''), ('docs',''), ('lab',''), ('labs',''), ('vendor',''), ('ci',''),
  ('provisioning',''), ('file-dashboard',''), ('static',''), ('cdn',''), ('files',''),
  ('download',''), ('help',''), ('support',''), ('status',''), ('www',''), ('mail',''), ('blog','')
on conflict (word) do nothing;

/* ---------- حالة اللينك: free / taken / retired / alias / reserved / format ---------- */
create or replace function public.shop_link_state(p_handle text, p_exclude_slug text default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_h text := left(public.shop_slugify(p_handle), 40);
begin
  if coalesce(trim(v_h),'') = '' or length(v_h) < 3 then
    return jsonb_build_object('handle', coalesce(v_h,''), 'state', 'format');
  end if;
  if exists (select 1 from public.shop_reserved_links where word = v_h) then
    return jsonb_build_object('handle', v_h, 'state', 'reserved');
  end if;
  if exists (select 1 from public.shops
             where (lower(coalesce(handle,'')) = v_h or lower(slug) = v_h)
               and (p_exclude_slug is null or slug <> p_exclude_slug)) then
    return jsonb_build_object('handle', v_h, 'state', 'taken');
  end if;
  if exists (select 1 from public.retired_shop_links where alias = v_h) then
    return jsonb_build_object('handle', v_h, 'state', 'retired');
  end if;
  if exists (select 1 from public.shop_identifiers where ident = v_h) then
    return jsonb_build_object('handle', v_h, 'state', 'alias');
  end if;
  return jsonb_build_object('handle', v_h, 'state', 'free');
end $f$;
revoke all on function public.shop_link_state(text, text) from public, anon;
grant execute on function public.shop_link_state(text, text) to authenticated;

/* ---------- بدائل متحققة وقت العرض ---------- */
create or replace function public.shop_handle_suggest(p_handle text, p_take integer default 4)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_base text := left(nullif(public.shop_slugify(p_handle),''), 28);
        v_out text[] := '{}'::text[]; v_try text; v_seen text[] := '{}'::text[]; i integer := 2;
        v_take integer := greatest(1, least(6, coalesce(p_take,4)));
begin
  if v_base is null or length(v_base) < 3 then v_base := 'shop'; end if;
  v_seen := v_seen || v_base;
  for v_try in select unnest(array[
        v_base || '-2', v_base || '-3', v_base || '-eg', 'get-' || v_base,
        v_base || '-shop', v_base || '-online', v_base || '-misr'])
  loop
    exit when array_length(v_out,1) >= v_take;
    continue when v_try = any (v_seen);
    v_seen := v_seen || v_try;
    if (public.shop_link_state(v_try)->>'state') = 'free' then v_out := v_out || v_try; end if;
  end loop;
  while coalesce(array_length(v_out,1),0) < v_take and i < 40 loop
    v_try := v_base || '-' || i::text;
    i := i + 1;
    continue when v_try = any (v_seen);
    v_seen := v_seen || v_try;
    if (public.shop_link_state(v_try)->>'state') = 'free' then v_out := v_out || v_try; end if;
  end loop;
  return to_jsonb(coalesce(v_out, '{}'::text[]));
end $f$;
revoke all on function public.shop_handle_suggest(text, integer) from public, anon;
grant execute on function public.shop_handle_suggest(text, integer) to authenticated;

/* ---------- الشاشة بتسأل هنا قبل ما تحفظ ---------- */
create or replace function public.console_handle_check(p_handle text, p_exclude_slug text default null)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare st jsonb;
begin
  if not public.platform_can('create_shops') and not public.platform_can('edit_shops') then
    return jsonb_build_object('ok', false, 'error', 'auth');
  end if;
  st := public.shop_link_state(p_handle, p_exclude_slug);
  return jsonb_build_object('ok', true,
    'handle', st->>'handle', 'state', st->>'state',
    'free', (st->>'state') = 'free',
    'url', '/s/' || (st->>'handle'),
    'suggestions', case when (st->>'state') = 'free' then '[]'::jsonb
                        else public.shop_handle_suggest(p_handle, 4) end);
end $f$;
revoke all on function public.console_handle_check(text, text) from public, anon;
grant execute on function public.console_handle_check(text, text) to authenticated;

/* ---------- شبكة أمان: أي كتابة على shops بتعدّي من نفس القايمة ---------- */
create or replace function public.shops_link_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $f$
begin
  if new.handle is not null and (tg_op = 'INSERT' or new.handle is distinct from old.handle) then
    if exists (select 1 from public.shop_reserved_links where word = lower(new.handle)) then
      raise exception 'handle_reserved' using errcode = '23505';
    end if;
  end if;
  return new;
end $f$;
drop trigger if exists shops_link_guard on public.shops;
create trigger shops_link_guard before insert or update of handle on public.shops
for each row execute function public.shops_link_guard();

/* ---------- إنشاء المحل من الداشبورد: الاسم بقى إجباري ---------- */
do $$ begin
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname = 'console_shop_create'
               and pg_get_function_identity_arguments(p.oid) = 'p jsonb') then
    execute 'alter function public.console_shop_create(jsonb) rename to console_shop_create_v1';
  end if;
end $$;

create or replace function public.console_shop_create(p jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare st jsonb;
begin
  if not public.platform_can('create_shops') then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  if coalesce(trim(p->>'handle'),'') = '' then
    return jsonb_build_object('ok', false, 'error', 'handle_required');
  end if;
  st := public.shop_link_state(p->>'handle');
  if (st->>'state') <> 'free' then
    return jsonb_build_object('ok', false, 'error', 'handle_' || (st->>'state'),
      'handle', st->>'handle', 'suggestions', public.shop_handle_suggest(p->>'handle', 4));
  end if;
  return public.console_shop_create_v1(p);
end $f$;
revoke all on function public.console_shop_create(jsonb) from public, anon;
grant execute on function public.console_shop_create(jsonb) to authenticated;

/* ---------- مسار صاحب المحل: بياخد الاسم اختياريًا، ولو جه بيتحقق منه ---------- */
do $$ begin
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname = 'shop_create'
               and pg_get_function_identity_arguments(p.oid) = 'p_template text, p_name text, p_theme jsonb, p_action text') then
    execute 'alter function public.shop_create(text, text, jsonb, text) rename to shop_create_v1';
  end if;
end $$;

create or replace function public.shop_create(p_template text, p_name text, p_theme jsonb,
                                              p_action text default null, p_handle text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_h text; st jsonb; r jsonb;
begin
  v_h := nullif(public.shop_slugify(p_handle), '');
  if v_h is not null then
    st := public.shop_link_state(v_h);
    if (st->>'state') <> 'free' then
      return jsonb_build_object('ok', false, 'error', 'handle_' || (st->>'state'),
        'handle', v_h, 'suggestions', public.shop_handle_suggest(v_h, 4));
    end if;
  end if;
  r := public.shop_create_v1(p_template, p_name, p_theme, p_action);
  if v_h is not null and coalesce(r->>'slug','') <> '' and coalesce((r->>'existing')::boolean, false) = false then
    update public.shops set handle = v_h where slug = r->>'slug';
    r := r || jsonb_build_object('handle', v_h);
  end if;
  return r;
end $f$;
revoke all on function public.shop_create(text, text, jsonb, text, text) from public, anon;
grant execute on function public.shop_create(text, text, jsonb, text, text) to authenticated;

/* ---------- setter الهاندل من ناحية صاحب المحل: نفس القايمة ---------- */
create or replace function public.shop_handle_set(p_slug text, p_handle text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_uid uuid := auth.uid(); st jsonb;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  if not exists (select 1 from shops where slug = p_slug and owner_user = v_uid) then
    return jsonb_build_object('ok', false, 'error', 'auth');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('shop-link-allocation', 0));
  if exists (select from shops where slug = p_slug and (retired_at is not null or erase_pending)) then
    return jsonb_build_object('ok', false, 'error', 'closed');
  end if;
  st := public.shop_link_state(p_handle, p_slug);
  if (st->>'state') <> 'free' then
    return jsonb_build_object('ok', false, 'error', st->>'state',
      'suggestions', public.shop_handle_suggest(p_handle, 4));
  end if;
  update shops set handle = st->>'handle', updated_at = now() where slug = p_slug;
  return jsonb_build_object('ok', true, 'handle', st->>'handle');
end $f$;
revoke all on function public.shop_handle_set(text, text) from public, anon;
grant execute on function public.shop_handle_set(text, text) to authenticated;

commit;
