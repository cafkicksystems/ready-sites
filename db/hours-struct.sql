-- ساعات العمل المنظمة (additive): عمود جديد بس، shops.hours زي ما هو.
--
-- ليه: النص اللي صاحب المحل بيكتبه بيفضل هو اللي بيتعرض، لكن مبيوصفش أيام الأسبوع
-- ولا يوم مقفول. العمود ده بيخلي النظام يعرف ساعات كل يوم لوحده.
-- الشكل: [{"d":0..6,"o":"HH:MM","c":"HH:MM","x":false}] — d الأحد = 0،
-- وc أصغر من o معناها القفل بعد نص الليل، وx=true معناها مقفول اليوم كله.
--
-- المتجر بيقرا صف النهاردة من العمود لو موجود، وإلا بيرجع للنص المكتوب زي الأول،
-- فمفيش محل بيتغير سلوكه قبل ما صاحبه يظبط البنية.

begin;

alter table shops add column if not exists hours_struct jsonb;

-- shop_public بيرجّع العمود مع باقي بيانات المحل (إضافة مفتاح بس، مفيش تغيير في المفاتيح القديمة)
do $do$
declare d text;
begin
  select pg_get_functiondef(p.oid) into d
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'shop_public' and n.nspname = 'public';
  if d is null then raise exception 'shop_public not found'; end if;
  if d like '%hours_struct%' then return; end if;
  d := replace(d,
    '''delivery_areas'',coalesce(s.delivery_areas,''[]''::jsonb),',
    '''delivery_areas'',coalesce(s.delivery_areas,''[]''::jsonb),''hours_struct'',coalesce(s.hours_struct,''[]''::jsonb),');
  execute d;
end $do$;

commit;
