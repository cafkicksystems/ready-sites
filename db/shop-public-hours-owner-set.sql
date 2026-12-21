-- hours_owner_set في shop_public — اتطبّق على قاعدة الإنتاج 2026-12-21 13:37 (توقيت القاهرة).
--
-- ليه: صفحة المحل بتحجز من ساعات صاحب المحل بس (F-11P) وبتسأل على المفتاح ده،
-- والمفتاح مكانش بييجي من السيرفر خالص، فكل محل حجز اتعامل كأنه ما ظبطش ساعات:
-- مفيش مواعيد ورسالة «المحل لسه مظبطش مواعيد الحجز — كلمه على واتساب قبل ما تيجي».
--
-- المعنى: المحل عنده ساعات قابلة للاستخدام — صف يوم واحد على الأقل فيه وقت فتح
-- ووقت قفل، أو اليوم متعلم إنه مقفول. مصفوفة فاضية أو صفوف من غير أوقات = false،
-- فالمحل اللي مالوش ساعات خالص بيفضل false والرسالة بتظهر له زي ما هي.
begin;

create or replace function public.hours_owner_set(p_struct jsonb) returns boolean
language sql immutable as $fn$
  select coalesce(jsonb_typeof(p_struct) = 'array' and exists (
    select 1 from jsonb_array_elements(p_struct) e
     where (e->>'x') = 'true'
        or (nullif(btrim(coalesce(e->>'o','')),'') is not null
            and nullif(btrim(coalesce(e->>'c','')),'') is not null)
  ), false);
$fn$;
revoke all on function public.hours_owner_set(jsonb) from public;
grant execute on function public.hours_owner_set(jsonb) to anon, authenticated;

do $do$
declare d text;
begin
  select pg_get_functiondef(p.oid) into d
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'shop_public' and n.nspname = 'public';
  if d is null then raise exception 'shop_public not found'; end if;
  if d like '%hours_owner_set%' then return; end if;
  d := replace(d,
    '''hours_struct'',coalesce(s.hours_struct,''[]''::jsonb),',
    '''hours_struct'',coalesce(s.hours_struct,''[]''::jsonb),''hours_owner_set'',public.hours_owner_set(s.hours_struct),');
  if d not like '%hours_owner_set%' then raise exception 'shop_public payload pattern not found'; end if;
  execute d;
end $do$;

commit;

-- رجوع: نشيل المفتاح من shop_public، والدالة تقدر تفضل موجودة من غير ضرر
-- do $do$
-- declare d text;
-- begin
--   select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace n on n.oid=p.pronamespace
--    where p.proname='shop_public' and n.nspname='public';
--   d := replace(d, '''hours_owner_set'',public.hours_owner_set(s.hours_struct),', '');
--   execute d;
-- end $do$;
