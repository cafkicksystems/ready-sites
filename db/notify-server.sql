-- تنبيه صاحب المحل من السيرفر: الطلب أو الحجز بيفتح التنبيه بنفسه، مش متصفح العميل.
create table if not exists public.push_send_log(
  kind text not null check (kind in ('order','booking')),
  row_id bigint not null,
  sent_at timestamptz not null default now(),
  primary key (kind, row_id)
);
alter table public.push_send_log enable row level security;
revoke all on public.push_send_log from public, anon, authenticated;

-- صف واحد = تنبيه واحد
create or replace function public.push_claim(p_kind text, p_id bigint) returns boolean
language plpgsql security definer set search_path to 'public' as $$
begin
  if coalesce(p_kind,'') not in ('order','booking') or p_id is null then return false; end if;
  insert into push_send_log(kind,row_id) values (p_kind,p_id) on conflict do nothing;
  return found;
end $$;
revoke all on function public.push_claim(text,bigint) from public;
grant execute on function public.push_claim(text,bigint) to anon, authenticated;

-- اشتراكات المحل لصف واحد، طلب كان أو حجز
create or replace function public.push_targets_row(p_kind text, p_id bigint) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare v_slug text; v_code text; v_subs jsonb;
begin
  if p_kind = 'booking' then
    select b.slug, b.code into v_slug, v_code from bookings b where b.id = p_id;
  else
    select o.slug, o.code into v_slug, v_code from orders o where o.id = p_id;
  end if;
  if v_slug is null then return null; end if;
  select coalesce(jsonb_agg(jsonb_build_object('endpoint',p.endpoint,'p256dh',p.p256dh,'auth',p.auth,'secret',p.secret)),'[]'::jsonb)
    into v_subs from push_subs p where p.slug = v_slug;
  return jsonb_build_object('slug', v_slug, 'code', v_code, 'subs', v_subs);
end $$;
revoke all on function public.push_targets_row(text,bigint) from public;
grant execute on function public.push_targets_row(text,bigint) to anon, authenticated;

create table if not exists public.app_secrets(name text primary key, value text not null);
alter table public.app_secrets enable row level security;
revoke all on public.app_secrets from public, anon, authenticated;

create or replace function public.notify_new_row() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare v_secret text;
        v_kind text := case when tg_table_name = 'bookings' then 'booking' else 'order' end;
begin
  select value into v_secret from app_secrets where name = 'push_secret';
  if v_secret is null then return new; end if;
  begin
    perform net.http_post(
      url := 'https://readysites-eg.pages.dev/api/push-notify',
      headers := jsonb_build_object('Content-Type','application/json','X-Push-Secret',v_secret),
      body := jsonb_build_object('kind',v_kind,'id',new.id),
      timeout_milliseconds := 5000);
  exception when others then null;
  end;
  return new;
end $$;

drop trigger if exists notify_new_order on public.orders;
create trigger notify_new_order after insert on public.orders
  for each row execute function public.notify_new_row();
drop trigger if exists notify_new_booking on public.bookings;
create trigger notify_new_booking after insert on public.bookings
  for each row execute function public.notify_new_row();

-- نفس المفتاح لمتصفح العميل: لو الـ trigger سبق، التنبيه التاني بيتسجّل تكرار ومش بيتبعت
create or replace function public.push_claim_code(p_code text) returns boolean
language plpgsql security definer set search_path to 'public' as $$
declare v_id bigint;
begin
  select o.id into v_id from orders o where upper(o.code) = upper(trim(coalesce(p_code,'')))
    and o.created_at > now() - interval '1 day' order by o.created_at desc limit 1;
  if v_id is null then return true; end if;
  return public.push_claim('order', v_id);
end $$;
revoke all on function public.push_claim_code(text) from public;
grant execute on function public.push_claim_code(text) to anon, authenticated;
