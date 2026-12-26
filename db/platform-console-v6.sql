-- ReadySites console v6 (26 Dec 2026): Phase 1 of the owner's spec — the change log.
-- Append-only. Every administrative write goes through platform_audit_log(), which now also
-- writes here with the actor's user id, the target, before/after and the request ip.
-- Reversal: db/platform-console-v6-rollback.sql
begin;

create table if not exists public.platform_log (
  id bigserial primary key,
  actor_user_id uuid,
  actor_email text not null default '',
  action text not null,
  target_type text not null default '',
  target_id text not null default '',
  before jsonb,
  after jsonb,
  reason text not null default '',
  ip text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists platform_log_created on public.platform_log (created_at desc);
create index if not exists platform_log_actor on public.platform_log (lower(actor_email));
create index if not exists platform_log_target on public.platform_log (target_type, target_id);
alter table public.platform_log enable row level security;
revoke all on public.platform_log from public, anon, authenticated;

/* append-only: مفيش تعديل ولا حذف */
create or replace function public.platform_log_guard()
returns trigger language plpgsql as $f$
begin
  raise exception 'platform_log is append-only' using errcode = '42501';
end $f$;
drop trigger if exists platform_log_no_update on public.platform_log;
create trigger platform_log_no_update before update or delete on public.platform_log
  for each row execute function public.platform_log_guard();

/* نوع الهدف من اسم العملية، عشان كل الدوال الموجودة تتسجل من غير ما تتعدل واحدة واحدة */
create or replace function public.platform_log_type(p_action text)
returns text language sql immutable as $f$
  select case
    when p_action like 'payment%' then 'payment'
    when p_action like 'shop%' then 'shop'
    when p_action like 'plan%' then 'plan'
    when p_action like 'person%' then 'team'
    when p_action like 'followup%' then 'shop'
    when p_action like 'retention%' then 'shop'
    else 'other' end
$f$;

/* نفس توقيع الدالة القديمة بالظبط، فكل الدوال اللي بتناديها بتتسجل هنا لوحدها */
create or replace function public.platform_audit_log(p_action text, p_slug text, p_detail jsonb DEFAULT '{}'::jsonb)
returns void language plpgsql security definer set search_path to 'public' as $f$
declare v_email text := lower(coalesce(auth.jwt()->>'email','')); v_name text := '';
        v_ip text := ''; v_before jsonb := null; v_after jsonb := coalesce(p_detail,'{}'::jsonb);
begin
  select coalesce(display_name,'') into v_name from public.platform_admins where lower(email) = v_email;
  if coalesce(v_name,'') = '' then
    select coalesce(display_name,'') into v_name from public.platform_team where lower(email) = v_email;
  end if;
  begin
    v_ip := coalesce(split_part(coalesce(current_setting('request.headers', true)::json->>'x-forwarded-for',''), ',', 1), '');
  exception when others then v_ip := '';
  end;

  if coalesce(p_detail,'{}'::jsonb) ? 'price_from' then
    v_before := jsonb_build_object('price', p_detail->'price_from', 'days', p_detail->'days_from');
    v_after := jsonb_build_object('price', p_detail->'price_to', 'days', p_detail->'days_to');
  elsif jsonb_typeof(coalesce(p_detail,'{}'::jsonb)->'handle') = 'array' then
    v_before := jsonb_build_object('handle', p_detail->'handle'->>0);
    v_after := jsonb_build_object('handle', p_detail->'handle'->>1);
  elsif jsonb_typeof(coalesce(p_detail,'{}'::jsonb)->'name') = 'array' then
    v_before := jsonb_build_object('name', p_detail->'name'->>0);
    v_after := jsonb_build_object('name', p_detail->'name'->>1);
  end if;

  insert into public.platform_audit(at, by_email, display_name, action, shop_slug, detail)
  values (now(), v_email, coalesce(v_name,''), left(coalesce(p_action,''),60), p_slug, coalesce(p_detail,'{}'::jsonb));

  insert into public.platform_log(actor_user_id, actor_email, action, target_type, target_id, before, after, reason, ip)
  values (auth.uid(), v_email, left(coalesce(p_action,''),60), public.platform_log_type(coalesce(p_action,'')),
          coalesce(p_slug,''), v_before, v_after, left(coalesce(p_detail->>'note',''),300), v_ip);
end $f$;

/* التاريخ القديم بيتنقل مرة واحدة عشان السجل ما يبدأش من الصفر */
insert into public.platform_log(actor_email, action, target_type, target_id, after, created_at)
select a.by_email, a.action, public.platform_log_type(a.action), coalesce(a.shop_slug,''), a.detail, a.at
from public.platform_audit a
where not exists (select 1 from public.platform_log l where l.created_at = a.at and l.action = a.action
                    and l.target_id = coalesce(a.shop_slug,''));

create or replace function public.console_log(p_actor text default '', p_action text default '',
                                              p_target text default '', p_from date default null,
                                              p_to date default null, p_limit integer default 100,
                                              p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare v_lim int := greatest(1, least(300, coalesce(p_limit,100)));
        v_off int := greatest(0, coalesce(p_offset,0));
begin
  if not public.platform_can('view_audit') then return jsonb_build_object('ok',false,'error','auth'); end if;
  return (
    with f as (
      select * from public.platform_log l
      where (coalesce(trim(p_actor),'') = '' or lower(l.actor_email) like '%'||lower(trim(p_actor))||'%')
        and (coalesce(trim(p_action),'') = '' or l.action = trim(p_action))
        and (coalesce(trim(p_target),'') = '' or l.target_id like '%'||trim(p_target)||'%')
        and (p_from is null or l.created_at >= p_from::timestamptz)
        and (p_to is null or l.created_at < (p_to::timestamptz + interval '1 day'))
    )
    select jsonb_build_object('ok', true,
      'total', (select count(*) from f),
      'actions', coalesce((select jsonb_agg(distinct action order by action) from f), '[]'::jsonb),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'at', x.created_at,
          'actor', x.actor_email, 'action', x.action, 'type', x.target_type, 'target', x.target_id,
          'before', x.before, 'after', x.after, 'reason', x.reason, 'ip', x.ip) order by x.created_at desc)
        from (select * from f order by created_at desc limit v_lim offset v_off) x), '[]'::jsonb)));
end $f$;
revoke all on function public.console_log(text, text, text, date, date, integer, integer) from public, anon;
grant execute on function public.console_log(text, text, text, date, date, integer, integer) to authenticated;

/* إعدادات المنصة: القيم اللي لازم تتغير من الداشبورد من غير deploy */
create table if not exists public.platform_settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by text not null default ''
);
alter table public.platform_settings enable row level security;
revoke all on public.platform_settings from public, anon, authenticated;

create or replace function public.console_settings_get()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
begin
  if not public.platform_can('settings') then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok', true,
    'values', coalesce((select jsonb_object_agg(key, value) from public.platform_settings), '{}'::jsonb));
end $f$;
revoke all on function public.console_settings_get() from public, anon;
grant execute on function public.console_settings_get() to authenticated;

create or replace function public.console_settings_set(p_key text, p_value jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_old jsonb; v_ip text := '';
begin
  if not public.platform_can('settings') then return jsonb_build_object('ok',false,'error','auth'); end if;
  if coalesce(trim(p_key),'') = '' then return jsonb_build_object('ok',false,'error','key'); end if;
  begin
    v_ip := coalesce(split_part(coalesce(current_setting('request.headers', true)::json->>'x-forwarded-for',''), ',', 1), '');
  exception when others then v_ip := '';
  end;
  select value into v_old from public.platform_settings where key = trim(p_key);
  insert into public.platform_settings(key, value, updated_at, updated_by)
  values (trim(p_key), coalesce(p_value,'{}'::jsonb), now(), lower(coalesce(auth.jwt()->>'email','')))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = excluded.updated_by;
  insert into public.platform_log(actor_user_id, actor_email, action, target_type, target_id, before, after, ip)
  values (auth.uid(), lower(coalesce(auth.jwt()->>'email','')), 'settings_set', 'settings', trim(p_key),
          v_old, coalesce(p_value,'{}'::jsonb), v_ip);
  return jsonb_build_object('ok', true);
end $f$;
revoke all on function public.console_settings_set(text, jsonb) from public, anon;
grant execute on function public.console_settings_set(text, jsonb) to authenticated;

/* القيمة الافتراضية للجلسة: ٦٠ دقيقة خمول. الرقم ده بيتغير من الإعدادات */
insert into public.platform_settings(key, value)
values ('session_idle_minutes', '{"value":60}'::jsonb)
on conflict (key) do nothing;

commit;
