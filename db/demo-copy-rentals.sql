-- The two rentals: both opened on the generated boilerplate line because they had no tagline.
-- No unit lines from the office, on purpose: unit names already carry the type, area, make, model
-- and capacity, and the rest (minimum stay, gearbox, fuel, mileage, deposit) is data nobody can see
-- from here. An invented deposit on a rental demo is the same lie as a speed promise.
--
-- Only these two slugs, only where the tagline is still empty, nothing deleted, safe to run twice.

begin;

update shops set tagline = 'شقق وفيلات للإيجار، والسعر مكتوب.',
                 tagline_en = 'Apartments and villas for rent, with the price written down.'
 where slug = 'demo-apt' and coalesce(tagline, '') = '';

update shops set tagline = 'عربيات للإيجار، والسعر مكتوب.',
                 tagline_en = 'Cars for rent, with the price written down.'
 where slug = 'demo-car' and coalesce(tagline, '') = '';

commit;

select slug, name, tagline, tagline_en from shops where slug in ('demo-apt','demo-car') order by slug;
