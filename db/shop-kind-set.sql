-- Changing the business type after the shop exists (template-switch, safe subset).
--
-- SUPERSEDED for menu_only: db/shop-menu-forced.sql now carries the current shop_kind_set, where the
-- menu_only rule lives in one place (public.shop_menu_forced). The business-type list below is still the
-- copy scripts/ci.mjs compares against app.js, so keep it here.
--
-- kind is never written directly: shops_kind_sync derives it from template on insert or on an update
-- of template (db/shop-kind-guard.sql), so this function writes template and kind follows.
--
-- The predicate, exactly. The switch is allowed only when there is nothing to migrate:
--   orders = 0 for the slug
--   bookings = 0 for the slug
--   rental_bookings = 0 for the slug
--   no product for the slug with from_template = false
-- from_template = true means the row is still what the template seeded; it flips to false when the
-- owner changes a product's name or image (db/product-template-flag.sql). Rows that are still the
-- sample are not the owner's content, but they are also NOT deleted here: what happens to products
-- across kinds is an open product decision (Mazen, item 11), so the old kind's samples stay in the
-- products list and the dashboard tells the owner to replace them.
--
-- Bookings and rental_bookings are counted as data for the same reason: a booking shop switched to
-- an order shop would leave its bookings pointing at a flow that no longer exists.
--
-- Anything else returns ok:false with the counts and writes nothing at all.

create or replace function public.shop_kind_set(p_slug text, p_template text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare
  s shops;
  v_tpl text := nullif(trim(coalesce(p_template,'')), '');
  v_sam int; v_own int; v_ord int; v_bk int; v_rn int; v_menu_cleared boolean := false;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s.slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;

  /* the same list app.js ships as window.TEMPLATES; scripts/ci.mjs compares the two on every push */
  if v_tpl is null or v_tpl not in ('barber','cafe','shop','clothes','elec','bakery','flowers','pharmacy','beauty','gym','dental','carwash','apt','car','laundry','tailor','studio') then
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

  /* cafe and bakery get menu_only = true from a trigger at creation, and nothing in the dashboard
     could turn it off, so it was never the owner's choice. A kind that cannot take orders at all
     must not inherit it: without this the switch shows in the dashboard and the storefront keeps
     rendering the old menu layout. Only this one flag, only when the new kind is booking or rental;
     an order-kind to order-kind switch leaves it alone because there the owner may have chosen it. */
  v_menu_cleared := public.shop_kind(v_tpl) <> 'order' and coalesce(s.menu_only, false);
  update shops set template = v_tpl,
                    menu_only = case when public.shop_kind(v_tpl) = 'order' then menu_only else false end,
                    updated_at = now()
   where slug = p_slug;
  select * into s from shops where slug = p_slug;
  return jsonb_build_object('ok', true, 'template', s.template, 'kind', s.kind, 'sample_products', v_sam,
                            'menu_cleared', v_menu_cleared);
end $$;

revoke execute on function public.shop_kind_set(text, text) from public, anon;
grant execute on function public.shop_kind_set(text, text) to authenticated, service_role;
