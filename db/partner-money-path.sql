begin;

-- مسار الفلوس في لوحة الشريك + حالة انتهاء الاشتراك + توقيع الفاعل في السجل.
-- كل ده على قاعدة الإنتاج بس لما يتراجع ويوافق شهاب على النسخة بالظبط.

-- (١) أعمدة ناقصة
alter table public.shop_payments
  add column if not exists payment_ref  text,
  add column if not exists payer_phone  text,
  add column if not exists proof_sha256 text,
  add column if not exists proof_bytes  integer;
alter table public.platform_admins add column if not exists display_name text;
alter table public.platform_audit  add column if not exists display_name text;
-- انتهاء الخطة بقى حالة محفوظة، مش حساب على الطاير: تمديد التاريخ لوحده ما بيفتحش المحل
alter table public.shops add column if not exists sub_expired_at timestamptz;

-- (٢) تكرار واحد مرفوض على مستوى القاعدة، مش على مستوى الشاشة
create unique index if not exists ux_shop_payments_proof
  on public.shop_payments (proof_sha256) where proof_sha256 is not null;
create unique index if not exists ux_shop_payments_ref
  on public.shop_payments (lower(payment_ref))
  where payment_ref is not null and state <> 'rejected';

-- (٣) سجل باسم الفاعل وقت الفعل (مش اسمه الحالي)
create or replace function public.platform_audit_log(p_action text, p_slug text, p_detail jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare v_email text := lower(coalesce(auth.jwt()->>'email','')); v_name text := '';
begin
  select coalesce(display_name,'') into v_name from platform_admins where lower(email) = v_email;
  insert into platform_audit(at, by_email, display_name, action, shop_slug, detail)
  values (now(), v_email, coalesce(v_name,''), left(coalesce(p_action,''),60), p_slug, coalesce(p_detail,'{}'::jsonb));
end $function$;
revoke all on function public.platform_audit_log(text,text,jsonb) from public, anon, authenticated;


-- (٥) المراجعة: القبول بيبدأ/يمدّد، ومش بيفك أي وقف. فك الوقف فعل صريح لوحده.
create or replace function public.platform_payment_review(p_id bigint, p_ok boolean, p_note text default ''::text,
  p_period_days integer default null, p_amount numeric default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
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
    perform public.platform_audit_log('payment_reject', s.slug,
      jsonb_build_object('id', p.id, 'ref', p.payment_ref, 'note', left(coalesce(p_note,''),300)));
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
  /* sub_expired_at و sub_suspended_at ما بيتلمسوش هنا: الفلوس بتفتح خطة، وفك الوقف قرار تاني */
  update shops set sub_required = true,
    sub_started_at = coalesce(sub_started_at, v_base),
    sub_expires_at = v_end,
    updated_at = now()
    where slug = s.slug;
  perform public.platform_audit_log('payment_accept', s.slug,
    jsonb_build_object('id', p.id, 'ref', p.payment_ref, 'amount', v_amount, 'period_days', v_days, 'expires_at', v_end));
  return jsonb_build_object('ok',true,'state','approved','starts_at',v_base,'expires_at',v_end,
    'amount',v_amount,'period_days',v_days,'still_stopped', (s.sub_expired_at is not null or s.sub_suspended_at is not null));
end $function$;

-- (٦) الوقف اليدوي بيسجل نفسه، وفكه صريح
create or replace function public.platform_shop_suspend(p_slug text, p_suspend boolean, p_note text default ''::text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  if not exists (select 1 from shops where slug = p_slug) then return jsonb_build_object('ok',false,'error','shop'); end if;
  update shops set sub_suspended_at = case when coalesce(p_suspend,false) then now() end,
    sub_suspended_note = case when coalesce(p_suspend,false) then left(coalesce(p_note,''),300) else '' end,
    updated_at = now()
    where slug = p_slug;
  perform public.platform_audit_log(case when coalesce(p_suspend,false) then 'shop_stop' else 'shop_start' end,
    p_slug, jsonb_build_object('note', left(coalesce(p_note,''),300)));
  return jsonb_build_object('ok',true,'suspended',coalesce(p_suspend,false));
end $function$;

-- (٧) فك الوقف: كل سبب لوحده، والفك ما بيفكش السبب التاني
create or replace function public.platform_shop_restore(p_slug text, p_kind text default 'all'::text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare s shops; v_kind text := lower(coalesce(nullif(trim(p_kind),''),'all'));
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug for update;
  if not found then return jsonb_build_object('ok',false,'error','shop'); end if;
  if v_kind not in ('all','manual','expiry') then return jsonb_build_object('ok',false,'error','kind'); end if;
  update shops set
    sub_suspended_at = case when v_kind in ('all','manual') then null else sub_suspended_at end,
    sub_suspended_note = case when v_kind in ('all','manual') then '' else sub_suspended_note end,
    sub_expired_at = case when v_kind in ('all','expiry') then null else sub_expired_at end,
    updated_at = now()
    where slug = p_slug
    returning * into s;
  perform public.platform_audit_log('shop_restore', p_slug, jsonb_build_object('kind', v_kind,
    'manual_left', s.sub_suspended_at is not null, 'expiry_left', s.sub_expired_at is not null));
  return jsonb_build_object('ok',true,'kind',v_kind,
    'manual_stopped', s.sub_suspended_at is not null, 'expired', s.sub_expired_at is not null);
end $function$;

-- (٨) الخطة اللي عدّت بتتحول لوقف محفوظ، مرة واحدة، ومحدش بيمسحه غير الفك الصريح
create or replace function public.platform_apply_expiry()
returns integer language plpgsql security definer set search_path to 'public' as $function$
declare v_n integer; v_slug text;
begin
  /* السجل بيسجّل اللي الحالة اتغيرت فعلاً في التشغيل ده بس. قبل كده كان بيعيد
     قراءة كل محل انتهى في آخر دقيقة، فالتشغيل التاني كان بيكتب سطر تاني لنفس
     المحل — سجل مليان أحداث مش حصلت. */
  v_n := 0;
  for v_slug in
    update shops set sub_expired_at = now(), updated_at = now()
     where coalesce(sub_required,false) and sub_started_at is not null
       and sub_expires_at is not null and sub_expires_at < now()
       and sub_expired_at is null
    returning slug
  loop
    insert into platform_audit(at, by_email, display_name, action, shop_slug, detail)
    values (now(), 'system', 'system', 'plan_expired', v_slug, jsonb_build_object('auto', true));
    v_n := v_n + 1;
  end loop;
  return v_n;
end $function$;

-- (٩) الحالة المدفوعة بتحسب الوقف المنتهي كمان
create or replace function public.shop_paid_ok(p_slug text)
returns boolean language sql stable security definer set search_path to 'public' as $function$
  select coalesce((
    select case
      when coalesce(s.is_demo, false) then true
      when s.sub_suspended_at is not null then false
      when s.sub_expired_at is not null then false
      when coalesce(s.sub_required, false) and s.sub_expires_at is not null and s.sub_expires_at < now() then false
      when not coalesce(s.sub_required, false) then true
      else (s.sub_started_at is not null)
    end
    from shops s where s.slug = p_slug or lower(s.handle) = lower(p_slug) limit 1), false);
$function$;

-- (٩ج) شاشات الشريك: تفاصيل طلب الدفع (المرجع والموبايل والبصمة) وسجل باسم الفاعل
create or replace function public.platform_payment_detail(p_id bigint)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare p shop_payments;
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into p from shop_payments where id = p_id;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok', true,
    'id', p.id, 'shop_slug', p.shop_slug, 'state', p.state,
    'ref', coalesce(p.payment_ref,''), 'phone', coalesce(p.payer_phone,''),
    'sha256', coalesce(p.proof_sha256,''), 'bytes', p.proof_bytes,
    'proof_path', coalesce(p.proof_path,''), 'note', coalesce(p.note,''),
    'amount', p.amount, 'period_days', p.period_days, 'approved_amount', p.approved_amount,
    'created_at', p.created_at, 'reviewed_at', p.reviewed_at, 'reviewed_by', coalesce(p.reviewed_by,''),
    'review_note', coalesce(p.review_note,''), 'starts_at', p.starts_at, 'expires_at', p.expires_at);
end $function$;

create or replace function public.platform_audit_page(p_limit integer default 300)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
begin
  if not public.is_platform_admin() then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok', true,
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'at', a.at, 'by', a.by_email, 'name', coalesce(a.display_name,''),
        'action', a.action, 'shop_slug', a.shop_slug, 'detail', a.detail) order by a.id desc)
      from (select * from platform_audit order by id desc limit greatest(1, least(1000, coalesce(p_limit,300)))) a), '[]'::jsonb));
end $function$;

-- (٩د) معاينة صاحب المحل: المتجر اللي لسه مش منشور ما بيتفتحش لغريب، وصاحبه يشوفه بمفتاحه
create or replace function public.shop_preview_ok(p_slug text, p_key text)
returns boolean language sql stable security definer set search_path to 'public' as $function$
  select coalesce((
    select (coalesce(s.owner_key,'') <> '' and coalesce(p_key,'') = s.owner_key)
    from shops s where s.slug = p_slug or lower(s.handle) = lower(p_slug) limit 1), false);
$function$;
-- (٩هـ) مفتاح المعاينة لصاحب المحل: shop_admin بيشيل owner_key عن قصد،
-- فبنطلعه من هنا لصاحب المحل نفسه بس، عشان يقدر يفتح متجره قبل ما ينشر
create or replace function public.shop_preview_key(p_slug text)
returns text language sql stable security definer set search_path to 'public' as $function$
  select s.owner_key from shops s
   where (s.slug = p_slug or lower(s.handle) = lower(p_slug))
     and s.owner_user = auth.uid()
   limit 1;
$function$;
revoke all on function public.shop_preview_key(text) from public, anon;
grant execute on function public.shop_preview_key(text) to authenticated;

revoke all on function public.shop_preview_ok(text,text) from public, anon, authenticated;
grant execute on function public.shop_preview_ok(text,text) to anon, authenticated;

revoke all on function public.platform_apply_expiry() from public, anon, authenticated;

-- (٩ب) توقيع السيرفر على طلب الدفع: العميل ما يقدرش يعمل صف دفع بنفسه.
-- السر بيتولد جوه القاعدة وقت التطبيق، ويتقرا مرة واحدة ويتحط في بيئة Pages،
-- وعمره ما يدخل الريبو ولا رسالة.
create schema if not exists private;
revoke all on schema private from public;
create table if not exists private.secrets(name text primary key, value text not null, created_at timestamptz default now());

/* pgcrypto مش في نفس المكان في كل قاعدة: في Supabase بيتثبّت في schema اسمه
   extensions، وفي قواعد الاختبار المحلية بيروح لـpublic. النداء غير المؤهّل
   لـhmac أو gen_random_bytes بيشتغل في واحدة ويفشل في التانية — وده اللي وقف
   النشر على القاعدة الحقيقية. الحل: السكيما بتتحدد وقت التشغيل، والنداء دايمًا مؤهّل. */
create or replace function private.pgcrypto_schema()
returns text language sql stable as $fn$
  select coalesce((
    select n.nspname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where p.proname = 'gen_random_bytes' and n.nspname not in ('pg_catalog','information_schema')
     order by (n.nspname = 'extensions') desc, (n.nspname = 'public') desc limit 1), 'public');
$fn$;
revoke all on function private.pgcrypto_schema() from public, anon, authenticated;

create or replace function private.rand_hex(p_bytes integer)
returns text language plpgsql stable as $fn$
declare v text;
begin
  execute format('select encode(%I.gen_random_bytes($1), %L)', private.pgcrypto_schema(), 'hex')
    using p_bytes into v;
  return v;
end $fn$;
revoke all on function private.rand_hex(integer) from public, anon, authenticated;

create or replace function private.hmac_hex(p_key_hex text, p_msg text)
returns text language plpgsql stable as $fn$
declare v text;
begin
  execute format('select encode(%I.hmac(convert_to($1, %L), decode($2, %L), %L), %L)',
                 private.pgcrypto_schema(), 'UTF8', 'hex', 'sha256', 'hex')
    using p_msg, p_key_hex into v;
  return v;
end $fn$;
revoke all on function private.hmac_hex(text,text) from public, anon, authenticated;

insert into private.secrets(name, value)
select 'proof_hmac', private.rand_hex(32)
where not exists (select 1 from private.secrets where name = 'proof_hmac');

create or replace function private.proof_sig(p_slug text, p_sha256 text, p_ref text, p_phone text, p_ts bigint)
returns text language sql stable security definer set search_path to 'public', 'private' as $function$
  /* نفس الصيغة اللي في السيرفر: slug|sha|ref|phone|ts، والمفتاح hex، والناتج hex.
     النداء بيروح لـprivate.hmac_hex اللي بيعرف سكيما pgcrypto وقت التشغيل. */
  select private.hmac_hex(
    (select value from private.secrets where name = 'proof_hmac'),
    coalesce(p_slug,'')||'|'||coalesce(p_sha256,'')||'|'||coalesce(p_ref,'')||'|'||coalesce(p_phone,'')||'|'||coalesce(p_ts,0)::text);
$function$;
revoke all on function private.proof_sig(text,text,text,text,bigint) from public, anon, authenticated;

-- نفس الدالة، بس لازم تيجي موقعة من السيرفر
/* النسخ القديمة بتتشال من القاعدة نفسها، مش بس من الملف.
   التوقيعات اللي شفناها في الكتالوج: أربع أرجومنتس (الأصلية)، وتمانيات (بالبصمة
   بدون توقيع). الاتنين بيشالوا بالاسم، وبعديهم حلقة بتشيل أي overload تاني غير
   الموقّعة — عشان مانكونش بنتمنى إن مفيش غيرهم. */
drop function if exists public.shop_payment_create(text, text, text, text);
drop function if exists public.shop_payment_create(text, text, text, text, text, text, text, integer);

do $drop_legacy$
declare r record;
begin
  for r in
    select p.oid::regprocedure as sig
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = 'shop_payment_create' and p.pronargs <> 10
  loop
    execute 'drop function ' || r.sig;
    raise notice 'dropped legacy overload %', r.sig;
  end loop;
end $drop_legacy$;

create or replace function public.shop_payment_create(p_slug text, p_method text default 'instapay'::text,
  p_proof_path text default ''::text, p_note text default ''::text, p_ref text default ''::text,
  p_phone text default ''::text, p_sha256 text default ''::text, p_bytes integer default null,
  p_ts bigint default 0, p_sig text default ''::text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare s shops; v_id bigint; v_path text; v_ref text; v_hash text; v_phone text; v_want text;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if not found then return jsonb_build_object('ok',false,'error','auth'); end if;
  if s.retired_at is not null or s.erase_pending then return jsonb_build_object('ok',false,'error','closed'); end if;
  if coalesce(s.sub_price, 0) <= 0 then return jsonb_build_object('ok',false,'error','no_price'); end if;
  v_ref := upper(regexp_replace(coalesce(p_ref,''), '\s', '', 'g'));
  if length(v_ref) < 4 then return jsonb_build_object('ok',false,'error','ref'); end if;
  v_phone := regexp_replace(coalesce(p_phone,''), '\D', '', 'g');
  if length(v_phone) < 8 then return jsonb_build_object('ok',false,'error','phone'); end if;
  v_hash := lower(coalesce(p_sha256,''));
  if v_hash !~ '^[0-9a-f]{64}$' then return jsonb_build_object('ok',false,'error','proof'); end if;
  v_path := nullif(trim(coalesce(p_proof_path,'')), '');
  if v_path is null or split_part(v_path, '/', 1) <> s.slug then
    return jsonb_build_object('ok',false,'error','path');
  end if;
  /* التوقيع: لازم من سيرفرنا، وفي آخر عشر دقايق بس */
  if coalesce(p_ts,0) < (extract(epoch from now())::bigint - 600) then
    return jsonb_build_object('ok',false,'error','stale');
  end if;
  v_want := private.proof_sig(s.slug, v_hash, v_ref, v_phone, p_ts);
  if coalesce(p_sig,'') = '' or p_sig <> v_want then
    return jsonb_build_object('ok',false,'error','unsigned');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('pay:' || s.slug, 0));
  if exists (select 1 from shop_payments where proof_sha256 = v_hash) then
    return jsonb_build_object('ok',false,'error','replay');
  end if;
  if exists (select 1 from shop_payments where lower(payment_ref) = lower(v_ref) and state <> 'rejected') then
    return jsonb_build_object('ok',false,'error','ref_used');
  end if;
  if exists (select 1 from shop_payments where shop_slug = s.slug and state = 'pending'
               and created_at > now() - interval '2 minutes') then
    return jsonb_build_object('ok',false,'error','slow');
  end if;
  insert into shop_payments(shop_slug, user_id, method, amount, period_days, proof_path, note,
                            payment_ref, payer_phone, proof_sha256, proof_bytes)
  values (s.slug, auth.uid(), left(coalesce(nullif(trim(p_method),''),'instapay'), 20),
          s.sub_price, coalesce(s.sub_period_days, 30), v_path, left(coalesce(p_note,''), 300),
          v_ref, v_phone, v_hash, p_bytes)
  returning id into v_id;
  perform public.platform_audit_log('payment_request', s.slug,
    jsonb_build_object('id', v_id, 'ref', v_ref, 'amount', s.sub_price, 'period_days', coalesce(s.sub_period_days,30)));
  return jsonb_build_object('ok',true,'id',v_id,'amount',s.sub_price,'period_days',coalesce(s.sub_period_days,30));
end $function$;

-- (٩ح) الصلاحيات الفعلية لكل دالة بيغيّرها الملف ده.
-- Postgres بيدي EXECUTE لـPUBLIC افتراضياً على أي دالة جديدة، فمن غير السطور دي
-- anon (يعني أي حد عنده المفتاح العام) يقدر ينفّذها. الحماية الداخلية موجودة،
-- بس الصلاحية نفسها تتقفل برضه.
revoke all on function public.shop_payment_create(text,text,text,text,text,text,text,integer,bigint,text) from public, anon;
grant execute on function public.shop_payment_create(text,text,text,text,text,text,text,integer,bigint,text) to authenticated;
revoke all on function public.platform_payment_review(bigint,boolean,text,integer,numeric) from public, anon;
grant execute on function public.platform_payment_review(bigint,boolean,text,integer,numeric) to authenticated;
revoke all on function public.platform_payment_detail(bigint) from public, anon;
grant execute on function public.platform_payment_detail(bigint) to authenticated;
revoke all on function public.platform_audit_page(integer) from public, anon;
grant execute on function public.platform_audit_page(integer) to authenticated;
revoke all on function public.platform_shop_suspend(text,boolean,text) from public, anon;
grant execute on function public.platform_shop_suspend(text,boolean,text) to authenticated;
revoke all on function public.platform_shop_restore(text,text) from public, anon;
grant execute on function public.platform_shop_restore(text,text) to authenticated;
revoke all on function public.shop_paid_ok(text) from public;
grant execute on function public.shop_paid_ok(text) to anon, authenticated;

-- (١٠) حد للرفع: قبل كده مفيش حد على السيرفر لعدد مرات الرفع، فمطالب واحد يقدر
-- يملّي التخزين. الحد بيتحسب في القاعدة (مش في المتصفح) وبيتحسب لكل محل ولكل IP.
create table if not exists public.payment_upload_log(
  id bigserial primary key,
  shop_slug text not null,
  ip_hash text,
  at timestamptz not null default now()
);
create index if not exists ix_payment_upload_log_shop on public.payment_upload_log(shop_slug, at);
create index if not exists ix_payment_upload_log_ip on public.payment_upload_log(ip_hash, at);

create or replace function public.payment_upload_gate(p_slug text, p_ip_hash text default ''::text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_shop int; v_ip int;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  if not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  /* العد والحجز خطوتين، فمطالبين في نفس اللحظة ممكن يشوفوا آخر مكان فاضي
     وياخدوه الاتنين. القفل بيتاخد قبل العد وبيفضل لآخر المعاملة، فاللي بيستنى
     بيعد بعد ما التاني حجز. الترتيب ثابت (المحل بعدين الـIP) عشان مايحصلش deadlock. */
  perform pg_advisory_xact_lock(hashtextextended('upl:' || p_slug, 0));
  if coalesce(p_ip_hash,'') <> '' then
    perform pg_advisory_xact_lock(hashtextextended('upl-ip:' || p_ip_hash, 0));
  end if;
  /* الاحتفاظ يوم واحد: السجل ده عدّاد مش أرشيف */
  delete from public.payment_upload_log where at < now() - interval '1 day';
  select count(*) into v_shop from public.payment_upload_log
   where shop_slug = p_slug and at > now() - interval '10 minutes';
  if v_shop >= 6 then
    return jsonb_build_object('ok',false,'error','busy','window','10 minutes','limit',6,'retry_after',600);
  end if;
  if coalesce(p_ip_hash,'') <> '' then
    select count(*) into v_ip from public.payment_upload_log
     where ip_hash = p_ip_hash and at > now() - interval '1 hour';
    if v_ip >= 20 then
      return jsonb_build_object('ok',false,'error','busy','window','1 hour','limit',20,'retry_after',3600);
    end if;
  end if;
  insert into public.payment_upload_log(shop_slug, ip_hash) values (p_slug, nullif(p_ip_hash,''));
  return jsonb_build_object('ok',true,'per_shop',6,'per_ip',20);
end $function$;
revoke all on function public.payment_upload_gate(text,text) from public;
grant execute on function public.payment_upload_gate(text,text) to authenticated;

-- (١٠ب) فحص ما قبل النشر: كل بند باسمه، واللي يفشل بيقول اسمه مش رسالة عامة.
create or replace function public.deploy_preflight()
returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
declare v jsonb := '[]'::jsonb; n int; c int;
begin
  v := v || jsonb_build_object('name','pg_cron','ok',exists(select 1 from pg_extension where extname='pg_cron'),
    'detail', case when exists(select 1 from pg_extension where extname='pg_cron') then 'installed' else 'missing: the expiry job cannot be scheduled' end);

  select count(*) into n from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname='shop_payment_create';
  select count(*) into c from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname='shop_payment_create' and p.pronargs = 10;
  v := v || jsonb_build_object('name','payment_create_single_signed','ok',(n=1 and c=1),
    'detail', n||' definition(s), '||c||' taking the signature');

  select count(*) into n from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname='shop_payment_create' and p.pronargs = 8;
  v := v || jsonb_build_object('name','payment_create_unsigned_absent','ok',(n=0),
    'detail', n||' unsigned definition(s) still present');

  v := v || jsonb_build_object('name','unique_indexes','ok',
    exists(select 1 from pg_indexes where schemaname='public' and indexname='ux_shop_payments_proof')
    and exists(select 1 from pg_indexes where schemaname='public' and indexname='ux_shop_payments_ref'),
    'detail','ux_shop_payments_proof and ux_shop_payments_ref');

  v := v || jsonb_build_object('name','proof_secret','ok',
    exists(select 1 from private.secrets where name='proof_hmac' and value ~ '^[0-9a-f]{64}$'),
    'detail','private.secrets.proof_hmac is a 32-byte hex key');

  v := v || jsonb_build_object('name','expiry_column','ok',
    exists(select 1 from information_schema.columns where table_schema='public' and table_name='shops' and column_name='sub_expired_at'),
    'detail','shops.sub_expired_at');

  v := v || jsonb_build_object('name','no_anon_platform_exec','ok',not exists(
      select 1 from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
      where ns.nspname='public' and p.proname like 'platform\_%'
        and has_function_privilege('anon', p.oid, 'execute')),
    'detail','anon cannot execute platform_* functions');

  return jsonb_build_object('ok', not exists(select 1 from jsonb_array_elements(v) e where (e->>'ok')::boolean is not true),
    'checks', v);
end $function$;
revoke all on function public.deploy_preflight() from public, anon, authenticated;
do $preflight_grant$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.deploy_preflight() to service_role';
  end if;
end $preflight_grant$;

commit;
