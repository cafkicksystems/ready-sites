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

-- (٤) إنشاء طلب الدفع: مرجع التحويل، وموبايل الدافع (خاص)، وبصمة الإيصال
create or replace function public.shop_payment_create(p_slug text, p_method text default 'instapay'::text,
  p_proof_path text default ''::text, p_note text default ''::text, p_ref text default ''::text,
  p_phone text default ''::text, p_sha256 text default ''::text, p_bytes integer default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare s shops; v_id bigint; v_path text; v_ref text; v_hash text; v_phone text;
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
  /* قفل على المحل: طلبين في نفس الثانية ما يعدّوش الاتنين */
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
declare v_n integer;
begin
  with due as (
    update shops set sub_expired_at = now(), updated_at = now()
     where coalesce(sub_required,false) and sub_started_at is not null
       and sub_expires_at is not null and sub_expires_at < now()
       and sub_expired_at is null
    returning slug)
  select count(*) into v_n from due;
  if v_n > 0 then
    insert into platform_audit(at, by_email, display_name, action, shop_slug, detail)
    select now(), 'system', 'system', 'plan_expired', slug, jsonb_build_object('auto', true) from shops
     where sub_expired_at is not null and sub_expired_at > now() - interval '1 minute';
  end if;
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
insert into private.secrets(name, value)
select 'proof_hmac', encode(gen_random_bytes(32), 'hex')
where not exists (select 1 from private.secrets where name = 'proof_hmac');

create or replace function private.proof_sig(p_slug text, p_sha256 text, p_ref text, p_phone text, p_ts bigint)
returns text language sql stable security definer set search_path to 'public', 'private' as $function$
  select encode(hmac(
    convert_to(coalesce(p_slug,'')||'|'||coalesce(p_sha256,'')||'|'||coalesce(p_ref,'')||'|'||coalesce(p_phone,'')||'|'||coalesce(p_ts,0)::text, 'UTF8'),
    decode((select value from private.secrets where name='proof_hmac'), 'hex'), 'sha256'), 'hex');
$function$;
revoke all on function private.proof_sig(text,text,text,text,bigint) from public, anon, authenticated;

-- نفس الدالة، بس لازم تيجي موقعة من السيرفر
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

-- (١٠) فحص الانتهاء كل ربع ساعة
select cron.unschedule('plan-expiry-15m') where exists (select 1 from cron.job where jobname = 'plan-expiry-15m');
select cron.schedule('plan-expiry-15m', '*/15 * * * *', $$select public.platform_apply_expiry()$$);
