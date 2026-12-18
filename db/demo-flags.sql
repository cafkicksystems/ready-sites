-- demo shops: the two storefronts the site links from work.html were not flagged as demos.
--
-- Before: caf-f5ed2 (handle "caf") and shop-165e9 (handle "mgsla-alnkba") are the two shops the
-- site's work page links to as examples, but they carried is_demo = false while the other
-- fifteen demo shops carry true. They also sit in order_gate_open's exception list, so with the
-- placeholder phone they still accept a real order or booking that nobody answers, and no demo
-- bar tells the visitor it is an example.
--
-- After: both are demos like the rest. Nothing else changes: order_gate_open already returns
-- true for a demo shop, so the gate behaviour they had through the exception is the same.
--
-- Check: shop_public for both returns demo true, and the storefront shows the demo bar with the
-- WhatsApp button once RS_DEMO_WA is set.

begin;

update shops set is_demo = true
 where slug in ('caf-f5ed2','shop-165e9') and coalesce(is_demo,false) = false;

commit;
