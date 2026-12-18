-- English cafe: the tagline promised nothing checkable but described the shop wrong («Specialty»),
-- and the office replaced it. The three bakes stay as names; the three drinks already carry a line
-- that says how they are made, so they are left alone until the office sends its own wording.
--
-- Only this slug, only where the old tagline still holds, nothing deleted, safe to run twice.

begin;

update shops set tagline = 'Coffee and bakes — the price is on every one.',
                 tagline_en = 'Coffee and bakes — the price is on every one.'
 where slug = 'shop-en01' and tagline = 'Specialty coffee and fresh bakes';

commit;

select slug, name, lang, tagline, tagline_en from shops where slug = 'shop-en01';
