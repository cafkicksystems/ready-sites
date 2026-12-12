-- شروط المحل في ثلاث سطور (2026-12-12): «بيوصل امتى»، «إزاي تطلب ترجّع أو تلغي»،
-- «المدة لكل واحدة». قبل كده الصفحة كانت بتقول «الشروط بتتفق مع المحل» — كلام مفيش فيه رقم.
--
-- كله additive: عمود جديد بـ default فاضي، ودالة قراءة عامة، ودالة defaults بتتقرا معاه
-- فالخانة عمرها ما تطلع فاضية لصاحب المحل.

alter table shops add column if not exists policy jsonb not null default '{}'::jsonb;

-- أرقام البداية لكل نشاط: صاحب المحل بيعدّلها، وهي أرقامه مش أرقامنا بعد كده
create or replace function public.policy_defaults(p_template text) returns jsonb
language sql immutable as $f$
  select jsonb_build_object(
    'delivery_min', case p_template
      when 'cafe' then 45 when 'restaurant' then 45 when 'bakery' then 60
      when 'shop' then 60 when 'pharmacy' then 120 when 'flowers' then 180
      when 'clothes' then 2880 when 'elec' then 2880 else 120 end,
    'return_days', case p_template
      when 'clothes' then 14 when 'elec' then 14 when 'shop' then 3
      when 'cafe' then 0 when 'restaurant' then 0 when 'bakery' then 0 else 3 end,
    'cancel_hours', case p_template
      when 'cafe' then 1 when 'restaurant' then 1 when 'bakery' then 2 else 2 end
  )
$f$;

create or replace function public.shop_policy_get(p_slug text) returns jsonb
language sql stable security definer set search_path to 'public' as $f$
  select public.policy_defaults(coalesce(s.template,'')) || coalesce(s.policy,'{}'::jsonb)
  from shops s where s.slug = p_slug or s.handle = p_slug limit 1
$f$;
grant execute on function public.shop_policy_get(text) to anon, authenticated;

-- الحفظ: دالة لوحدها بدل ما نلمس shop_save (اللي بيحفظ بالاسم من قايمة أعمدة).
-- الأرقام بتتحقق هنا: أرقام صحيحة موجبة بس، وبحد أقصى معقول عشان ما يتكتبش 999999 يوم استرجاع.
create or replace function public.shop_policy_set(p_slug text, p_policy jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare
  v_min int; v_ret int; v_can int;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  if not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok', false, 'error', 'auth');
  end if;
  v_min := least(greatest(coalesce((p_policy->>'delivery_min')::int, 120), 0), 10080);
  v_ret := least(greatest(coalesce((p_policy->>'return_days')::int, 3), 0), 365);
  v_can := least(greatest(coalesce((p_policy->>'cancel_hours')::int, 2), 0), 720);
  update shops set policy = jsonb_build_object('delivery_min', v_min, 'return_days', v_ret, 'cancel_hours', v_can)
   where slug = p_slug;
  return jsonb_build_object('ok', true, 'policy', jsonb_build_object('delivery_min', v_min, 'return_days', v_ret, 'cancel_hours', v_can));
end $f$;
grant execute on function public.shop_policy_set(text, jsonb) to authenticated;
