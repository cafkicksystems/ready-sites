-- تطبيع رقم الموبايل ومقارنته كامل بدل آخر 4 أرقام
--
-- ليه: booking_track وbooking_cancel وorder_track وreview_create كانوا بيقارنوا
-- right(regexp_replace(phone,'[^0-9]','','g'),4) = right(v_phone,4). يعني اللي عنده كود
-- الحجز وآخر 4 أرقام يقدر يشوف أو يلغي حجز حد تاني، وأي عميل كتب رقمه بصيغة تانية
-- (+20 100 000 0001 بدل 01000000001) كان بيتعامل كأنه شخص مختلف.
--
-- الشكل: norm_phone() بترجع صيغة واحدة (أرقام لاتينية، من غير مسافات، 01xxxxxxxxx)،
-- وعمود phone_norm محسوب في bookings وorders للمراجعة والقراءة، والمقارنة بقت على
-- الرقم الكامل. الرقم اللي المالك أو العميل كتبه زي ما هو في عمود phone — مفيش صف
-- اتغير ولا رقم اتمسح. التراجع: شيل العمودين وارجّع تعريفات الدوال الأربعة من
-- db/live-functions-snapshot.sql (النسخة اللي قبل الملف ده).

create or replace function public.norm_phone(p text) returns text
language sql immutable parallel safe as $f$
  select case
           when d = '' then null
           when d like '0020%' then '0' || substr(d, 5)
           when d like '20%' and length(d) = 12 then '0' || substr(d, 3)
           else d
         end
  from (select regexp_replace(translate(coalesce(p,''),'٠١٢٣٤٥٦٧٨٩','0123456789'),'\D','','g') d) s
$f$;

alter table public.bookings add column if not exists phone_norm text
  generated always as (public.norm_phone(phone)) stored;
alter table public.orders add column if not exists phone_norm text
  generated always as (public.norm_phone(phone)) stored;

do $do$
declare r record; nd text; n int := 0;
begin
  for r in select p.oid, pg_get_functiondef(p.oid) def
             from pg_proc p
            where p.pronamespace = 'public'::regnamespace
              and pg_get_functiondef(p.oid) like '%right(regexp_replace%'
  loop
    nd := r.def;
    nd := replace(nd, $a$right(regexp_replace(phone, '[^0-9]', '', 'g'), 4)$a$, $b$norm_phone(phone)$b$);
    nd := replace(nd, $a$right(v_phone, 4)$a$, $b$norm_phone(v_phone)$b$);
    nd := replace(nd, $a$right(regexp_replace(coalesce(o.phone,''),'\D','','g'), 4)$a$, $b$norm_phone(coalesce(o.phone,''))$b$);
    nd := replace(nd, $a$right(v_ph, 4)$a$, $b$norm_phone(v_ph)$b$);
    if nd <> r.def then execute nd; n := n + 1; end if;
  end loop;
  raise notice 'rewrote %', n;
end $do$;
