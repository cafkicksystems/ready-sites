/* order-caps-message: السقفين اللي جوه order_create (300 أوردر/ساعة للمحل، و6 أوردرات/10 دقايق
   لنفس الرقم) كانوا بيرجعوا null في صمت، فالعميل يشوف رسالة عامة ("حاجة اتغيرت، جرب تاني") ومش
   يعرف يعمل إيه. الدالة دي بتحسب نفس السقفين الأول وبترجع خطأ مفهوم: busy + kind + retry،
   وبتسجّل المحاولة في order_blocked عشان المالك يشوف إنها حصلت.
   order_create نفسه ما اتغيرش، فأي صفحة قديمة متخزنة عند عميل لسه شغالة على السلوك القديم. */

create table if not exists public.order_blocked (
  id bigserial primary key,
  slug text not null,
  kind text not null,
  at timestamptz not null default now()
);
create index if not exists order_blocked_lookup on public.order_blocked (slug, at desc);
alter table public.order_blocked enable row level security;
revoke all on public.order_blocked from anon, authenticated;

/* المالك بس: كام محاولة اتقفلت في آخر 24 ساعة لمحله */
create or replace function public.shop_blocked_count(p_slug text)
 returns int
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare n int;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return -1;
  end if;
  select count(*) into n from order_blocked where slug = p_slug and now() - interval '24 hours' < at;
  return n;
end $function$;
grant execute on function public.shop_blocked_count(text) to authenticated;

create or replace function public.order_create_checked(
  p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb,
  p_pickup boolean default false, p_area text default null, p_when timestamptz default null,
  p_coupon text default null, p_pay_method text default 'cash', p_mode text default null,
  p_table text default null)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_shop int; v_phone int;
begin
  select count(*) into v_shop from orders where slug = p_slug and now() - interval '1 hour' < created_at;
  if 300 <= v_shop then
    delete from order_blocked where at < now() - interval '7 days';
    insert into order_blocked(slug, kind) values (p_slug, 'shop');
    return jsonb_build_object('ok', false, 'error', 'busy', 'kind', 'shop', 'retry', 3600);
  end if;
  select count(*) into v_phone from orders
   where slug = p_slug and phone = left(coalesce(trim(p_phone), ''), 30)
     and now() - interval '10 minutes' < created_at;
  if 6 <= v_phone then
    delete from order_blocked where at < now() - interval '7 days';
    insert into order_blocked(slug, kind) values (p_slug, 'phone');
    return jsonb_build_object('ok', false, 'error', 'busy', 'kind', 'phone', 'retry', 600);
  end if;
  return public.order_create(p_slug, p_customer, p_phone, p_address, p_notes, p_items, p_pickup,
                             p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $function$;
grant execute on function public.order_create_checked(text, text, text, text, text, jsonb, boolean, text, timestamp with time zone, text, text, text, text) to anon, authenticated;
