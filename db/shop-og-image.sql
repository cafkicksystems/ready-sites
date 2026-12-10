-- كارت المشاركة: عمود og_image على المحل، بيتحفظ من الداشبورد مع الغلاف
-- additive: عمود جديد فاضي، مفتاح جديد في shop_save، ومفتاح جديد في shop_public.
-- أي محل موجود بيفضل زي ما هو: لو المفتاح مش مبعوت، العمود بيفضل زي ما هو، والقراءة بترجع null.
alter table public.shops add column if not exists og_image text;

do $do$
declare d text;
begin
  -- 1) shop_save يقبل المفتاح
  select pg_get_functiondef(p.oid) into d
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'shop_save' and n.nspname = 'public';
  if d is null then raise exception 'shop_save not found'; end if;
  if d not like '%''og_image''%' then
    if d like '%''menu_order'',''hours_struct'')%' then
      d := replace(d, '''gallery'',''menu_order'',''hours_struct'')', '''gallery'',''menu_order'',''hours_struct'',''og_image'')');
    else
      raise exception 'shop_save whitelist pattern not found';
    end if;
    if d not like '%''og_image'')%' then raise exception 'whitelist patch failed'; end if;
    -- 2) والعمود يتكتب
    if d not like '%og_image = case%' then
      d := replace(d,
        'hours_struct = case when jsonb_typeof(p_shop->''hours_struct'') = ''array'' then p_shop->''hours_struct'' else hours_struct end,',
        'hours_struct = case when jsonb_typeof(p_shop->''hours_struct'') = ''array'' then p_shop->''hours_struct'' else hours_struct end, og_image = case when jsonb_typeof(p_shop->''og_image'') = ''string'' then p_shop->>''og_image'' else og_image end,');
      if d not like '%og_image = case%' then raise exception 'shop_save update pattern not found'; end if;
    end if;
    execute d;
  end if;
end $do$;

do $do$
declare d text;
begin
  -- 3) shop_public يرجعها للصفحة
  select pg_get_functiondef(p.oid) into d
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'shop_public' and n.nspname = 'public';
  if d is null then raise exception 'shop_public not found'; end if;
  if d not like '%''og_image''%' then
    if d like '%''hero'',s.hero,%' then
      d := replace(d, '''hero'',s.hero,', '''hero'',s.hero,''og_image'',s.og_image,');
    else
      raise exception 'shop_public pattern not found';
    end if;
    if d not like '%''og_image'',s.og_image%' then raise exception 'shop_public patch failed'; end if;
    execute d;
  end if;
end $do$;
