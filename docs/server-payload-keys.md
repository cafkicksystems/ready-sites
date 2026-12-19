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

## 3. `products.slug` is the shop's slug, not the page handle

Every product row carries the shop's `slug`, and that is what a SQL pass must key on. It is **not**
the handle in the shop's address.

- beauty: `shop-5c44f`, although the page opens at `/s/mrkz-lmsa-jmal`
- dental: `shop-68234`, although the page opens at `/s/ayada-d-ahmd-llasnan`

A pass keyed on the handle matched zero rows and the editor answered "Success. No rows returned",
which reads like a clean run: the query was valid, nothing was touched, and the page was unchanged.
Check the row count of the trailing `select`, not just the absence of an error.

`shop_public(p_slug)` accepts either the handle or the slug, so a read-back through the API proves
nothing about which column a write should use. To get the right key for a shop:

```sql
select slug, handle from shops where handle = 'mrkz-lmsa-jmal';   -- slug is what products carry
```

The same applies to the `shops` row itself, not just to products. Theme, tagline, hours and address
are all keyed by `slug`, and several live shops have a handle that looks like a slug:

- cafe: `caf` opens at `/s/caf`, the row is `caf-f5ed2`
- barber: `salwn-alanaqa`, the row is `shop-e9197`
- car wash: `mgsla-alnkba`, the row is `shop-165e9`

An `update shops ... where slug = 'caf'` is valid SQL, returns "Success. No rows returned", and
changes nothing. One lookup for a whole batch before writing:

```sql
select slug, handle, template from shops
where handle in ('caf','salwn-alanaqa','demo-laundry')
   or slug  in ('caf','salwn-alanaqa','demo-laundry');
```
