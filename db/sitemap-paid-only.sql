/* المنشور بس في خريطة الموقع (22 Dec).
   صفحة المتجر بقت ما بتفتحش لغريب غير لما الدفع يتأكد (shop_paid_ok)، وخريطة الموقع
   لسه بتفهرس أي محل جاهز. يعني محل مستني مراجعة الدفع بيتعرض في البحث، واللي يدوس
   عليه يلاقي ٤٠٤. الفلتر هنا هو نفس الدالة اللي الصفحة بتستخدمها، مش نسخة منها. */
begin;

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
    /* محلات الاختبار بتاعتي (fixture-*) مش للفهرسة زي الديمو بالظبط: موجودة أختبر عليها،
       مش محل بيدور عليه حد */
    and coalesce(handle,'') not like 'fixture-%'
    /* الجاهزية: رقم حقيقي، ومواعيد كتبها صاحب المحل، وصنف واحد على الأقل بتاعه وبصورته.
       محل لسه بيتبني مايتفهرسش — اللينك بتاعه بيفضل شغال، بس مش بيطلع في البحث. */
    and regexp_replace(coalesce(phone,''), '\D', '', 'g') ~ '^[0-9]{8,}$'
    and regexp_replace(coalesce(phone,''), '\D', '', 'g') !~ '0{6}$'
    and coalesce(public.hours_owner_set(hours_struct), false)
    and exists (select 1 from products p
                 where p.slug = s.slug and coalesce(p.active, true)
                   and not coalesce(p.from_template, false)
                   and coalesce(p.image,'') ~ '^https://')
    /* (١١) والمنشور: نفس السؤال اللي صفحة المتجر بتسأله — shop_paid_ok. محل جاهز
       ولسه مستني مراجعة الدفع مايتفهرسش، لأنه بيقول للغريب ٤٠٤؛ وفهرسة رابط بيقفل
       في وش اللي بيدوس عليه أسوأ من إنه مايتفهرش. سؤال واحد، ورد واحد. */
    and public.shop_paid_ok(s.slug);
$function$;

commit;
