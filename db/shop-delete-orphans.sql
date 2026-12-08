-- تدقيق الحذف: محل فيه كل حاجة (منتجات، حجز، كوبون، طلب مع إثبات دفع، إيجار، تقييم، ليد)
-- اتحذف، وبعد الحذف فضل وراه كوبون وتقييم، والليد فضل بيشاور على محل مش موجود.
-- shop_delete كان بيمسح الطلبات (بعد أرشفتها) والحجوزات وإيجار الحجوزات والمنتجات والمحل بس.
-- الإضافة: الكوبونات والتقييمات بتمشي مع المحل، والليد بيفضل (شخص سجّل مش محتوى محل)
-- بس من غير shop_slug. مفيش تغيير في أي سلوك تاني.

create or replace function public.shop_delete(p_slug text, p_confirm text)
returns boolean language plpgsql security definer set search_path to 'public' as $function$
declare s shops;
begin
  if auth.uid() is null then return false; end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s is null then return false; end if;
  if trim(coalesce(p_confirm,'')) <> trim(coalesce(s.name,'')) then return false; end if;
  insert into orders_archive (id, slug, code, customer, phone, address, notes, items, total, status,
                              created_at, status_at, fee, area, when_at, when_text, discount, coupon,
                              shop_slug, shop_name, owner_user, archived_from_id)
    select id, slug, code, customer, phone, address, notes, items, total, status,
           created_at, status_at, fee, area, when_at, when_text, discount, coupon,
           p_slug, s.name, s.owner_user, id
      from orders where slug = p_slug;
  delete from orders where slug = p_slug;
  delete from bookings where slug = p_slug;
  /* الإيجار: shop_delete مكانش بيمسح rental_bookings، فكانت بتفضل معلقة بعد حذف المحل */
  delete from rental_bookings where slug = p_slug;
  /* الكوبونات والتقييمات بتخص المحل، فبتمشي معاه */
  delete from coupons where slug = p_slug;
  delete from reviews where slug = p_slug;
  /* الليد بيفضل لأنه شخص سجّل، بس مش بيفضل بيشاور على محل اتمسح */
  update leads set shop_slug = null where shop_slug = p_slug;
  delete from products where slug = p_slug;
  delete from shops where slug = p_slug;
  return true;
end $function$;
