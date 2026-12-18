-- Two English lines the office flagged as reading like translations rather than menu lines.
-- The Arabic stays as it is; only the English is reworded.
--
-- Keyed on products.slug, which holds the SHOP's slug (not its handle): the beauty shop is
-- shop-5c44f and the dental clinic is shop-68234, even though their pages open at
-- /s/mrkz-lmsa-jmal and /s/ayada-d-ahmd-llasnan. Guarded on the old English value, so a
-- second run does nothing and nothing else is touched.

begin;

update products set descr_en = 'A cut and a styling in one visit.'
 where slug = 'shop-5c44f' and name = 'قص وتصفيف'
   and descr_en = 'A cut and a blow-dry in one visit.';

update products set descr_en = 'A tooth filling.'
 where slug = 'shop-68234' and name = 'حشو عادي'
   and descr_en = 'A filling for the tooth.';

commit;

select slug, name, descr, descr_en from products
 where (slug = 'shop-5c44f' and name = 'قص وتصفيف')
    or (slug = 'shop-68234' and name = 'حشو عادي');
