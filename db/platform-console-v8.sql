-- ReadySites console v8 (26 Dec 2026): the shop's logo.
-- The logo is a file in the public shop-images bucket under logo/<slug>/. SVG is allowed there,
-- but only after it goes through /api/shop-logo, which strips scripts, event handlers and
-- external references and refuses anything it cannot clean. The console shows it as an <img>,
-- never inline.
-- Reversal: db/platform-console-v8-rollback.sql
begin;

alter table public.shops add column if not exists logo_path text;
alter table public.shops add column if not exists logo_at timestamptz;

/* الدومينات المسموحة للوجو لو حد حط رابط خارجي بدل ما يرفع ملف.
   القايمة في الإعدادات (platform_settings) مش في الكود. */
insert into public.platform_settings(key, value)
values ('logo_domains', '{"value":[]}'::jsonb)
on conflict (key) do nothing;
insert into public.platform_settings(key, value)
values ('logo_max_kb', '{"value":512}'::jsonb)
on conflict (key) do nothing;

/* قايمة الدومينات: إدارة من الإعدادات، وكل تغيير بيتسجل */
create or replace function public.console_logo_domain(p_domain text, p_add boolean default true)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_d text := lower(trim(coalesce(p_domain,'')));
        v_old jsonb; v_list jsonb; v_arr text[];
begin
  if not public.platform_can('settings') then return jsonb_build_object('ok',false,'error','auth'); end if;
  v_d := regexp_replace(v_d, '^https?://', '');
  v_d := split_part(v_d, '/', 1);
  if v_d !~ '^[a-z0-9.-]+\.[a-z]{2,}$' then return jsonb_build_object('ok',false,'error','domain'); end if;
  select value into v_old from public.platform_settings where key = 'logo_domains';
  select coalesce(array_agg(x), '{}'::text[]) into v_arr
    from jsonb_array_elements_text(coalesce(v_old->'value','[]'::jsonb)) x;
  if p_add then
    if v_d = any (v_arr) then return jsonb_build_object('ok', true, 'value', to_jsonb(v_arr)); end if;
    v_arr := v_arr || v_d;
  else
    v_arr := array_remove(v_arr, v_d);
  end if;
  v_list := jsonb_build_object('value', to_jsonb(v_arr));
  insert into public.platform_settings(key, value, updated_at, updated_by)
  values ('logo_domains', v_list, now(), lower(coalesce(auth.jwt()->>'email','')))
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = excluded.updated_by;
  insert into public.platform_log(actor_user_id, actor_email, action, target_type, target_id, before, after)
  values (auth.uid(), lower(coalesce(auth.jwt()->>'email','')),
          case when p_add then 'logo_domain_add' else 'logo_domain_remove' end,
          'settings', 'logo_domains', v_old, v_list);
  return jsonb_build_object('ok', true, 'value', to_jsonb(v_arr));
end $f$;
revoke all on function public.console_logo_domain(text, boolean) from public, anon;
grant execute on function public.console_logo_domain(text, boolean) to authenticated;

/* اللوجو: بيتحفظ كمسار في التخزين، والمسار لازم يبقى جوه مجلد المحل */
create or replace function public.shop_logo_set(p_slug text, p_path text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare s public.shops; v_uid uuid := auth.uid(); v_p text := trim(coalesce(p_path,''));
begin
  select * into s from public.shops where slug = p_slug for update;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  if not (public.platform_can('edit_shops') or (v_uid is not null and s.owner_user = v_uid)) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  if v_p <> '' and v_p !~ ('^logo/' || s.slug || '/[A-Za-z0-9._-]+$') then
    return jsonb_build_object('ok',false,'error','path');
  end if;
  update public.shops set logo_path = nullif(v_p,''), logo_at = case when v_p <> '' then now() end,
         updated_at = now() where slug = s.slug;
  perform public.platform_audit_log(case when v_p = '' then 'logo_remove' else 'logo_set' end, s.slug,
    jsonb_build_object('before', s.logo_path, 'after', nullif(v_p,'')));
  return jsonb_build_object('ok', true, 'path', nullif(v_p,''));
end $f$;
revoke all on function public.shop_logo_set(text, text) from public, anon;
grant execute on function public.shop_logo_set(text, text) to authenticated;

/* صفحة المحل في اللوحة: بترجع اللوجو مع باقي البيانات */
create or replace function public.console_shop_logo(p_slug text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
begin
  if not public.platform_can('view_shops') then return jsonb_build_object('ok',false,'error','auth'); end if;
  return (select jsonb_build_object('ok', true, 'slug', s.slug, 'path', s.logo_path, 'at', s.logo_at,
            'max_kb', coalesce((select (value->>'value')::int from public.platform_settings where key='logo_max_kb'), 512),
            'domains', coalesce((select value->'value' from public.platform_settings where key='logo_domains'), '[]'::jsonb))
          from public.shops s where s.slug = p_slug);
end $f$;
revoke all on function public.console_shop_logo(text) from public, anon;
grant execute on function public.console_shop_logo(text) to authenticated;
/* اللوجو ممكن يبقى SVG، فالـbucket بيسمح بيه — والملف مايوصلش له غير من /api/shop-logo بعد التنظيف */
update storage.buckets
   set allowed_mime_types = array['image/jpeg','image/png','image/webp','image/svg+xml']
 where id = 'shop-images';

commit;
