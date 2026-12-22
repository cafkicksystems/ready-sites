/* القارئ التالت (platform_audit_recent): كان فاضل من غير تنزيه.
   platform_audit_page وplatform_audit_team بيشيلوا الأرقام المالية من الفريق،
   لكن platform_audit_recent كان بيرجّع detail كامل — والصفحة نفسها بتقع عليه
   لما page يفشل (platform.html). يعني عضو فريق يقدر يشوف price_from/price_to
   والمرجع والمبلغ. نفس القاعدة هنا: المشرف بياخد كل حاجة، الفريق القايمة
   المسموحة + money_hidden، وغيرهم يترفض. */
begin;

create or replace function public.platform_audit_recent(p_limit int default 200)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_admin boolean := public.is_platform_admin();
begin
  if not (public.is_platform_admin() or public.is_platform_team()) then
    return jsonb_build_object('ok', false, 'error', 'auth');
  end if;
  return jsonb_build_object('ok', true,
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object(
        'at', a.at, 'by', a.by_email, 'action', a.action, 'shop_slug', a.shop_slug,
        'detail', case when v_admin then a.detail else
          coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(a.detail) e
                     where e.key in ('days','from','to','manual','kind','field','expires_at','period_days')), '{}'::jsonb)
        end,
        'money_hidden', case when v_admin then false else
          exists (select 1 from jsonb_each(a.detail) e
                   where e.key not in ('days','from','to','manual','kind','field','expires_at','period_days'))
        end) order by a.id desc)
      from (select * from public.platform_audit order by id desc limit greatest(1, least(1000, coalesce(p_limit, 200)))) a), '[]'::jsonb));
end $f$;
revoke all on function public.platform_audit_recent(int) from public, anon;
grant execute on function public.platform_audit_recent(int) to authenticated;

commit;
