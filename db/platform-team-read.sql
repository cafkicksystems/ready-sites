/* شاشة السجل: فريق الشراكة بيقرا، والإدارة بس اللي بتعمل.
   platform_whoami كان بيرجّع admin وبس، فالصفحة كانت بتقفل الباب على أي حد مش
   مشرف — يعني الفريق اللي بيقرا السجل من الدوال كان مايقدرش يوصله من الشاشة.

   اللي بيتغيّر هنا: platform_whoami بيرجّع كمان team (عضوية الفريق لللي بيسأل
   عن نفسه بس). مفيش أي صلاحية جديدة: القراءة أصلًا مفتوحة للفريق في
   platform_audit_page وplatform_audit_recent، وكل الدوال اللي بتغيّر حاجة
   بترفض غير المشرف زي ما هي. الصفحة بتفتح للفريق في وضع قراءة فقط. */
begin;

create or replace function public.platform_whoami()
returns jsonb language sql stable security definer set search_path to 'public' as $f$
  select jsonb_build_object(
    'admin', public.is_platform_admin(),
    'team',  public.is_platform_team(),
    'email', coalesce(auth.jwt() ->> 'email', ''));
$f$;
revoke all on function public.platform_whoami() from public, anon;
grant execute on function public.platform_whoami() to authenticated;

commit;
