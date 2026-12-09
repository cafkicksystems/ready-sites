# The order gate: a shop with no reachable number stops taking orders

## The finding, in one line

The storefront already never shows or dials a fake number (`site.html` blanks any phone that is not real before render, and every call and WhatsApp link is guarded by that), so this gate is not about what a customer sees. It is about a shop being **orderable with no way to reach it**: orders land in a dashboard nobody is watching, and the customer has no WhatsApp, no call link and no notification path.

Do not rebuild the blanking part. It works.

## What the checklist did before the gate (read from the code, 10 Dec 2026)

`app.js` `RS_SETUP_STEPS` produced six items and the dashboard printed a count («4 من 6») with a «ظبطها ›» link each. Phone passed only if it had 8+ digits and was not `01000000000`; address and hours passed only if they differed from the activity's template value. Nothing blocked anything: a shop could be live, shareable and orderable with all six failing.

## What the gate is (built 10 Dec 2026)

- One phone test in one place, `app.js` `RS_PHONE_REAL(shop)`, used by the checklist, the dashboard banner and the storefront, so the three cannot disagree.
- `app.js` `RS_ORDER_GATE_OK(shop)` decides orderability: demos pass (they exist to show the template), the slugs in `RS_GATE_EXEMPT_SLUGS` pass, everything else needs a real phone.
- `site.html` `ORDER_GATE_ON` and `orderGated()`: when a shop fails, the items stay visible and priced, the add buttons, the quantity steppers, the cart bar and the sheet's add button are not rendered, and a quiet line in the shop's own colours takes their place.
- The line (approved 10 Dec, same test as every customer-facing line: state the fact, promise no time, point at what still works):
  - Arabic: «الطلب أونلاين مش متاح دلوقتي — تقدر تشوف الأصناف والأسعار زي ما هي.»
  - English: "Online ordering isn't available right now. You can still browse the items and prices."
- The dashboard carries the fix: a banner in بيانات المحل while the phone is not real, saying orders will stop and pointing at the field, and the save path already refuses to store `01000000000`.

## The exemption list, and why it is temporary

`RS_GATE_EXEMPT_SLUGS = ['caf-f5ed2', 'shop-165e9']` — the owner's own two shops, exempted by slug until he types a real number in each. The comment beside the list says it is temporary and why. It stops being needed when each of those shops has a real mobile number in «الموبايل»: any Egyptian mobile with 8+ digits that is not `01000000000`. Then the list is deleted the same day.

## What it touches

Counts read on 10 Dec, before the gate went on: 19 shops, 19 with phone `01000000000`, 2 of them owned (`caf-f5ed2`, `shop-165e9`), 17 with a template default address, 1 with an empty address. So without the exemption the gate would have stopped ordering on every shop in the table, the owner's own included.

## Open

- Nothing in the gate. The remaining roadmap question is the address: a shop with a template address and a real phone still passes today, and the address is a smaller lie than a phone number, so it stays a checklist item for now.
