-- حجز بلغتين: booking_public يرجّع الاسم والوصف والقسم بالإنجليزي للخدمات.
-- نفس اللي rental_public بيعمله للوحدات: الحقول اختيارية، ولو مش مكتوبة بترجع null
-- والواجهة بتقع على العربي زي ما هي. الحقول مضافة بس، مفيش أي تغيير في الشكل القديم.
create or replace function public.booking_public(p_slug text) returns jsonb
language sql security definer set search_path to 'public' as $function$
select jsonb_build_object(
  'shop', (select jsonb_build_object('slug',s.slug,'template',s.template,'name',s.name,'tagline',s.tagline,'phone',s.phone,'whatsapp',s.whatsapp,'hours',s.hours,'address',s.address,'currency',s.currency,'theme',s.theme,'hero',s.hero) from shops s where s.slug = p_slug),
  'settings', (select booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb) from shops s where s.slug = p_slug),
  'services', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'image',p.image,'category',p.category,'descr',p.descr,'name_en',p.name_en,'descr_en',p.descr_en,'category_en',p.category_en,'sort',p.sort,'dur_min',p.dur_min) order by p.sort,p.id),'[]'::jsonb) from products p where p.slug = p_slug and p.active),
  'busy', (select coalesce(jsonb_agg(jsonb_build_object('p',b.product_id,'s',b.staff_id,'d',b.b_date,'t',b.b_time,'m',b.dur_min) order by b.b_date,b.b_time),'[]'::jsonb) from bookings b where b.slug = p_slug and b.status in ('new','confirmed') and b.b_date >= (now() at time zone 'Africa/Cairo')::date and b.b_date <= (now() at time zone 'Africa/Cairo')::date + 60)
);
$function$;
