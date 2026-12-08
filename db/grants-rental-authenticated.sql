-- rental_book و rental_public كانوا شغالين للزائر (anon) ومش شغالين للمستخدم المسجّل
-- (authenticated)، فأي نداء بيبعت توكن المستخدم كان بيرجع
-- «permission denied for function rental_book». الواجهة بتستعمل مفتاح anon فيهم،
-- فالمشكلة كانت مستخبية - أي حد بيسجّل دخول ويحجز إيجار كان هيتكسر.
-- الإضافة: منح التنفيذ لـ authenticated، و anon زي ما هو عشان الزائر يكمل حجز.

do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p
           where p.pronamespace='public'::regnamespace and p.proname in ('rental_book','rental_public')
  loop execute format('grant execute on function %s to authenticated', f.sig); end loop;
end $$;
