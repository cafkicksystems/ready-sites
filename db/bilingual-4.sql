-- متجر بلغتين (شريحة 4): إنجليزي لمستوى المحل — الاسم والوصف والعنوان والمواعيد.
-- نفس قاعدة شريحة 3: المفتاح اللي مش موجود بيسيب القيمة القديمة، والفاضي بيمسحها.
alter table shops add column if not exists name_en text,
                   add column if not exists tagline_en text,
                   add column if not exists address_en text,
                   add column if not exists hours_en text;

do $mig$
declare o text; n int;
begin
  -- 1) shop_public: المفاتيح الجديدة جنب العربي
  select pg_get_functiondef(p.oid) into o from pg_proc p join pg_namespace n2 on n2.oid = p.pronamespace
    where n2.nspname = 'public' and p.proname = 'shop_public';
  if o is null then raise exception 'shop_public not found'; end if;

  n := (length(o) - length(replace(o, '''name'',s.name,''tagline'',s.tagline,', ''))) / length('''name'',s.name,''tagline'',s.tagline,');
  if n <> 1 then raise exception 'shop_public: name/tagline pair found % times', n; end if;
  o := replace(o, '''name'',s.name,''tagline'',s.tagline,',
    '''name'',s.name,''name_en'',s.name_en,''tagline'',s.tagline,''tagline_en'',s.tagline_en,');

  n := (length(o) - length(replace(o, '''hours'',s.hours,''address'',s.address,', ''))) / length('''hours'',s.hours,''address'',s.address,');
  if n <> 1 then raise exception 'shop_public: hours/address pair found % times', n; end if;
  o := replace(o, '''hours'',s.hours,''address'',s.address,',
    '''hours'',s.hours,''hours_en'',s.hours_en,''address'',s.address,''address_en'',s.address_en,');

  execute o;

  -- 2) shop_save: نفس قاعدة الإبقاء والمسح، بعد سطر اللغة
  select pg_get_functiondef(p.oid) into o from pg_proc p join pg_namespace n2 on n2.oid = p.pronamespace
    where n2.nspname = 'public' and p.proname = 'shop_save';
  if o is null then raise exception 'shop_save not found'; end if;

  n := (length(o) - length(replace(o, 'lang = case when coalesce(p_shop->>''lang'','''') in (''ar'',''en'') then p_shop->>''lang'' else lang end,', ''))) / length('lang = case when coalesce(p_shop->>''lang'','''') in (''ar'',''en'') then p_shop->>''lang'' else lang end,');
  if n <> 1 then raise exception 'shop_save: lang line found % times', n; end if;
  o := replace(o, 'lang = case when coalesce(p_shop->>''lang'','''') in (''ar'',''en'') then p_shop->>''lang'' else lang end,',
    'lang = case when coalesce(p_shop->>''lang'','''') in (''ar'',''en'') then p_shop->>''lang'' else lang end,'
    || ' name_en = case when p_shop ? ''name_en'' then nullif(p_shop->>''name_en'','''') else name_en end,'
    || ' tagline_en = case when p_shop ? ''tagline_en'' then nullif(p_shop->>''tagline_en'','''') else tagline_en end,'
    || ' address_en = case when p_shop ? ''address_en'' then nullif(p_shop->>''address_en'','''') else address_en end,'
    || ' hours_en = case when p_shop ? ''hours_en'' then nullif(p_shop->>''hours_en'','''') else hours_en end,');

  execute o;
end $mig$;
