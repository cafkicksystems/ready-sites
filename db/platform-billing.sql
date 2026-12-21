-- Platform billing: the subscription a shop owner pays us by InstaPay transfer.
--
-- The shop-level version of this already exists (db/payments-manual.sql): a customer pays
-- outside the site, uploads a receipt, and the order waits for the owner's yes/no. This is the
-- same shape one level up: the shop owner pays the platform, uploads the screenshot, and the
-- request waits in our console until we confirm the money arrived.
--
-- Price and period are per shop, set by us in the console: shops are not alike, and the same
-- shop can change plan or get an offer without a code change. A shop with no price set is not
-- payable, so it is not open.
--
-- Additive on purpose. Nothing changes for an existing shop: a shop is only held to a
-- subscription when its own sub_required is true, and that is set at creation time only while
-- the platform switch require_payment is on. Flipping the switch back off makes every shop
-- behave exactly as it does today.
--
-- One definition of "live": public.shop_paid_ok(), which db/shop-ready-payment-gate.sql created
-- with a TODO and shop_index already calls. This file fills it in. The order gate, the storefront
-- and the sitemap all read that same answer, so "ready" cannot drift into two versions.
begin;

/* ------------------------------------------------------------------ settings */
-- Only the payment details live here. Price and period belong to the shop (below).
insert into settings(key, value)
select 'billing', jsonb_build_object(
  'instapay_handle', '01120087446',  -- the starting value he gave; editable in the console
  'instapay_name',  '',
  'vodafone_handle','',
  'require_payment', false,          -- the platform switch: are new self-serve shops held for payment?
  'note', '')
where not exists (select 1 from settings where key = 'billing');

/* ------------------------------------------------------------------ who is the platform owner */
-- Empty at install time. No address is baked into the code: the first admin is one insert
-- in the SQL editor (see docs/platform-billing.md), and the console refuses everyone until then.
create table if not exists public.platform_admins (
  email text primary key,
  note text not null default '',
  created_at timestamptz not null default now()
);
alter table public.platform_admins enable row level security;
revoke all on public.platform_admins from public, anon, authenticated;

create or replace function public.is_platform_admin()
returns boolean language sql stable security definer set search_path to 'public' as $f$
  select coalesce(lower(nullif(auth.jwt() ->> 'email', '')) in
                  (select lower(email) from public.platform_admins), false);
$f$;
revoke all on function public.is_platform_admin() from public, anon;
grant execute on function public.is_platform_admin() to authenticated;

/* ------------------------------------------------------------------ subscription on the shop */
alter table public.shops add column if not exists sub_required boolean not null default false;
alter table public.shops add column if not exists sub_price numeric(10,2);
alter table public.shops add column if not exists sub_period_days integer;
alter table public.shops add column if not exists sub_started_at timestamptz;
alter table public.shops add column if not exists sub_expires_at timestamptz;
alter table public.shops add column if not exists sub_suspended_at timestamptz;
alter table public.shops add column if not exists sub_suspended_note text not null default '';

-- A new shop is marked subscription-required at insert time if the switch is on then.
-- A trigger instead of editing shop_create: the create path belongs to another change in
-- flight, and this way the rule survives whatever that change does to the function.
create or replace function public.rs_shop_billing_default() returns trigger
language plpgsql security definer set search_path to 'public' as $f$
declare v_on boolean;
begin
  if tg_op = 'INSERT' and not coalesce(new.sub_required, false) then
    select coalesce((value->>'require_payment')::boolean, false) into v_on
      from settings where key = 'billing';
    if coalesce(v_on, false) then new.sub_required := true; end if;
  end if;
  return new;
end $f$;
revoke all on function public.rs_shop_billing_default() from public, anon, authenticated;
drop trigger if exists rs_shop_billing_default on public.shops;
create trigger rs_shop_billing_default before insert on public.shops
  for each row execute function public.rs_shop_billing_default();

/* The payment half of "ready", and the only place it lives. db/shop-ready-payment-gate.sql
   introduced this function with a TODO and shop_index already calls it; this file fills it in.
   Everything else that asks "may this shop sell / be indexed" asks this same function, so the
   site can never hold two opinions about a shop.

   Running out of paid time does NOT close a shop by itself: it flags for attention in the
   console and we decide. Only an explicit suspension closes it. */
CREATE OR REPLACE FUNCTION public.shop_paid_ok(p_slug text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((
    select case
      when coalesce(s.is_demo, false) then true
      when s.sub_suspended_at is not null then false
      when not coalesce(s.sub_required, false) then true
      else (s.sub_started_at is not null)
    end
    from shops s where s.slug = p_slug or lower(s.handle) = lower(p_slug) limit 1), false);
$function$;
/* the storefront reads this answer with the public key, so anon must be able to call it */
revoke all on function public.shop_paid_ok(text) from public;
grant execute on function public.shop_paid_ok(text) to anon, authenticated;

/* Payment requests (declared before the functions that read them). */
create table if not exists public.shop_payments (
  id bigint generated always as identity primary key,
  shop_slug text not null,
  user_id uuid,
  method text not null default 'instapay',
  amount numeric(10,2) not null default 0,       -- the price shown to him when he paid
  period_days integer not null default 30,       -- the period set for that shop at that moment
  approved_amount numeric(10,2),                 -- what we recorded on approval
  proof_path text not null default '',
  note text not null default '',
  state text not null default 'pending' check (state in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by text not null default '',
  review_note text not null default '',
  starts_at timestamptz,
  expires_at timestamptz
);
-- the column above is new; an older row set keeps working without it
alter table public.shop_payments add column if not exists approved_amount numeric(10,2);
create index if not exists shop_payments_shop_idx on public.shop_payments(shop_slug, created_at desc);
create index if not exists shop_payments_state_idx on public.shop_payments(state, created_at desc);
alter table public.shop_payments enable row level security;
revoke all on public.shop_payments from public, anon, authenticated;

/* What the payment page and the storefront are allowed to know. The payment details are the
   platform's own, and they are meant to be shown to a customer, so they come back here too. */
create or replace function public.shop_billing_state(p_slug text)
returns jsonb language sql stable security definer set search_path to 'public' as $f$
  select jsonb_build_object(
    'slug', s.slug,
    'live', public.shop_paid_ok(s.slug),
    'required', coalesce(s.sub_required, false),
    'suspended', s.sub_suspended_at is not null,
    'suspend_note', s.sub_suspended_note,
    'price', s.sub_price,
    'period_days', s.sub_period_days,
    'started_at', s.sub_started_at,
    'expires_at', s.sub_expires_at,
    'expired', (s.sub_expires_at is not null and s.sub_expires_at <= now()),
    'pending', exists (select 1 from shop_payments p where p.shop_slug = s.slug and p.state = 'pending'),
    'pay', (select jsonb_build_object(
              'instapay_handle', coalesce(v->>'instapay_handle',''),
              'instapay_name',   coalesce(v->>'instapay_name',''),
              'vodafone_handle', coalesce(v->>'vodafone_handle',''),
              'note',            coalesce(v->>'note',''))
            from (select coalesce((select value from settings where key='billing'),'{}'::jsonb) as v) x))
  from shops s where s.slug = p_slug or lower(s.handle) = lower(p_slug) limit 1;
$f$;
revoke all on function public.shop_billing_state(text) from public;
grant execute on function public.shop_billing_state(text) to anon, authenticated;

/* ------------------------------------------------------------------ payment requests */


/* The screenshot is someone's payment proof: private bucket, one folder per shop. */
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('billing', 'billing', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists billing_insert_own_shop on storage.objects;
create policy billing_insert_own_shop on storage.objects for insert to authenticated
with check (
  bucket_id = 'billing'
  and exists (select 1 from public.shops s
              where s.slug = split_part(storage.objects.name, '/', 1) and s.owner_user = auth.uid())
  and lower(storage.extension(storage.objects.name)) in ('jpg','jpeg','png','webp')
);

drop policy if exists billing_read on storage.objects;
create policy billing_read on storage.objects for select to authenticated
using (
  bucket_id = 'billing' and (
    public.is_platform_admin()
    or exists (select 1 from public.shops s
               where s.slug = split_part(storage.objects.name, '/', 1) and s.owner_user = auth.uid())
  )
);

drop policy if exists billing_delete_admin on storage.objects;
create policy billing_delete_admin on storage.objects for delete to authenticated
using (bucket_id = 'billing' and public.is_platform_admin());

/* ------------------------------------------------------------------ reading the settings */
create or replace function public.billing_public()
returns jsonb language sql stable security definer set search_path to 'public' as $f$
  select jsonb_build_object(
    'instapay_handle', coalesce(v->>'instapay_handle', ''),
    'instapay_name',   coalesce(v->>'instapay_name', ''),
    'vodafone_handle', coalesce(v->>'vodafone_handle', ''),
    'note',            coalesce(v->>'note', ''))
  from (select coalesce((select value from settings where key = 'billing'), '{}'::jsonb) as v) x;
$f$;
revoke all on function public.billing_public() from public;
grant execute on function public.billing_public() to anon, authenticated;

create or replace function public.platform_whoami()
returns jsonb language sql stable security definer set search_path to 'public' as $f$
  select jsonb_build_object('admin', public.is_platform_admin(),
                            'email', coalesce(auth.jwt() ->> 'email', ''));
$f$;
revoke all on function public.platform_whoami() from public, anon;
grant execute on function public.platform_whoami() to authenticated;

/* auth.users is not readable by every role; the console shows the owner's email when it can
   read it and an empty string when it cannot, instead of failing the whole page. */
create or replace function public.platform_owner_email(p_uid uuid)
returns text language plpgsql stable security definer set search_path to 'public' as $f$
declare v text;
begin
  if p_uid is null then return ''; end if;
  begin
    select email into v from auth.users where id = p_uid;
  exception when others then v := null;
  end;
  return coalesce(v, '');
end $f$;
revoke all on function public.platform_owner_email(uuid) from public, anon;
grant execute on function public.platform_owner_email(uuid) to authenticated;

/* ------------------------------------------------------------------ the owner's side */
create or replace function public.shop_payment_create(p_slug text, p_method text default 'instapay',
  p_proof_path text default '', p_note text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare s shops; v_id bigint; v_path text;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if not found then return jsonb_build_object('ok',false,'error','auth'); end if;
  if s.retired_at is not null or s.erase_pending then return jsonb_build_object('ok',false,'error','closed'); end if;
  /* السعر والمدة بيتقروا من المحل في اللحظة دي، وبيتسجلوا مع الطلب: عشان اللي يتقبل
     يبقى هو الرقم اللي العميل شافه ودفع عليه، مش رقم اتغير بعدها */
  if coalesce(s.sub_price, 0) <= 0 then return jsonb_build_object('ok',false,'error','no_price'); end if;
  if exists (select 1 from shop_payments where shop_slug = s.slug and state = 'pending'
               and created_at > now() - interval '2 minutes') then
    return jsonb_build_object('ok',false,'error','slow');
  end if;
  v_path := nullif(trim(coalesce(p_proof_path,'')), '');
  if v_path is not null and split_part(v_path, '/', 1) <> s.slug then
    return jsonb_build_object('ok',false,'error','path');
  end if;
  insert into shop_payments(shop_slug, user_id, method, amount, period_days, proof_path, note)
  values (s.slug, auth.uid(), left(coalesce(nullif(trim(p_method),''),'instapay'), 20),
          s.sub_price, coalesce(s.sub_period_days, 30), coalesce(v_path,''), left(coalesce(p_note,''), 300))
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id,'amount',s.sub_price,'period_days',coalesce(s.sub_period_days,30));
end $f$;
revoke all on function public.shop_payment_create(text,text,text,text) from public, anon;
grant execute on function public.shop_payment_create(text,text,text,text) to authenticated;

create or replace function public.shop_payments_mine(p_slug text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare s shops;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if not found then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok', true,
    'billing', public.shop_billing_state(s.slug),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', p.id, 'state', p.state, 'method', p.method, 'amount', p.amount,
        'period_days', p.period_days, 'note', p.note, 'created_at', p.created_at,
        'review_note', p.review_note, 'starts_at', p.starts_at, 'expires_at', p.expires_at)
        order by p.id desc)
      from (select * from shop_payments where shop_slug = s.slug order by id desc limit 20) p), '[]'::jsonb));
end $f$;
revoke all on function public.shop_payments_mine(text) from public, anon;
grant execute on function public.shop_payments_mine(text) to authenticated;

/* ------------------------------------------------------------------ the platform side */
create or replace function public.platform_billing_get()
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok',true,'billing',public.billing_public(),
    'require_payment', coalesce((select (value->>'require_payment')::boolean from settings where key='billing'), false));
end $f$;
revoke all on function public.platform_billing_get() from public, anon;
grant execute on function public.platform_billing_get() to authenticated;

create or replace function public.billing_set(p jsonb)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v jsonb; v_req boolean;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  select coalesce((select value from settings where key='billing'), '{}'::jsonb) into v;
  v_req := case when jsonb_typeof(p->'require_payment') = 'boolean'
                then (p->>'require_payment')::boolean
                else coalesce((v->>'require_payment')::boolean, false) end;
  v := v || jsonb_build_object(
    'instapay_handle', left(coalesce(p->>'instapay_handle', v->>'instapay_handle',''), 60),
    'instapay_name',   left(coalesce(p->>'instapay_name',   v->>'instapay_name',''), 80),
    'vodafone_handle', left(coalesce(p->>'vodafone_handle', v->>'vodafone_handle',''), 60),
    'require_payment', v_req,
    'note', left(coalesce(p->>'note', v->>'note',''), 400));
  update settings set value = v where key = 'billing';
  if not found then insert into settings(key, value) values ('billing', v); end if;
  return jsonb_build_object('ok',true,'billing',v);
end $f$;
revoke all on function public.billing_set(jsonb) from public, anon;
grant execute on function public.billing_set(jsonb) to authenticated;

create or replace function public.platform_payments(p_state text default 'pending')
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_state text;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  v_state := case when p_state in ('pending','approved','rejected') then p_state else 'pending' end;
  return jsonb_build_object('ok', true,
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', p.id, 'shop_slug', p.shop_slug, 'shop_name', s.name, 'handle', s.handle,
        'owner_email', public.platform_owner_email(p.user_id), 'owner_phone', s.phone,
        'method', p.method, 'amount', p.amount, 'period_days', p.period_days,
        'approved_amount', p.approved_amount,
        'shop_price', s.sub_price, 'shop_period_days', s.sub_period_days,
        'note', p.note, 'proof_path', p.proof_path, 'state', p.state, 'created_at', p.created_at,
        'reviewed_at', p.reviewed_at, 'review_note', p.review_note,
        'starts_at', p.starts_at, 'expires_at', p.expires_at,
        'sub_expires_at', s.sub_expires_at, 'suspended', s.sub_suspended_at is not null)
        order by p.id desc)
      from (select * from shop_payments where state = v_state order by id desc limit 200) p
      left join shops s on s.slug = p.shop_slug), '[]'::jsonb),
    'counts', jsonb_build_object(
      'pending', (select count(*) from shop_payments where state='pending'),
      'approved', (select count(*) from shop_payments where state='approved'),
      'rejected', (select count(*) from shop_payments where state='rejected')));
end $f$;
revoke all on function public.platform_payments(text) from public, anon;
grant execute on function public.platform_payments(text) to authenticated;

/* Approve or reject. The approval records the amount that was shown to the customer when he
   paid (the request's own snapshot), not whatever the shop's price happens to be now; the
   console warns when the two differ, and can pass an explicit amount and period when the two
   really did change hands. The period starts now (or when the current one ends, if he renewed
   early) and the end date is computed from it. */
create or replace function public.platform_payment_review(p_id bigint, p_ok boolean,
  p_note text default '', p_period_days int default null, p_amount numeric default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare p shop_payments; s shops; v_days int; v_base timestamptz; v_end timestamptz; v_amount numeric;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into p from shop_payments where id = p_id for update;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if p.state <> 'pending' then return jsonb_build_object('ok',false,'error','done'); end if;
  select * into s from shops where slug = p.shop_slug for update;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  if not coalesce(p_ok, false) then
    update shop_payments set state='rejected', reviewed_at=now(),
      reviewed_by=coalesce(auth.jwt()->>'email',''), review_note=left(coalesce(p_note,''),300)
      where id = p.id;
    return jsonb_build_object('ok',true,'state','rejected');
  end if;
  v_days := greatest(1, least(3650, coalesce(p_period_days, p.period_days, s.sub_period_days, 30)));
  v_amount := greatest(0, coalesce(p_amount, p.amount, s.sub_price, 0));
  v_base := greatest(now(), coalesce(s.sub_expires_at, now()));
  v_end  := v_base + (v_days || ' days')::interval;
  update shop_payments set state='approved', reviewed_at=now(),
    reviewed_by=coalesce(auth.jwt()->>'email',''), review_note=left(coalesce(p_note,''),300),
    period_days = v_days, approved_amount = v_amount, starts_at = v_base, expires_at = v_end
    where id = p.id;
  update shops set sub_required = true,
    sub_started_at = coalesce(sub_started_at, v_base),
    sub_expires_at = v_end,
    sub_suspended_at = null, sub_suspended_note = '', updated_at = now()
    where slug = s.slug;
  return jsonb_build_object('ok',true,'state','approved','starts_at',v_base,'expires_at',v_end,
    'amount',v_amount,'period_days',v_days);
end $f$;
revoke all on function public.platform_payment_review(bigint,boolean,text,int,numeric) from public, anon;
grant execute on function public.platform_payment_review(bigint,boolean,text,int,numeric) to authenticated;

create or replace function public.platform_shops(p_query text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare q text;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  q := '%' || lower(coalesce(trim(p_query), '')) || '%';
  return jsonb_build_object('ok', true,
    'rows', coalesce((select jsonb_agg(x order by x->>'created_at' desc)
      from (
        select jsonb_build_object(
          'slug', s.slug, 'handle', s.handle, 'name', s.name,
          'owner_email', public.platform_owner_email(s.owner_user), 'phone', s.phone,
          'created_at', s.created_at, 'required', s.sub_required,
          'price', s.sub_price, 'period_days', s.sub_period_days,
          'started_at', s.sub_started_at, 'expires_at', s.sub_expires_at,
          'suspended', s.sub_suspended_at is not null, 'suspend_note', s.sub_suspended_note,
          'retired', s.retired_at is not null, 'demo', coalesce(s.is_demo,false),
          'live', public.shop_paid_ok(s.slug),
          'pending', (select count(*) from shop_payments p where p.shop_slug = s.slug and p.state='pending'),
          /* محتاج نظرة: مدة خلصت أو في طلب مستني */
          'attention', ((s.sub_expires_at is not null and s.sub_expires_at <= now())
                        or coalesce(s.sub_required, false) and coalesce(s.sub_price, 0) <= 0
                        or exists (select 1 from shop_payments p where p.shop_slug = s.slug and p.state='pending'))
        ) as x
        from shops s
        where s.owner_user is not null
          and (q = '%%' or lower(coalesce(s.name,'')) like q or lower(coalesce(s.handle,'')) like q
               or coalesce(s.phone,'') like q)
        order by s.created_at desc limit 200) t), '[]'::jsonb));
end $f$;
revoke all on function public.platform_shops(text) from public, anon;
grant execute on function public.platform_shops(text) to authenticated;

/* The price and period for one shop. 0 or null means "no price yet": not payable, not open. */
create or replace function public.platform_shop_price(p_slug text, p_price numeric, p_period_days int)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set
    sub_price = case when coalesce(p_price,0) > 0 then p_price end,
    sub_period_days = case when coalesce(p_price,0) > 0 then greatest(1, least(3650, coalesce(p_period_days,30))) end,
    updated_at = now()
    where slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  return jsonb_build_object('ok',true,'price',p_price,'period_days',p_period_days);
end $f$;
revoke all on function public.platform_shop_price(text,numeric,int) from public, anon;
grant execute on function public.platform_shop_price(text,numeric,int) to authenticated;

create or replace function public.platform_shop_suspend(p_slug text, p_suspend boolean, p_note text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  if not exists (select 1 from shops where slug = p_slug) then return jsonb_build_object('ok',false,'error','shop'); end if;
  update shops set sub_suspended_at = case when coalesce(p_suspend,false) then now() end,
    sub_suspended_note = case when coalesce(p_suspend,false) then left(coalesce(p_note,''),300) else '' end,
    updated_at = now()
    where slug = p_slug;
  return jsonb_build_object('ok',true,'suspended',coalesce(p_suspend,false));
end $f$;
revoke all on function public.platform_shop_suspend(text,boolean,text) from public, anon;
grant execute on function public.platform_shop_suspend(text,boolean,text) to authenticated;

/* Give days by hand (a favour, a fix after a mistake) without inventing a payment row. */
create or replace function public.platform_shop_grant(p_slug text, p_days int)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare s shops; v_base timestamptz; v_end timestamptz; v_days int;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug for update;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  v_days := greatest(1, least(3650, coalesce(p_days, 30)));
  v_base := greatest(now(), coalesce(s.sub_expires_at, now()));
  v_end := v_base + (v_days || ' days')::interval;
  update shops set sub_required = true, sub_started_at = coalesce(sub_started_at, v_base),
    sub_expires_at = v_end, sub_suspended_at = null, sub_suspended_note = '', updated_at = now()
    where slug = s.slug;
  return jsonb_build_object('ok',true,'expires_at',v_end);
end $f$;
revoke all on function public.platform_shop_grant(text,int) from public, anon;
grant execute on function public.platform_shop_grant(text,int) to authenticated;

create or replace function public.platform_shop_required(p_slug text, p_required boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set sub_required = coalesce(p_required,false), updated_at = now() where slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  return jsonb_build_object('ok',true,'required',coalesce(p_required,false));
end $f$;
revoke all on function public.platform_shop_required(text,boolean) from public, anon;
grant execute on function public.platform_shop_required(text,boolean) to authenticated;

/* ------------------------------------------------------------------ enforcement */

/* Orders, bookings, rentals and site requests: a suspended or never-paid shop takes none.
   Same trigger as before, one extra condition, so nothing can slip past by calling the
   functions directly. */
create or replace function public.rs_require_accepting_shop() returns trigger
language plpgsql security definer set search_path to 'public' as $f$
declare s shops; k text;
begin
  k := case when tg_table_name = 'site_requests' then to_jsonb(new)->>'shop_slug' else to_jsonb(new)->>'slug' end;
  select * into s from shops where slug = k or lower(handle) = lower(coalesce(k,'')) limit 1 for share;
  if found and (s.retired_at is not null or s.erase_pending or not public.shop_paid_ok(s.slug)) then
    raise exception 'Shop is closed to new requests' using errcode = '23514';
  end if;
  return new;
end $f$;
revoke all on function public.rs_require_accepting_shop() from public, anon, authenticated;

/* The storefront's own gate reads the same rule. */
create or replace function public.order_gate_open(p_slug text)
returns boolean language sql stable security definer set search_path to 'public' as $f$
  select coalesce((
    select case
      when s.retired_at is not null or s.erase_pending then false
      when s.is_demo then true
      when s.owner_user is null then false
      when s.slug in ('caf-f5ed2', 'shop-165e9') then true
      else length(regexp_replace(coalesce(s.phone, ''), '[^0-9]', '', 'g')) >= 8
       and regexp_replace(coalesce(s.phone, ''), '[^0-9]', '', 'g') <> '01000000000'
    end
    from shops s
    where s.slug = p_slug or s.handle = p_slug
    limit 1
  ), false)
  and public.shop_paid_ok(p_slug);
$f$;

/* The sitemap is not touched here: db/shop-ready-payment-gate.sql owns shop_index and it
   already calls public.shop_paid_ok(), which is now real. One definition, one caller. */

commit;
