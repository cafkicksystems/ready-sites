-- بوابة الطلب على السيرفر: محل لسه على رقم القالب مايستقبلش طلب ولا حجز من عميل.
-- ومحل مفتوح للناس ومفيش صاحب يستقبل الطلب مايستقبلش طلب ولا حجز كمان. الديمو مستثنى.
-- القاعدة واحدة في order_gate_open، وكل باب للعميل بينداها قبل أي شغل.
-- مفيش صف بيتغيّر: الدالة بتقرا shops بس، والـ wrappers مش بتلمس بيانات.

create or replace function public.order_gate_open(p_slug text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select case
      when s.is_demo then true
      when s.owner_user is null then false
      when s.slug in ('caf-f5ed2', 'shop-165e9') then true
      else length(regexp_replace(coalesce(s.phone, ''), '[^0-9]', '', 'g')) >= 8
       and regexp_replace(coalesce(s.phone, ''), '[^0-9]', '', 'g') <> '01000000000'
    end
    from shops s
    where s.slug = p_slug or s.handle = p_slug
    limit 1
  ), false);
$$;
revoke all on function public.order_gate_open(text) from public;
grant execute on function public.order_gate_open(text) to anon, authenticated;

-- 1) الطلب: order_create هو اللي بيكتب، و order_create_checked بيدخل عليه بعد حدود المعدل
alter function public.order_create(text, text, text, text, text, jsonb, boolean, text, timestamptz, text, text, text, text)
  rename to order_create_ungated;

create or replace function public.order_create(
  p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb,
  p_pickup boolean, p_area text, p_when timestamptz, p_coupon text, p_pay_method text, p_mode text, p_table text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.order_create_ungated(p_slug, p_customer, p_phone, p_address, p_notes, p_items,
                                     p_pickup, p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $$;
revoke all on function public.order_create_ungated(text, text, text, text, text, jsonb, boolean, text, timestamptz, text, text, text, text) from public, anon, authenticated;
revoke all on function public.order_create(text, text, text, text, text, jsonb, boolean, text, timestamptz, text, text, text, text) from public;
grant execute on function public.order_create(text, text, text, text, text, jsonb, boolean, text, timestamptz, text, text, text, text) to anon, authenticated;

alter function public.order_create_checked(text, text, text, text, text, jsonb, boolean, text, timestamptz, text, text, text, text)
  rename to order_create_checked_ungated;

create or replace function public.order_create_checked(
  p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb,
  p_pickup boolean default false, p_area text default null, p_when timestamptz default null,
  p_coupon text default null, p_pay_method text default 'cash', p_mode text default null, p_table text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  /* البوابة قبل حدود المعدل، عشان محل مقفول مايتكتبلهش صفوف في order_blocked */
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.order_create_checked_ungated(p_slug, p_customer, p_phone, p_address, p_notes, p_items,
                                             p_pickup, p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $$;
revoke all on function public.order_create_checked_ungated(text, text, text, text, text, jsonb, boolean, text, timestamptz, text, text, text, text) from public, anon, authenticated;
revoke all on function public.order_create_checked(text, text, text, text, text, jsonb, boolean, text, timestamptz, text, text, text, text) from public;
grant execute on function public.order_create_checked(text, text, text, text, text, jsonb, boolean, text, timestamptz, text, text, text, text) to anon, authenticated;

-- 2) المواعيد: booking_create بيدخل على booking_create_multi، فالحاجز على الاتنين
alter function public.booking_create_multi(text, jsonb, date, text, text, text, text, text)
  rename to booking_create_multi_ungated;

create or replace function public.booking_create_multi(
  p_slug text, p_services jsonb, p_date date, p_time text, p_staff text,
  p_customer text, p_phone text, p_notes text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.booking_create_multi_ungated(p_slug, p_services, p_date, p_time, p_staff, p_customer, p_phone, p_notes);
end $$;
revoke all on function public.booking_create_multi_ungated(text, jsonb, date, text, text, text, text, text) from public, anon, authenticated;
revoke all on function public.booking_create_multi(text, jsonb, date, text, text, text, text, text) from public;
grant execute on function public.booking_create_multi(text, jsonb, date, text, text, text, text, text) to anon, authenticated;

alter function public.booking_create(text, bigint, date, text, text, text, text, text)
  rename to booking_create_ungated;

create or replace function public.booking_create(
  p_slug text, p_service bigint, p_date date, p_time text, p_staff text,
  p_customer text, p_phone text, p_notes text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.booking_create_ungated(p_slug, p_service, p_date, p_time, p_staff, p_customer, p_phone, p_notes);
end $$;
revoke all on function public.booking_create_ungated(text, bigint, date, text, text, text, text, text) from public, anon, authenticated;
revoke all on function public.booking_create(text, bigint, date, text, text, text, text, text) from public;
grant execute on function public.booking_create(text, bigint, date, text, text, text, text, text) to anon, authenticated;

-- 3) الإيجار: rental_book
alter function public.rental_book(text, bigint, date, date, text, text, text)
  rename to rental_book_ungated;

create or replace function public.rental_book(
  p_slug text, p_unit bigint, p_from date, p_to date, p_customer text, p_phone text, p_notes text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.rental_book_ungated(p_slug, p_unit, p_from, p_to, p_customer, p_phone, p_notes);
end $$;
revoke all on function public.rental_book_ungated(text, bigint, date, date, text, text, text) from public, anon, authenticated;
revoke all on function public.rental_book(text, bigint, date, date, text, text, text) from public;
grant execute on function public.rental_book(text, bigint, date, date, text, text, text) to anon, authenticated;
