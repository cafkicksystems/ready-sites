/* A shop reaches search only when it is ready to be found (main, 2026-12-22).
   Why: self-service creation means a stranger can mint a shop in a minute, and a shop with an
   owner is listed by /sitemap.xml. Until now that meant a half-made store — template products,
   placeholder phone, ordering closed — went into the sitemap the moment it was created, and a
   crawler could pick it up before the owner had done anything. The dashboard already refuses to
   call a shop ready until it has a real phone, hours the owner set himself, and at least one
   product of his own with a photo; this is the same test, applied where the sitemap reads.
   Not ready means not listed, not deleted: the shop page keeps working for anyone he sends the
   link to. */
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
                   and coalesce(p.image,'') ~ '^https://');
$function$;

commit;
