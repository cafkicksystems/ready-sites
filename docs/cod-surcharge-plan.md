# COD surcharge — plan (not applied yet)

Last piece of shipping money. Design decided, nothing applied to the database yet.

## Why it must live on the server
The customer page can be edited by anyone. The surcharge has to be computed inside
`order_create` from the shop's own setting, and the client only says *which* pay
method it wants. Never accept an amount from the client.

## Database (db/cod-surcharge.sql, one migration)
1. `alter table public.shops add column if not exists cod_fee numeric not null default 0;`
   0 means off, every existing shop keeps today's behaviour.
2. `alter table public.orders add column if not exists cod_fee numeric not null default 0;`
   so the extra amount is visible on the order and on the tracking page instead of
   disappearing into the delivery fee.
3. `shop_cod_set(p_slug text, p_fee numeric)` — owner only, same shape as
   `shop_ship_set`: `security definer`, `auth.uid()` check against `shops.owner_user`,
   clamp to `least(greatest(coalesce(p_fee,0),0),1000000)`.
4. `shop_public` gains `'cod_fee', coalesce(s.cod_fee,0)` next to `'free_ship_over'`,
   using the same key-replacement patch as `db/shipping-money.sql`.
5. `order_create` gains `p_pay_method text default 'cash'`:
   - the old 10-argument overload must be dropped in the same migration, otherwise
     PostgREST cannot choose between the two when a caller omits the new argument;
   - `lower(coalesce(p_pay_method,'cash'))` decides; only `'cod'` (cash on delivery)
     adds `cod_fee`; anything else adds nothing;
   - pickup orders (`p_pickup`) never carry a COD fee;
   - the fee is added to the total *after* the free-shipping rule and is stored in
     `orders.cod_fee`.
   The current definition has to be read first (`pg_get_functiondef`), because the
   insert statement inside it needs the new column in both its column list and its
   values. Do not blind-replace.

## Client
- Checkout: pay-method choice next to «طريقة الاستلام» — «الدفع عند الاستلام» and the
  manual transfer options that already exist. If the shop has `cod_fee > 0`, the
  choice shows «+ ٢٥ ج.م» beside it and the total line updates.
- Cart summary: the surcharge appears only after a pay method is picked, so the cart
  total never disagrees with the order total.
- Tracking page: a line «زيادة الدفع عند الاستلام» when `cod_fee > 0`.
- Dashboard: owner field «زيادة الدفع عند الاستلام» next to «توصيل مجاني فوق», same
  row editor styling, Latin digits because it is a typed field.

## Test plan
- Shop with `cod_fee = 0`: order with COD costs exactly what it costs today.
- Shop with `cod_fee = 25`: COD order total = subtotal + delivery + 25; the order row
  carries `cod_fee = 25`; a transfer order on the same shop carries 0.
- Pickup + COD: no surcharge.
- Sending a pay method the server does not know: treated as cash, no surcharge, no error.
- Free shipping threshold reached: delivery zero, COD fee still added.
- Clean up the test shop, the test login and the test orders, then report counts
  (baseline: 18 shops, 138 products, 6 orders, 1 user, 16 demos, 0 bookings, 0 receipts).
