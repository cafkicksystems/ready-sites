# Platform billing: subscription paid by InstaPay, reviewed by us

Owner's request, 22 Dec 2026 01:36 (voice note, `phonemsg-01MADFDRP7TFQMBECAGD7KZ88C`):
sell like easyorders; the customer transfers by InstaPay to our number and uploads a screenshot;
the request waits in our dashboard under review until he confirms the money came (or calls the
customer); the dashboard shows when he received the site and when it ends; and he can close a
shop himself when someone has not paid.

## The flow

1. A visitor builds his store himself (the self-service path). While `require_payment` is on, the
   shop is created with `sub_required = true`.
2. That shop is **not live**: its page opens (so he can look at it and send the link to people),
   but ordering is closed, it is not in the sitemap, and the page is `noindex`.
3. He opens `/renew?s=<handle>`, sees the price and period we set for **his** shop and the InstaPay
   number, transfers, uploads the screenshot. That creates a row in `shop_payments` with the
   amount and period **as they were at that moment**.
4. We open `/platform`, see the request with the screenshot and the amount. Approving records
   that amount (`approved_amount`), starts the period now (or when the current one ends, if he
   renewed early), and computes the end date from the period. Rejecting asks for a reason the
   owner sees.
5. When a period runs out nothing closes by itself: the shop shows up as needing attention in the
   console and we decide whether to suspend.
6. Suspending closes ordering and takes the shop out of search. It is ours to set and ours to
   clear; the shop owner cannot undo it (their own "closed" switch is separate and still theirs).

## The single rule

`public.shop_paid_ok(slug)` is the only definition of "this shop's payment is in order". It was
introduced by `db/shop-ready-payment-gate.sql` with a TODO and `shop_index` already calls it;
this work fills it in and nothing else changes in the readiness test. It is called by
`shop_index` (the sitemap), by `order_gate_open` and by the `rs_require_accepting_shop` trigger
(orders, bookings, rentals, site requests), and its answer is the one the storefront page is
rendered with. Do not add a second readiness check anywhere.

```
demo                     -> true  (demos are not indexed anyway)
suspended by us          -> false
not sub_required         -> true  (unchanged behaviour for every shop that exists today)
sub_required, never paid -> false
sub_required, paid once  -> true  (running out of time flags attention, it does not close)
```

## Install (once)

1. Run `db/platform-billing.sql` in the Supabase SQL editor. It is additive: no existing shop
   changes behaviour while `require_payment` is off.
2. Create the admin login: sign up in the site's normal way with the email that will own the
   console (an account must exist before it can be an admin), then run one line:
   ```sql
   insert into public.platform_admins(email, note) values ('<that email>', 'صاحب المنصة');
   ```
   No email is baked into the code; until that line runs, `/platform` refuses everyone.
3. Open `/platform` → الإعدادات → check the InstaPay number (`01120087446` is the seeded value he
   gave on 22 Dec) and flip «المتجر الجديد مايشتغلش غير بعد ما تقبل الدفع» when the self-service
   path is ready to sell.

## What is still open

- **Price and period per shop**: set in `/platform` → المحلات → تعديل. A shop with no price is not
  payable and therefore not open. Nothing global, nothing hardcoded.
- **The dashboard link**: `/renew` is reachable from the console and by URL. The shop dashboard
  does not link to it yet — that belongs to whoever owns the dashboard page, so the two changes do
  not collide.
- **The storefront banner**: an unpaid shop reuses the existing order gate with a new message
  (`gate.unpaid`). A dedicated "not published yet" ribbon is a design decision for the sales page
  owner, not a blocker.
- **Existing shops**: `sub_required` is set at insert time only, so every shop that exists today
  keeps working exactly as it does now, even after the switch is turned on. To put an existing
  client on a subscription, set their price in the console and their first approval activates it.
