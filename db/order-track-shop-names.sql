-- صفحة التتبع كانت بتعرض اسم المحل بالعربي حتى في الوضع الإنجليزي،
-- لأن order_track مكانش بيرجّع name_en أصلاً. بنضيفه (وعنوان المحل الإنجليزي) ونستخدمه في الصفحة.

do $$
declare d text; n int;
begin
  select pg_get_functiondef('public.order_track(text,text)'::regprocedure) into d;
  if position('name_en' in d) > 0 then raise notice 'order_track already patched'; return; end if;
  n := (length(d) - length(replace(d, $q$'name',s.name,$q$, ''))) / length($q$'name',s.name,$q$);
  if n <> 1 then raise exception 'order_track: name anchor found % times', n; end if;
  d := replace(d, $q$'name',s.name,$q$, $q$'name',s.name,'name_en',s.name_en,'address_en',s.address_en,$q$);
  execute d;
  raise notice 'order_track patched';
end $$;

select position('name_en' in pg_get_functiondef('public.order_track(text,text)'::regprocedure)) pos;
