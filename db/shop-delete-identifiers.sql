-- 2026-12-11 — shop_delete يقبل أي واحد من معرّفات المحل، وينضّف أرشيف قديم سايب.
--
-- المشكلة: shop_delete كان بيمشي على p_slug بس وبيشترط shops.slug = p_slug.
-- أي متصل بيمسك الهاندل (السلَج اللي في اللينك) كان بيرجع false،
-- أو بيسيب صفوف أرشيف قديمة من حذف ناقص سابق معلّقة على المحل.
--
-- الحل: بيقبل الصف أو الهاندل، وبيجمّع التلاتة في مصفوفة ids، وكل الجداول بتتمسح
-- بـ any(ids). صفوف orders_archive القديمة بتتمسح قبل إدخال أرشيف الطلبات الحالية،
-- عشان الأرشيف اللي بيتكتب في الحذف ده ما يتمسحش في نفس اللحظة.
--
-- إثبات (2026-12-11، معاينة tpl، محل تجريبي):
--   محل صفّه slug-delete-shop-74d8e وهاندله slug-delete-shop، وفيه طلب واحد
--   وصف أرشيف قديم معلّق بالهاندل. اتنادى shop_delete بالهاندل مش بالصف:
--   المحل اتمسح، الطلب اتنقل الأرشيف، الصف القديم اتمسح، والمنتجات مشيت.
--
-- الرجوع: النسخة القديمة كانت بتشترط shops.slug = p_slug وبتمسح بـ p_slug بس.

create or replace function public.shop_delete(p_slug text, p_confirm text)
returns boolean language plpgsql security definer set search_path to 'public' as $function$
declare s shops; ids text[];
begin
  if auth.uid() is null then return false; end if;
  /* أي واحد من التلاتة يقبل: السلَج بتاع الصف، أو الهاندل، أو الآي دي اللي الداشبورد بيمشي بيه */
  select * into s from shops where (slug = p_slug or handle = p_slug) and owner_user = auth.uid();
  if s is null then return false; end if;
  if trim(coalesce(p_confirm,'')) <> trim(coalesce(s.name,'')) then return false; end if;
  ids := array(select distinct x from unnest(array[p_slug, s.slug, s.handle]) x
               where x is not null and btrim(x) <> '');
  /* صفوف أرشيف قديمة سايبة من حذف سابق ناقص: بتتمسح ب أي واحد من التلاتة */
  delete from orders_archive where slug = any(ids) or shop_slug = any(ids);
  insert into orders_archive (id, slug, code, customer, phone, address, notes, items, total, status,
                              created_at, status_at, fee, area, when_at, when_text, discount, coupon,
                              shop_slug, shop_name, owner_user, archived_from_id, svc_mode, table_no, status_times)
    select id, slug, code, customer, phone, address, notes, items, total, status,
           created_at, status_at, fee, area, when_at, when_text, discount, coupon,
           s.slug, s.name, s.owner_user, id, svc_mode, table_no, status_times
      from orders where slug = any(ids);
  delete from orders where slug = any(ids);
  delete from bookings where slug = any(ids);
  delete from rental_bookings where slug = any(ids);
  delete from coupons where slug = any(ids);
  delete from reviews where slug = any(ids);
  update leads set shop_slug = null where shop_slug = any(ids);
  delete from products where slug = any(ids);
  delete from push_subs where slug = any(ids);
  delete from order_blocked where slug = any(ids);
  delete from booking_lookup_hits where slug = any(ids);
  delete from shop_save_unknown_keys where slug = any(ids);
  delete from shops where slug = s.slug;
  return true;
end $function$;
