/* One place for the payment half of "ready" (main, 2026-12-22).
   The go-live rule is now: a real phone, hours the owner set himself, at least one product of
   his own with a photo, AND the platform has approved his payment. The payment console is being
   built separately, so this file adds the one predicate the sitemap asks and leaves it returning
   true until that console can answer. Whoever lands the payment approval changes this function
   and nothing else; shop_index already calls it, so there is no second definition of ready. */
begin;

create or replace function public.shop_paid_ok(p_slug text)
 returns boolean
 language sql
 stable
 security definer
 set search_path to 'public'
as $function$
  /* TODO(payment-gate): return whether the platform has confirmed this shop's payment.
     Nothing else in the readiness test should need to change when this becomes real. */
  select true;
$function$;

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
