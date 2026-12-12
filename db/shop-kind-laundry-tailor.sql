-- مغسلة وخياط (2026-12-12): نوعين جديدين في قايمة الأنشطة.
-- المغسلة بتاخد طلبات باستلام من البيت، فبتفضل kind='order' زي السوبر ماركت.
-- الخياط بيحجز ميعاد قياس، فلازم kind='booking' زي الحلاق ومركز التجميل.
-- الدالة دي هي اللي بتقرر، ومفيش صف بيتغير: القالب بيتكتب وقت الإنشاء وkind بيتبعه.
create or replace function public.shop_kind(p_template text) returns text
language sql immutable as $f$
  select case
    when coalesce(p_template,'') in ('barber','beauty','gym','dental','carwash','tailor') then 'booking'
    when coalesce(p_template,'') in ('apt','car') then 'rental'
    else 'order' end
$f$;
