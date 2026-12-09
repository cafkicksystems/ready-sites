-- كل نوع بقى ليه السلة والطلب (قرار صاحب المنتج، 2026-12-09 مساءً، عبر main).
--
-- اللي اتغيّر: مفيش قالب بيفرض «منيو بس» تاني. cafe وbakery بقوا زي أي نوع تاني:
-- السلة موجودة والعميل بيطلب من الموقع. السويتش (menu_only) فضل بإيد صاحب المحل،
-- ولو شغّله بيفضل شغّال زي ما هو.
--
-- الدالة shop_menu_forced فضلت موجودة لأن shop_public واللوحة بيقروا منها،
-- بس بقت بترجّع false دايمًا، فالإنشاء والتحويل مبيقروا يفرضوا حاجة.
--
-- rollback: أرجّع جسم الدالة القديم (select coalesce(p_template,'') in ('cafe','bakery'))
-- وأعيد القيم اللي كانت متفرضة على المحلات التوضيحية لو مطلوب.

begin;

create or replace function public.shop_menu_forced(p_template text) returns boolean
language sql immutable as $f$
  select false
$f$;

-- القيم اللي كانت true على cafe/bakery كانت متفرضة من القالب، مش اختيار صاحب محل.
-- محلات صاحب المنتج نفسه مستثناة صريحة (caf-f5ed2, mgsla-alnkba) ومش بتتلمس.
update shops set menu_only=false
 where template in ('cafe','bakery')
   and coalesce(menu_only,false)
   and slug not in ('caf-f5ed2','mgsla-alnkba');

commit;
