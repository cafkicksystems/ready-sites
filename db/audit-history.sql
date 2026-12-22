/* سجل الشراكة: أحداث لوحدها لكل فعل، وقراءة لفريق الشراكة مش للمشرفين بس.
   بيترحّل بعد partner-money-path.sql (لأنه بيعيد تعريف صفحة السجل والدوال اللي هنا).

   اللي كان ناقص:
   - التمديد كان بيدخل جوه صف قبول الدفع: اللي بيقرا السجل مش شايف التمديد كحدث،
     ولو حد مدّد خطة بنفسه مفيش أثر خالص.
   - تعديل الخطة (السعر والمدة والاشتراك المطلوب) مكانش بيسجّل أي حاجة.
   - القراءة كانت للمشرفين بس، وفريق الشراكة اللي بيشتغل على المحلات مكانش يقدر يقرا.

   اللي بيتغيّر هنا: كل فعل بقى له صفه، وكل صف فيه الحساب اللي عمله والاسم وقتها،
   والقراءة بقت لفريق الشراكة. أي صلاحية تانية (قبول دفع، وقف، تعديل خطة) فضلت
   للمشرفين بس — القراءة مش باب خلفي. */

begin;

/* (١) فريق الشراكة: جدول لوحده، لأنه مش نفس صلاحيات المشرف. */
create table if not exists public.platform_team (
  email text primary key,
  display_name text not null default '',
  note text,
  added_at timestamptz not null default now()
);
alter table public.platform_team enable row level security;
revoke all on public.platform_team from public, anon, authenticated;

create or replace function public.is_platform_team()
returns boolean language sql stable security definer set search_path to 'public' as $f$
  select coalesce(
    public.is_platform_admin()
    or lower(nullif(auth.jwt() ->> 'email','')) in (select lower(email) from public.platform_team),
    false);
$f$;
revoke all on function public.is_platform_team() from public, anon;
grant execute on function public.is_platform_team() to authenticated;

/* (٢) الاسم وقت الفعل: من المشرفين، وإلا من فريق الشراكة. */
create or replace function public.platform_audit_log(p_action text, p_slug text, p_detail jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare v_email text := lower(coalesce(auth.jwt()->>'email','')); v_name text := '';
begin
  select coalesce(display_name,'') into v_name from public.platform_admins where lower(email) = v_email;
  if coalesce(v_name,'') = '' then
    select coalesce(display_name,'') into v_name from public.platform_team where lower(email) = v_email;
  end if;
  insert into public.platform_audit(at, by_email, display_name, action, shop_slug, detail)
  values (now(), v_email, coalesce(v_name,''), left(coalesce(p_action,''),60), p_slug, coalesce(p_detail,'{}'::jsonb));
end $function$;
revoke all on function public.platform_audit_log(text,text,jsonb) from public, anon, authenticated;

/* (٣) التمديد: حدث لوحده، باللي كان واللي بقى. */
create or replace function public.platform_shop_grant(p_slug text, p_days int)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare s shops; v_base timestamptz; v_end timestamptz; v_days int; v_from timestamptz;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug for update;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  v_days := greatest(1, least(3650, coalesce(p_days, 30)));
  v_from := s.sub_expires_at;
  v_base := greatest(now(), coalesce(s.sub_expires_at, now()));
  v_end := v_base + (v_days || ' days')::interval;
  update shops set sub_required = true, sub_started_at = coalesce(sub_started_at, v_base),
    sub_expires_at = v_end, sub_suspended_at = null, sub_suspended_note = '', updated_at = now()
    where slug = s.slug;
  perform public.platform_audit_log('plan_extend', s.slug,
    jsonb_build_object('days', v_days, 'from', v_from, 'to', v_end, 'manual', true));
  return jsonb_build_object('ok',true,'expires_at',v_end);
end $f$;
revoke all on function public.platform_shop_grant(text,int) from public, anon;
grant execute on function public.platform_shop_grant(text,int) to authenticated;

/* (٤) تعديل الخطة: السعر والمدة، باللي كان واللي بقى. */
create or replace function public.platform_shop_price(p_slug text, p_price numeric, p_period_days int)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare s shops;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug for update;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  update shops set
    sub_price = case when coalesce(p_price,0) > 0 then p_price end,
    sub_period_days = case when coalesce(p_price,0) > 0 then greatest(1, least(3650, coalesce(p_period_days,30))) end,
    updated_at = now()
    where slug = p_slug;
  perform public.platform_audit_log('plan_edit', p_slug,
    jsonb_build_object('field','price',
      'price_from', s.sub_price, 'price_to', case when coalesce(p_price,0) > 0 then p_price end,
      'days_from', s.sub_period_days,
      'days_to', case when coalesce(p_price,0) > 0 then greatest(1, least(3650, coalesce(p_period_days,30))) end));
  return jsonb_build_object('ok',true,'price',p_price,'period_days',p_period_days);
end $f$;
revoke all on function public.platform_shop_price(text,numeric,int) from public, anon;
grant execute on function public.platform_shop_price(text,numeric,int) to authenticated;

/* (٥) الاشتراك المطلوب: نفس الحدث، حقل تاني. */
create or replace function public.platform_shop_required(p_slug text, p_required boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare s shops;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug for update;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  update shops set sub_required = coalesce(p_required,false), updated_at = now() where slug = p_slug;
  perform public.platform_audit_log('plan_edit', p_slug,
    jsonb_build_object('field','required', 'from', s.sub_required, 'to', coalesce(p_required,false)));
  return jsonb_build_object('ok',true,'required',coalesce(p_required,false));
end $f$;
revoke all on function public.platform_shop_required(text,boolean) from public, anon;
grant execute on function public.platform_shop_required(text,boolean) to authenticated;

/* (٦) قراءة السجل: فريق الشراكة والمشرفين. القراءة بس — كل أمر تغيير فضل للمشرف. */
create or replace function public.platform_audit_page(p_limit integer default 300)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
begin
  if not public.is_platform_team() then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok', true,
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'at', a.at, 'by', a.by_email, 'name', coalesce(a.display_name,''),
        'action', a.action, 'shop_slug', a.shop_slug, 'detail', a.detail) order by a.id desc)
      from (select * from platform_audit order by id desc limit greatest(1, least(1000, coalesce(p_limit,300)))) a), '[]'::jsonb));
end $function$;
revoke all on function public.platform_audit_page(integer) from public, anon;
grant execute on function public.platform_audit_page(integer) to authenticated;

create or replace function public.platform_audit_recent(p_limit int default 200)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if not public.is_platform_team() then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok', true,
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'at', a.at, 'by', a.by_email, 'action', a.action, 'shop_slug', a.shop_slug,
        'detail', a.detail) order by a.id desc)
      from (select * from platform_audit order by id desc limit greatest(1, least(1000, coalesce(p_limit,200)))) a), '[]'::jsonb));
end $f$;
revoke all on function public.platform_audit_recent(int) from public, anon;
grant execute on function public.platform_audit_recent(int) to authenticated;

commit;
