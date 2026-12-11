-- اتطبق على المشروع qsowtwpnpgbvfhdpeeox يوم 2026-12-11 ٢٠:٤٢ بتوقيت القاهرة.
-- الإثبات بعد التنفيذ: عدّاد الدقيقة شغال (٣ كتابات)، سقف النوع بيرفض (true ثم false)،
-- والترجر على rental_bookings عدّى كتابة عادية ورفض التانية بـ 53400 'busy: too many writes right now'،
-- والتنضيف: صفر صفوف متبقية وصفر صفوف سقف، والتريجرات ٣.
-- سقف عام لكل الكتابة من غير تسجيل دخول (2026-12-11)
-- المشكلة: الحدود الحالية لكل محل لوحده (٦٠ حجز/ساعة، ٣٠٠ طلب/ساعة)، فطوفان على محل
-- واحد بيستهلك الداتابيز ويأثر على كل المحلات التانية. مفيش سقف عام.
-- الحل: عدّاد دقيقة واحد لكل الكتابة اللي جاية من غير تسجيل دخول، وترجر على جداول
-- الحجز والطلب والإيجار بيرفض لما المعدل يعدي السقف.
-- كله إضافي: جدولين جديدين + دالتين + ترجرات. الرجوع = drop trigger + drop table.
-- السقف الافتراضي ٩٠٠ كتابة في الدقيقة (١٥ في الثانية) — أعلى بكتير من أي استخدام حقيقي،
-- وبيتقري من write_guard_cap لو فيه صف للنوع ده أو صف 'all'.

begin;

create table if not exists public.write_guard (
  minute timestamptz primary key,
  n integer not null default 0
);
create table if not exists public.write_guard_cap (
  kind text primary key,
  cap integer not null check (cap > 0)
);

alter table public.write_guard enable row level security;
alter table public.write_guard_cap enable row level security;
revoke all on public.write_guard from anon, authenticated;
revoke all on public.write_guard_cap from anon, authenticated;

create or replace function public.rs_write_hit(p_kind text)
returns boolean
language plpgsql
security definer
set search_path to 'public'
as $fn$
declare v_min timestamptz := date_trunc('minute', now()); v_n int; v_cap int;
begin
  select coalesce((select cap from write_guard_cap where kind = p_kind),
                  (select cap from write_guard_cap where kind = 'all'),
                  900) into v_cap;
  insert into write_guard(minute, n) values (v_min, 1)
    on conflict (minute) do update set n = write_guard.n + 1
    returning n into v_n;
  if v_n = 1 then
    delete from write_guard where minute < v_min - interval '15 minutes';
  end if;
  return v_n <= v_cap;
end $fn$;
revoke all on function public.rs_write_hit(text) from public, anon, authenticated;

create or replace function public.rs_write_guard()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $fn$
begin
  if not public.rs_write_hit(tg_table_name) then
    raise exception 'busy: too many writes right now' using errcode = '53400';
  end if;
  return new;
end $fn$;
revoke all on function public.rs_write_guard() from public, anon, authenticated;

drop trigger if exists rs_write_guard on public.bookings;
create trigger rs_write_guard before insert on public.bookings
  for each row execute function public.rs_write_guard();

drop trigger if exists rs_write_guard on public.orders;
create trigger rs_write_guard before insert on public.orders
  for each row execute function public.rs_write_guard();

drop trigger if exists rs_write_guard on public.rental_bookings;
create trigger rs_write_guard before insert on public.rental_bookings
  for each row execute function public.rs_write_guard();

commit;

select 'guard installed' as result,
  (select count(*) from pg_trigger where tgname = 'rs_write_guard') as triggers;
