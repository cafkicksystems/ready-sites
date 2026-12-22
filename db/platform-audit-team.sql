/* سجل الشراكة لفريق الشراكة: نفس الأحداث، من غير الأرقام المالية.
   platform_audit_page بيرجّع detail كامل — وفيه للمدفوعات المرجع والفلوس والملاحظات،
   وللخطة السعر القديم والجديد. الفريق محتاج يعرف إيه اللي حصل ومين عمله، مش
   يحسب فلوس حد. عشان كده الدالة دي بترجّع نفس الصفوف بقايمة حقول مسموحة بس،
   وبتقول إن فيه حاجة اتشالت بدل ما تسكت.

   المسموح: days, from, to, manual, kind, field, expires_at, period_days
   الممنوع: ref, amount, price, price_from, price_to, note, id, وأي مفتاح تاني.
   المشرفين ليهم platform_audit_page زي ما هي بالتفاصيل الكاملة. */
begin;

create or replace function public.platform_audit_team(p_limit integer default 300)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_rows jsonb;
begin
  if not (public.is_platform_admin() or public.is_platform_team()) then
    return jsonb_build_object('ok', false, 'error', 'auth');
  end if;
  with page as (
    select * from public.platform_audit
     order by id desc
     limit greatest(1, least(1000, coalesce(p_limit, 300)))
  ), shaped as (
    select a.at, a.by_email as by, a.display_name as name, a.action, a.shop_slug,
           coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(a.detail) e
                      where e.key in ('days','from','to','manual','kind','field','expires_at','period_days')), '{}'::jsonb) as detail,
           exists (select 1 from jsonb_each(a.detail) e
                    where e.key not in ('days','from','to','manual','kind','field','expires_at','period_days')) as money_hidden
      from page a
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'at', at, 'by', by, 'name', name, 'action', action, 'shop_slug', shop_slug,
           'detail', detail, 'money_hidden', money_hidden) order by at desc), '[]'::jsonb)
    into v_rows from shaped;
  return jsonb_build_object('ok', true, 'rows', v_rows);
end $f$;
revoke all on function public.platform_audit_team(integer) from public, anon;
grant execute on function public.platform_audit_team(integer) to authenticated;

commit;

/* القارئ القديم (platform_audit_page) لسه حي ومسموح لفريق الشراكة، وكان بيرجّع
   detail كامل — يعني عضو الفريق يقدر ينادي الدالة على طول ويشوف المرجع والمبلغ
   والملاحظة، حتى لو الشاشة بتاعته منزوعة. التنزيه لازم يكون في السيرفر مش في
   الصفحة: المشرف بياخد التفاصيل الكاملة زي ما هي، والفريق بياخد نفس القايمة
   المسموحة، وغيرهم بيترفض. */
begin;

create or replace function public.platform_audit_page(p_limit integer default 300)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_admin boolean := public.is_platform_admin();
begin
  if not (public.is_platform_admin() or public.is_platform_team()) then
    return jsonb_build_object('ok', false, 'error', 'auth');
  end if;
  return jsonb_build_object('ok', true,
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object(
        'at', a.at, 'by', a.by_email, 'name', coalesce(a.display_name, ''),
        'action', a.action, 'shop_slug', a.shop_slug,
        'detail', case when v_admin then a.detail else
          coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(a.detail) e
                     where e.key in ('days','from','to','manual','kind','field','expires_at','period_days')), '{}'::jsonb)
        end,
        'money_hidden', case when v_admin then false else
          exists (select 1 from jsonb_each(a.detail) e
                   where e.key not in ('days','from','to','manual','kind','field','expires_at','period_days'))
        end) order by a.id desc)
      from (select * from public.platform_audit order by id desc limit greatest(1, least(1000, coalesce(p_limit, 300)))) a), '[]'::jsonb));
end $function$;
revoke all on function public.platform_audit_page(integer) from public, anon;
grant execute on function public.platform_audit_page(integer) to authenticated;

commit;
