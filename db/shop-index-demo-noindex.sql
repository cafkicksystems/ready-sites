/* المحلات الديمو مش بتدخل خريطة الموقع.
   shop_index هي اللي /sitemap.xml بيقرا منها، وكانت بتشترط صاحب وخلاص — فمحل ديمو
   عليه صاحب (زي demo-elite) كان بيتفهرس زي محل حقيقي. الديمو نسخة عرض، مش محل
   بيدور عليه حد، فبيطلع من الخريطة بنفس شرط الـnoindex في functions/s/[[path]].js. */
create or replace function public.shop_index()
returns jsonb language sql security definer set search_path to 'public' as $fn$
  select coalesce(jsonb_agg(jsonb_build_object('handle',handle,'updated_at',updated_at) order by handle),'[]'::jsonb)
  from shops
  where handle is not null and owner_user is not null and retired_at is null
    and not erase_pending and not coalesce(is_demo, false)
    /* محلات الاختبار بتاعتي (fixture-*) مش للفهرسة زي الديمو بالظبط: موجودة أختبر عليها،
       مش محل بيدور عليه حد */
    and coalesce(handle,'') not like 'fixture-%';
$fn$;

select count(*) as shops_in_index from jsonb_array_elements(public.shop_index());
