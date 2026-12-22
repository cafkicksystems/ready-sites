/* One place for the payment half of "public" (main, 2026-12-22, filled in 16:50).
   The go-live rule is: a real phone, hours the owner set himself, at least one product of his
   own with a photo, AND the platform has approved his payment. This file owns the payment half
   and nothing else; shop_index and the /s/<handle> route both ask it, so there is one answer.

   البوابة كانت `select true` من ٢٢ ديسمبر الصبح: مفيش محل اتقفل بسبب الدفع، لأن اللي
   بيسأل عليه كان بيقول أيوة دايمًا. القاعدة بقت:
   - محل من غير اشتراك مطلوب (sub_required = false): الدفع مش مطلوب، فالمحل زي ما هو.
   - الديمو ومحلات fixture-: نفس الإعفاء اللي كان، عشان المتاجر اللي بنعرضها ما تتقفلش.
   - اشتراك مطلوب: لازم يبقى فيه تاريخ انتهاء في المستقبل، ومفيش تعليق.
     مش مدفوع، أو معلّق، أو منتهي = مش منشور.
   الصف مش موجود = false. */
begin;

CREATE OR REPLACE FUNCTION public.shop_paid_ok(p_slug text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops;
begin
  select * into s from shops where slug = p_slug or lower(handle) = lower(coalesce(p_slug,'')) limit 1;
  if s.slug is null then return false; end if;
  /* الديمو ومحلات الاختبار بتاعتنا: إعفاء زي ما هو، مش موضوع القرار */
  if coalesce(s.is_demo, false) or coalesce(s.handle,'') ilike 'fixture-%' then return true; end if;
  if not coalesce(s.sub_required, false) then return true; end if;
  if s.sub_suspended_at is not null then return false; end if;
  if s.sub_expires_at is null then return false; end if;
  return s.sub_expires_at > now();
end $function$;

CREATE OR REPLACE FUNCTION public.shop_index()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('handle',handle,'updated_at',updated_at) order by handle),'[]'::jsonb)
  from shops s
  where handle is not null and owner_user is not null and retired_at is null
    and not coalesce(erase_pending, false)
    and not coalesce(is_demo, false)
    and coalesce(handle,'') not like 'fixture-%'
    /* الجاهزية: رقم حقيقي، ومواعيد كتبها صاحب المحل، وصنف واحد على الأقل بتاعه وبصورته،
       والدفع اللي المنصة أكدته (shop_paid_ok — مكان واحد بس للحتة دي) */
    and regexp_replace(coalesce(phone,''), '\D', '', 'g') ~ '^[0-9]{8,}$'
    and regexp_replace(coalesce(phone,''), '\D', '', 'g') !~ '0{6}$'
    and coalesce(public.hours_owner_set(hours_struct), false)
    and exists (select 1 from products p
                 where p.slug = s.slug and coalesce(p.active, true)
                   and not coalesce(p.from_template, false)
                   and coalesce(p.image,'') ~ '^https://')
    and public.shop_paid_ok(s.slug);
$function$;

commit;
