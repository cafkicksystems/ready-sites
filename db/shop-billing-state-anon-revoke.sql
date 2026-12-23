-- Security: close the anonymous door on public.shop_billing_state.
--
-- The function returns price (sub_price) and period_days for any shop slug, and it was
-- granted to anon as well as authenticated (db/platform-billing.sql:156-157). Anyone
-- holding the publishable key could read what any shop pays. The owner's standing rule,
-- restated 12 Dec, is that a shop's price is never shown publicly.
--
-- Caller inventory before the change:
--   * no client file calls it: zero references in app.js, site.html, dashboard.html, functions/
--   * the only caller in committed source is public.shop_payments_mine(text), which is
--     SECURITY DEFINER and granted to authenticated only, so it runs as the owner and is
--     unaffected by this revoke
--   * billing_public() is a separate anon-granted function and exposes only the InstaPay
--     handles and note, not price; shop_paid_ok() returns a boolean only. No second path
--     to the price was found in the committed source.
--
-- This closes the anonymous door and nothing else. Any authenticated account can still read
-- any shop's price, because the body has no ownership check; that remains a separate item.

revoke execute on function public.shop_billing_state(text) from public, anon;
grant execute on function public.shop_billing_state(text) to authenticated;

-- Rollback:
--   grant execute on function public.shop_billing_state(text) to anon;
