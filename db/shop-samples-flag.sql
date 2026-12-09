-- أصناف النوع القديم: علامة على المحل + بند بيظهر لحد ما تتشال (2026-12-09).
--
-- المشكلة: بعد تحويل النوع، أصناف النوع القديم بتفضل في تاب المنتجات/الخدمات (قرار مفتوح عند مازن)،
-- واللوحة كانت بتقول «محلك جاهز للعملاء ٦ من ٦» فوق أصناف مش بتاعة النوع الجديد. البوكس الأخضر مش كدب
-- في حد ذاته (بنوده: الاسم، موبايل حقيقي، العنوان، المواعيد، لينك المحل، صورة واحدة) بس القارئ بيقراه
-- «كل حاجة تمام». الحل: علامة على المحل بتتحدد وقت التحويل لما تفضل أصناف، وبتتشال أول ما ميفضلش
-- ولا صنف من الأصناف المزروعة (from_template = true)، وبند ثابت على تاب المنتجات بيقرا العلامة.
--
-- ليه علامة مخزّنة مش حساب وقت العرض: رد التحويل بيقول عدد الأصناف مرة واحدة بس، والحساب من غير
-- علامة كان هيختفي مع أول تحميل للصفحة.

rollback;
begin;

alter table public.shops add column if not exists samples_from_template text;

-- التحويل: العلامة بتتحط بالنوع القديم لما يفضل صنف مزروع
create or replace function public.shop_kind_set(p_slug text, p_template text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  s shops;
  v_tpl text := nullif(trim(coalesce(p_template,'')), '');
  v_sam int; v_own int; v_ord int; v_bk int; v_rn int; v_menu_cleared boolean := false; v_menu_set boolean := false;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s.slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;

  /* the same list app.js ships as window.TEMPLATES; scripts/ci.mjs compares the two on every push */
  if v_tpl is null or v_tpl not in ('barber','cafe','shop','clothes','elec','bakery','flowers','pharmacy','beauty','gym','dental','carwash','apt','car') then
    return jsonb_build_object('ok', false, 'error', 'template');
  end if;
  if v_tpl = s.template then
    return jsonb_build_object('ok', true, 'template', s.template, 'kind', s.kind, 'unchanged', true, 'sample_products', 0);
  end if;

  select count(*) filter (where from_template), count(*) filter (where not from_template)
    into v_sam, v_own from products where slug = p_slug;
  select count(*) into v_ord from orders where slug = p_slug;
  select count(*) into v_bk from bookings where slug = p_slug;
  select count(*) into v_rn from rental_bookings where slug = p_slug;

  if v_ord > 0 or v_bk > 0 or v_rn > 0 or v_own > 0 then
    return jsonb_build_object(
      'ok', false, 'error', 'not_empty',
      'blockers', jsonb_build_object('orders', v_ord, 'bookings', v_bk, 'rentals', v_rn,
                                     'products', v_own, 'sample_products', v_sam),
      'from_template', s.template, 'from_kind', s.kind);
  end if;

  /* the one rule (public.shop_menu_forced): a switched shop ends up in exactly the state a shop of
     that kind would have been created in, and no other state. CONFIRMED 2026-12-09: a value the old
     template forced does not travel (it was never the owner's choice), a value the owner set does. */
  v_menu_set := public.shop_menu_forced(v_tpl) and not coalesce(s.menu_only, false);
  v_menu_cleared := not public.shop_menu_forced(v_tpl) and coalesce(s.menu_only, false)
                    and (public.shop_kind(v_tpl) <> 'order' or public.shop_menu_forced(s.template));
  update shops set template = v_tpl,
                    menu_only = case
                                  when public.shop_menu_forced(v_tpl) then true
                                  when public.shop_menu_forced(s.template) then false
                                  when public.shop_kind(v_tpl) <> 'order' then false
                                  else menu_only end,
                    /* الأصناف المزروعة اللي فضلت من النوع القديم: علامة بقالبها القديم */
                    samples_from_template = case when v_sam > 0 then s.template else null end,
                    updated_at = now()
   where slug = p_slug;
  select * into s from shops where slug = p_slug;
  return jsonb_build_object('ok', true, 'template', s.template, 'kind', s.kind, 'sample_products', v_sam,
                            'menu_only', s.menu_only, 'menu_cleared', v_menu_cleared, 'menu_forced_on', v_menu_set,
                            'samples_from_template', s.samples_from_template);
end $$;

revoke execute on function public.shop_kind_set(text, text) from public, anon;
grant execute on function public.shop_kind_set(text, text) to authenticated, service_role;

-- العلامة بتتشال أول ما ميفضلش ولا صنف مزروع للمحل (اتغيّر أو اتمسح)، وده بيحصل من غير ما نلمس shop_save
create or replace function public.shop_samples_flag_clear() returns trigger language plpgsql as $t$
declare v_slug text;
begin
  if tg_op = 'DELETE' then v_slug := old.slug; else v_slug := new.slug; end if;
  update shops set samples_from_template = null
   where slug = v_slug
     and samples_from_template is not null
     and not exists (select 1 from products p where p.slug = v_slug and p.from_template);
  return null;
end $t$;

drop trigger if exists shop_samples_flag_clear on public.products;
create trigger shop_samples_flag_clear after insert or update or delete on public.products
for each row execute function public.shop_samples_flag_clear();

select (select count(*) from public.shops) as shops,
       (select count(*) from public.shops where samples_from_template is not null) as flagged;

commit;
