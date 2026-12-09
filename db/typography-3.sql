-- shop_public لازم يقول num_style كمان، وإلا المتجر مايقدرش يعرف اختيار صاحب المحل.
-- نفس طريقة التعديل المستخدمة قبل كده: نقرا التعريف الحالي ونضيف المفتاح جنب menu_forced،
-- ولو المفتاح موجود خلاص بنخرج من غير ما نلمس حاجة.

rollback;
begin;

do $p$
declare d text; n text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
   where ns.nspname = 'public' and p.proname = 'shop_public';
  if d is null then raise exception 'shop_public not found'; end if;
  if position('num_style' in d) > 0 then raise notice 'shop_public already has num_style'; return; end if;
  n := regexp_replace(d, $re$'menu_forced',\s*public\.shop_menu_forced\(s\.template\)$re$,
    $rp$'menu_forced',public.shop_menu_forced(s.template),'num_style',coalesce(s.num_style,'western')$rp$);
  if position('num_style' in n) = 0 then raise exception 'shop_public patch failed: anchor not found'; end if;
  execute n;
end $p$;

select (select count(*) from public.shops where num_style='arabic') as arabic_shops,
       (select count(*) from public.shops) as shops;

commit;
