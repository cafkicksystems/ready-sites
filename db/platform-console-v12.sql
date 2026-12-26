-- ReadySites console v12 (26 Dec 2026): the public shop payload carries the logo.
-- shop_public builds its jsonb field by field, so the logo is added by a thin wrapper around the
-- existing function instead of rewriting it: the old body is renamed and stays the source of truth,
-- and one key is added to the shop object.
begin;

do $$ begin
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
             where n.nspname = 'public' and p.proname = 'shop_public'
               and pg_get_function_identity_arguments(p.oid) = 'p_slug text') then
    execute 'alter function public.shop_public(text) rename to shop_public_v1';
  end if;
end $$;

create or replace function public.shop_public(p_slug text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $f$
declare r jsonb;
begin
  r := public.shop_public_v1(p_slug);
  if r is not null and (r ? 'shop') then
    r := jsonb_set(r, '{shop,logo}', to_jsonb(coalesce(
           (select s.logo_path from public.shops s where s.slug = public.shop_slug_of(p_slug) limit 1), '')));
  end if;
  return r;
end $f$;
revoke all on function public.shop_public(text) from public;
grant execute on function public.shop_public(text) to anon, authenticated;

commit;
