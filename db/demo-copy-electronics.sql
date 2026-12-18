-- Electronics: the tagline promised original goods and a warranty, two things the shop would have to
-- keep and we cannot promise for it. It now says what is sold and that every item has its price.
-- No item lines: model and warranty would be invented, same rule as clothes and the supermarket.
--
-- Only this slug, only where the old tagline still holds, nothing deleted, safe to run twice.

begin;

update shops set tagline = 'موبايلات وإكسسوارات، وكل حاجة بسعرها.',
                 tagline_en = 'Phones and accessories, every item priced on its own.'
 where slug = 'shop-95c48' and tagline = 'موبايلات وإكسسوارات أصلية بضمان';

commit;

select slug, name, tagline, tagline_en from shops where slug = 'shop-95c48';
