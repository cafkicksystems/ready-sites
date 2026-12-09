-- قاعدة واحدة لمينيو-بس (menu_only)، في مكان واحد (2026-12-09).
--
-- المشكلة اللي الملف ده بيقفلها: menu_only كان بيتحدد في تلات أماكن مختلفة بقواعد مختلفة،
-- فبقى ممكن محل يتحوّل لكافيه واللوجيك يقول حاجة والسويتش يقول حاجة واللوحة تقول حاجة تالتة.
--   * الإنشاء: تريجر shop_menu_default كان بيحط true لقوالب cafe/bakery.
--   * التحويل: shop_kind_set كان بيحط false لأي نوع مش order، وبيسيب القيمة لأي نوع order.
--   * اللوحة: foodFixed() كانت بتقرا القالب نفسه وبتعرض الخانة مقفولة ومعلّمة صح مهما كانت القيمة المخزّنة.
--
-- القاعدة الواحدة بقى مكانها هنا:
--   shop_menu_forced(template) = true لقوالب cafe وbakery (المينيو بس)، false لغيره.
-- والمحل بعد أي إنشاء أو تحويل بيبقى في نفس الحالة اللي كان هيتعمل بيها من الأول:
--   نوع بيجبر المينيو (cafe/bakery)  -> menu_only = true
--   نوع مش order (booking/rental)     -> menu_only = false
--   نوع order مش بيجبر المينيو         -> القيمة زي ما هي (يمكن صاحب المحل اختارها)
-- واللوحة والمتجر بيقروا menu_forced وkind من shop_public، فمش بيقدروا يختلفوا عن القاعدة.
--
-- CONFIRMED RULE (2026-12-09, owner via main), do not reverse quietly:
--   a menu_only value the old template FORCED does not travel across a switch, a value the OWNER set does.
--   Why: "leave it alone" was about not overwriting a choice, and on a cafe the value was never a choice.
--   So cafe -> supermarket comes out menu_only = false (exactly as a supermarket created from scratch),
--   while an order shop whose owner turned menu_only on keeps it when it switches to another order kind.

rollback;
begin;

create or replace function public.shop_menu_forced(p_template text) returns boolean
language sql immutable as $f$
  select coalesce(p_template,'') in ('cafe','bakery')
$f$;

-- الإنشاء: نفس القاعدة
create or replace function public.shop_menu_default() returns trigger language plpgsql as $t$
begin
  if public.shop_menu_forced(new.template) then
    new.menu_only := true;
  elsif new.menu_only is null then
    new.menu_only := false;
  end if;
  return new;
end $t$;
drop trigger if exists shop_menu_default on public.shops;
create trigger shop_menu_default before insert on public.shops for each row execute function public.shop_menu_default();

-- التحويل: نفس القاعدة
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
     template forced does not travel (it was never the owner's choice), a value the owner set does.
     cafe -> supermarket = false; order shop with owner-set menu_only -> another order kind = kept. */
  v_menu_set := public.shop_menu_forced(v_tpl) and not coalesce(s.menu_only, false);
  v_menu_cleared := not public.shop_menu_forced(v_tpl) and coalesce(s.menu_only, false)
                    and (public.shop_kind(v_tpl) <> 'order' or public.shop_menu_forced(s.template));
  update shops set template = v_tpl,
                    menu_only = case
                                  when public.shop_menu_forced(v_tpl) then true
                                  when public.shop_menu_forced(s.template) then false
                                  when public.shop_kind(v_tpl) <> 'order' then false
                                  else menu_only end,
                    updated_at = now()
   where slug = p_slug;
  select * into s from shops where slug = p_slug;
  return jsonb_build_object('ok', true, 'template', s.template, 'kind', s.kind, 'sample_products', v_sam,
                            'menu_only', s.menu_only, 'menu_cleared', v_menu_cleared, 'menu_forced_on', v_menu_set);
end $$;

revoke execute on function public.shop_kind_set(text, text) from public, anon;
grant execute on function public.shop_kind_set(text, text) to authenticated, service_role;
grant execute on function public.shop_menu_forced(text) to authenticated, anon, service_role;

-- shop_public بياخد kind وmenu_forced من نفس الدالتين، عشان المتجر واللوحة يقروا الحقيقة مش يخمّنوها
do $pub$
declare d text; n text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname='shop_public';
  if position('menu_forced' in d) > 0 then
    raise notice 'shop_public already has menu_forced';
  else
    n := regexp_replace(d, $re$'menu_only',coalesce\(s\.menu_only,false\)$re$,
      $rp$'menu_only',coalesce(s.menu_only,false),'kind',public.shop_kind(s.template),'menu_forced',public.shop_menu_forced(s.template)$rp$);
    if position('menu_forced' in n) = 0 then raise exception 'shop_public patch failed'; end if;
    execute n;
  end if;
end $pub$;

select (select count(*) from public.shops) as shops,
       (select count(*) from public.shops where menu_only) as menu_only_on,
       (select count(*) from public.shops where kind <> 'order' and not coalesce(menu_only,false)) as cart_on_non_order,
       (select count(*) from public.shops where public.shop_menu_forced(template) and not coalesce(menu_only,false)) as forced_off;

commit;
