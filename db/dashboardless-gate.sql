-- a shop with no dashboard can take orders, keyed on its phone number.
--
-- Why: the storefront never needed an owner account (16 of the 18 live shops have none), but the
-- gate refused every ownerless shop, so a site without a dashboard could not take a single order.
-- The gate's real guard is the phone: a real number (8+ digits, not the placeholder 01000000000).
--
-- What this changes: the owner_user requirement is gone, and the two-slug exception that used to
-- bypass the phone check (caf-f5ed2, shop-165e9) is gone with it - both shops are demos, so the
-- is_demo branch above already covers them. Everything else is the live body.
--
-- What still protects an unfinished shop: order_create_checked_core_v2 refuses a shop whose menu
-- is not confirmed (or a demo), and a placeholder phone still fails here.
--
-- Check: an ownerless shop with a real phone takes an order; the same shop with the placeholder
-- phone does not; a demo shop still refuses at the write function.

CREATE OR REPLACE FUNCTION public.order_gate_open(p_slug text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((
    select case
      when s.retired_at is not null or s.erase_pending then false
      when s.is_demo then true
      else length(regexp_replace(coalesce(s.phone, ''), '[^0-9]', '', 'g')) >= 8
       and regexp_replace(coalesce(s.phone, ''), '[^0-9]', '', 'g') <> '01000000000'
    end
    from shops s
    where s.slug = p_slug or s.handle = p_slug
    limit 1
  ), false);
$function$
