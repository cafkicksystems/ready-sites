-- اسم الخدمة الإنجليزي محفوظ على الحجز وقت الحجز
--
-- الحجز سجل: بيجمّد الاسم العربي وقت الحجز (service_name). الاسم الإنجليزي كان بيتقرأ
-- من المنتج وقت العرض، فلو المنتج اتغيّر اسمه بعد الحجز، العميل يشوف اسم تاني غير
-- اللي حجزه. الحل: عمود service_name_en بيتكتب وقت الحجز زي العربي، وbooking_track
-- بيستخدمه، ويرجع للمنتج الحالي للصفوف اللي اتكتبت قبل التغيير، وبعدها للعربي.

alter table public.bookings add column if not exists service_name_en text not null default '';

do $do$
declare r record; nd text;
begin
  for r in select p.oid, pg_get_functiondef(p.oid) def from pg_proc p
            where p.pronamespace='public'::regnamespace and p.proname in ('booking_create','booking_create_multi')
  loop
    nd := r.def;
    nd := replace(nd, $a$insert into bookings(slug,product_id,service_name,$a$, $b$insert into bookings(slug,product_id,service_name,service_name_en,$b$);
    nd := replace(nd, $a$values (p_slug,p_service,left(v_name,120),$a$, $b$values (p_slug,p_service,left(v_name,120),left(coalesce((select name_en from products where id=p_service),''),120),$b$);
    nd := replace(nd, $a$values (p_slug,v_first,left(v_names,200),$a$, $b$values (p_slug,v_first,left(v_names,200),left(coalesce((select name_en from products where id=v_first),''),200),$b$);
    if nd <> r.def then execute nd; end if;
  end loop;
  select pg_get_functiondef(p.oid) into nd from pg_proc p where p.pronamespace='public'::regnamespace and p.proname='booking_track';
  nd := replace(nd, $c$'service_name_en', coalesce((select p.name_en from products p where p.id = b.product_id),''),$c$, $d$'service_name_en', coalesce(nullif(b.service_name_en,''), (select p.name_en from products p where p.id = b.product_id), ''),$d$);
  if nd is not null then execute nd; end if;
end $do$;
