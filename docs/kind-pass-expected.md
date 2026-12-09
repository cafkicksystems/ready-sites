# Per-kind storefront pass: what I expect, written before looking

Written 2026-12-09, before opening a single storefront for the pass, from the template
definitions in `app.js` (`window.TEMPLATES`), the kind rule in `db/shop-kind-guard.sql`
(`public.shop_kind`) and the menu rule in `db/shop-menu-forced.sql`
(`public.shop_menu_forced`), plus what the storefront code says each kind should render.
The point of writing it first: a column filled in after seeing the page agrees with
itself and proves nothing. Where the page differs from a line below, that is the finding;
where this line turns out to be wrong about what should happen, I will say so and mark it.

Kinds and their class, straight from the two functions:

| kind | class (`shop_kind`) | menu forced (`shop_menu_forced`) | template cta | needs address |
|---|---|---|---|---|
| cafe | order | yes | اطلب أوردر | no |
| bakery | order | yes | اطلب توصيل | yes |
| shop | order | no | اطلب توصيل | yes |
| clothes | order | no | اطلب توصيل | yes |
| elec | order | no | اطلب توصيل | yes |
| flowers | order | no | اطلب توصيل | yes |
| pharmacy | order | no | اطلب توصيل | yes |
| barber | booking | no | احجز موعد | no |
| beauty | booking | no | احجزي موعد | no |
| gym | booking | no | احجز واشترك | no |
| dental | booking | no | احجز كشف | no |
| carwash | booking | no | احجز خدمة | no |
| apt | rental | no | احجز | no |
| car | rental | no | احجز | no |

## What each class should look like at 390

**Order kind, menu not forced** (shop, clothes, elec, flowers, pharmacy)
- Hero primary button: «تصفح المنتجات» (EN "Browse products").
- Search placeholder: «دور على منتج» (EN "Search products").
- Header: cart glyph present. Card action: «أضف» with a cart icon (EN "Add"), then a
  quantity stepper once one is added; bottom cart bar appears with the count and total.
- Checkout: delivery address required for the four that say `needAddr`, plus delivery fee,
  minimum order and any cod surcharge from the shop row.
- No booking control anywhere: no date picker, no time slots, no «احجز».
- Category chips: that kind's own categories only.

**Order kind, menu forced** (cafe, bakery)
- No cart glyph, no add buttons, no quantity stepper, no bottom cart bar.
- Cards are menu lines: name, description, price; no image block.
- WhatsApp order bar and «اطلب على واتساب» present when the shop has a phone.
- Hero primary button: «تصفح المنتجات» (the browse label, since it is not booking or rental).
- Category chips: that kind's own categories only.

**Booking kind** (barber, beauty, gym, dental, carwash)
- Hero primary button: «شوف الخدمات» (EN "See services").
- Search placeholder: «دور على خدمة» (EN "Search services").
- No cart glyph in the header. Card action: «احجز» (EN "Book now"); the template's own
  cta word («احجز موعد», «احجز كشف», …) is not expected on the card.
- Adding a service puts it in a booking basket whose bar says a booking word, and the
  sheet is a date-and-time picker titled «اختار ميعادك», not an order checkout.
- No delivery address, no delivery fee, no minimum order in the flow.
- Category chips: that kind's own categories only.

**Rental kind** (apt, car)
- Hero primary button: «شوف الوحدات» (EN "See units").
- Search placeholder: «دور على وحدة» (EN "Search units").
- A date bar (check-in / check-out) above the list.
- No cart glyph. Card action: «احجز» (EN "Book now"), price per night for apt and per day
  for car, and the sheet asks for dates and shows the number of nights/days.
- Category chips: that kind's own categories only.

## Language, both directions, every kind
- Arabic: no English UI string. The only English allowed is shop data the owner typed
  (shop name, address, category names as saved) and identifiers like the demo banner's
  product name.
- English: no Arabic UI string. Shop data stays as the owner typed it, including Arabic
  names and addresses, which is correct and not leakage.
- Numbers: Arabic shows Arabic-Indic digits in prose and Latin digits inside prices and
  phone numbers; English shows Latin digits.

## What I will record per kind per language
kind, language, the expected line above, what I actually saw, and a verdict of
matches / differs, with the difference named in one sentence. Screenshots are the evidence
behind the row, one per kind per language.
