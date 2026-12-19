/* shop-table-count: عدد الترابيزات إعداد عند صاحب المحل، مش رقم في لينك.
   صاحب المحل هو اللي يعرف محله فيه كام ترابيزة، والكروت بتتطبع بالعدد ده. */

alter table public.shops add column if not exists table_count integer;

do $c$ begin
  if not exists (select 1 from pg_constraint where conname = 'shops_table_count_chk') then
    alter table public.shops add constraint shops_table_count_chk check (table_count is null or (table_count between 1 and 60));
  end if;
end $c$;

/* القراءة عامة: صفحة الكروت بتفتح من غير تسجيل دخول */
create or replace function public.shop_tables_get(p_slug text)
 returns integer
 language sql
 security definer
 set search_path to 'public'
as $fn$
  select least(60, greatest(1, coalesce(s.table_count, 12)))
    from public.shops s
   where s.slug = p_slug or lower(s.handle) = lower(p_slug)
   limit 1
$fn$;
grant execute on function public.shop_tables_get(text) to anon, authenticated;

create or replace function public.shop_table_count_set(p_slug text, p_count integer)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $fn$
declare s shops; v int;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s.slug is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  v := least(60, greatest(1, coalesce(p_count, 12)));
  update shops set table_count = v where slug = s.slug;
  return jsonb_build_object('ok',true,'table_count',v);
end $fn$;
revoke execute on function public.shop_table_count_set(text, integer) from anon;
revoke execute on function public.shop_table_count_set(text, integer) from public;
grant execute on function public.shop_table_count_set(text, integer) to authenticated;

notify pgrst, 'reload schema';
