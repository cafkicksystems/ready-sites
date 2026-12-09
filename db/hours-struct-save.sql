-- ساعات كل يوم: shops.hours_struct بقى بيتحفظ من الداشبورد
-- additive: بيوسّع المفاتيح المقبولة في shop_save ويضيف سطر تحديث للعمود اللي اتعمل في db/hours-struct.sql.
-- مفيش أي محل موجود بيتغير سلوكه: لو المفتاح مش مبعوت، العمود بيفضل زي ما هو.
do $do$
declare d text;
begin
  select pg_get_functiondef(p.oid) into d
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'shop_save' and n.nspname = 'public';
  if d is null then raise exception 'shop_save not found'; end if;

  -- 1) المفتاح يتقبل بدل ما يترفض
  if d not like '%''menu_order'',''hours_struct''%' then
    d := replace(d, '''gallery'',''menu_order'')', '''gallery'',''menu_order'',''hours_struct'')');
    if d not like '%''hours_struct'')%' then raise exception 'whitelist pattern not found'; end if;
  end if;

  -- 2) والعمود يتكتب
  if d not like '%hours_struct = case%' then
    d := replace(d,
      'delivery_areas = case when jsonb_typeof(p_shop->''delivery_areas'') = ''array'' then p_shop->''delivery_areas'' else delivery_areas end,',
      'delivery_areas = case when jsonb_typeof(p_shop->''delivery_areas'') = ''array'' then p_shop->''delivery_areas'' else delivery_areas end, hours_struct = case when jsonb_typeof(p_shop->''hours_struct'') = ''array'' then p_shop->''hours_struct'' else hours_struct end,');
    if d not like '%hours_struct = case%' then raise exception 'update pattern not found'; end if;
  end if;

  execute d;
end $do$;
