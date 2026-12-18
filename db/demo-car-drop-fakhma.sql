-- The office asked to drop «فخمة» from the car demo at the source: it is the same
-- self-praise we took out of the taglines, and a plain sedan is what the shop sells.
--
-- Only this demo, only the row still holding the old line, nothing deleted, safe to run twice.
-- The same wording is gone from app.js's car template, so a new car shop starts clean.

begin;

update products set descr = 'سيدان', descr_en = 'A sedan.'
 where slug = 'demo-car' and descr = 'سيدان فخمة';

commit;

select name, descr, descr_en from products where slug = 'demo-car' and name = 'مرسيدس C180';
