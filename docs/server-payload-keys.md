# Server payload keys: the silent-drop trap

Two ways a field can be set correctly on the client and still never reach the
page. Both cost a debugging round, so they are written down here.

## 1. The save endpoint drops keys it does not recognise

`shop_save(p_slug, p_shop, p_products)` only copies the product keys it knows.
Anything else is discarded with no error and no warning.

The minimum-stay field is the case that bit us:

- the dashboard sends `minDays` (see `dashboard.html`, the PRODUCTS payload),
  and that spelling is what the server accepts;
- sending `min_days` over REST stores nothing, and the call still returns
  `true`, so the write looks successful and the unit keeps the default of 1.

Rule: send the exact key the dashboard sends. When a value seems to be ignored,
check the spelling against the dashboard payload before suspecting the server.

Follow-up, not built: `shop_save` should reject or at least log an unknown
product key, so the next spelling mistake fails loudly instead of silently.

## 2. A display endpoint can omit a field the write did store

The storefront rental pages read `rental_public`, not `shop_public`. Product
writes stored `name_en`, `descr_en` and `category_en` correctly, and
`shop_public` returned all three, but `rental_public` built its unit objects
from a fixed key list that did not include them. The English rental cart showed
the Arabic unit name while everything else on the page was in English.

Fixed in `db/rental-public-bilingual.sql`: the three fields are added to each
unit object, additively, with the rest of the payload unchanged.

Rule: a field being stored is not the same as a field being served. Check the
payload the page actually fetches.
