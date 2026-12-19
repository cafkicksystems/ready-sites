/* shop_index بيغذّي sitemap.xml. محلاتنا التجريبية (handle بيبدأ بـfixture-) مش للجمهور،
   فمش تدخل السايتماب ولا أي قايمة بتتبني من الفهرس ده. */

create or replace function public.shop_index()
 returns jsonb
 language sql
 security definer
 set search_path to 'public'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('handle',handle,'updated_at',updated_at) order by handle),'[]'::jsonb)
  from shops
  where handle is not null
    and owner_user is not null
    and retired_at is null
    and not erase_pending
    and lower(handle) not like 'fixture-%';
$function$;

notify pgrst, 'reload schema';
