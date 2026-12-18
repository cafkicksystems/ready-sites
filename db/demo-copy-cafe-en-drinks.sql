-- The English cafe's three drinks, in the office's wording. The three bakes stay as names, and the
-- sandwiches stay only on the Arabic demo: the two cafes are two shops on purpose, one per language.
--
-- Only shop-en01, only rows still holding the old text, nothing deleted, safe to run twice.

begin;

update products set descr = 'Espresso with steamed milk and a thin layer of foam.', descr_en = 'Espresso with steamed milk and a thin layer of foam.'
 where slug = 'shop-en01' and id = 490 and descr = 'Double ristretto with steamed milk';

update products set descr = 'Espresso with a small amount of warm milk.', descr_en = 'Espresso with a small amount of warm milk.'
 where slug = 'shop-en01' and id = 491 and descr = 'Equal parts espresso and warm milk';

update products set descr = 'Espresso, cold milk and ice.', descr_en = 'Espresso, cold milk and ice.'
 where slug = 'shop-en01' and id = 492 and descr = 'Cold milk, double shot, over ice';

commit;

select id, name, descr, descr_en from products where slug = 'shop-en01' order by id;
