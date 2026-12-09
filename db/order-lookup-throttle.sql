-- Attempt limits on the customer-facing order calls, the same shape bookings already have.
--
-- order_track: counted per shop when the link carries s=, and per phone number when it does not,
-- so a bare lookup is never cheaper than a linked one. The tracking page refreshes itself every
-- 30 seconds, so a read that matches an order is never counted - counting it would lock a
-- customer out of their own order after half an hour. Only attempts that match nothing are
-- counted, which is exactly the guessing traffic.
--
-- order_pay_proof and review_create: counted per order code (not per shop), because both calls
-- already carry the code and a limit there is exact. They are counted only after the code and
-- phone match a real order, so nobody can spend another customer's allowance.
--
-- The counters live in booking_lookup_hits, the table the booking lookups already use. The name
-- is historical: it is this database's counter table for public lookups, with one row per attempt
-- (slug = the key, kind = what the attempt was for).

begin;

create schema if not exists bak;
create table if not exists bak.fn_20261209v3 as
  select p.proname, pg_get_function_identity_arguments(p.oid) as args, pg_get_functiondef(p.oid) as body
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname in ('order_track','order_pay_proof','review_create');

create index if not exists booking_lookup_hits_key_kind_at
  on booking_lookup_hits (slug, kind, at);

create or replace function public.order_track(p_code text, p_phone text, p_slug text default null)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare o orders%rowtype; s shops%rowtype; v_phone text; v_slug text; v_key text; v_kind text; v_hits int;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return null; end if;
  if v_slug is not null then v_kind := 'order'; v_key := v_slug;
  else v_kind := 'order-phone'; v_key := norm_phone(v_phone); end if;

  select * into o from orders
   where upper(code) = upper(trim(p_code))
     and norm_phone(phone) = norm_phone(v_phone)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;

  if o.id is null then
    /* counted only when nothing matched: the page polls a real order, and polling is not guessing */
    select count(*) into v_hits from booking_lookup_hits
      where slug = v_key and kind = v_kind and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (v_key, v_kind);
    return null;
  end if;

  select * into s from shops where slug = o.slug;
  return jsonb_build_object('code',o.code,'status',o.status,'status_at',o.status_at,'status_times',coalesce(o.status_times,'{}'::jsonb),'created_at',o.created_at,
    'total',o.total,'items',o.items,'address',o.address,'fee',o.fee,'area',o.area,'when_text',o.when_text,
    'pay_state',o.pay_state,'pay_method',o.pay_method,'svc_mode',o.svc_mode,'table',o.table_no,'cod_fee',coalesce(o.cod_fee,0),'pay_note',o.pay_note,'has_proof',(o.proof_path <> ''),
    'shop',jsonb_build_object('name',s.name,'name_en',s.name_en,'address_en',s.address_en,'slug',s.slug,'phone',s.phone,'whatsapp',s.whatsapp,'currency',s.currency,'handle',s.handle));
end $function$;

create or replace function public.order_pay_proof(p_code text, p_phone text, p_path text, p_method text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_id bigint; v_slug text; v_state text; v_key text; v_hits int;
begin
  if nullif(trim(p_code),'') is null or nullif(trim(p_phone),'') is null or nullif(trim(p_path),'') is null then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  select id, slug, pay_state into v_id, v_slug, v_state from orders
   where upper(code) = upper(trim(p_code)) and phone = left(trim(p_phone),30) limit 1;
  if v_id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  /* counted per order, and only once the code and phone are known to match */
  v_key := upper(trim(p_code));
  select count(*) into v_hits from booking_lookup_hits
    where slug = v_key and kind = 'pay' and at > now() - interval '1 hour';
  if v_hits >= 10 then return jsonb_build_object('ok',false,'error','busy'); end if;
  delete from booking_lookup_hits where at < now() - interval '2 hours';
  insert into booking_lookup_hits(slug, kind) values (v_key, 'pay');
  if split_part(p_path,'/',1) <> (select code from orders where id = v_id) then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  update orders set pay_method = left(coalesce(p_method,''),20), pay_state = 'awaiting',
    proof_path = left(p_path, 300), status_at = now()
   where id = v_id;
  return jsonb_build_object('ok',true,'id',v_id,'pay_state','awaiting');
end $function$;

create or replace function public.review_create(p_slug text, p_code text, p_phone text, p_rating integer, p_text text default ''::text, p_name text default ''::text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare o orders; v_ph text := regexp_replace(coalesce(p_phone,''),'\D','','g'); v_key text; v_hits int;
begin
  if p_rating is null or p_rating < 1 or p_rating > 5 then return jsonb_build_object('ok',false,'error','rating'); end if;
  select * into o from orders where slug = p_slug and code = upper(trim(coalesce(p_code,''))) limit 1;
  if o.id is null then return jsonb_build_object('ok',false,'error','order'); end if;
  if norm_phone(coalesce(o.phone,'')) <> norm_phone(v_ph) then return jsonb_build_object('ok',false,'error','order'); end if;
  /* counted per order, and only after the order and phone match */
  v_key := upper(trim(coalesce(p_code,'')));
  select count(*) into v_hits from booking_lookup_hits
    where slug = v_key and kind = 'review' and at > now() - interval '1 hour';
  if v_hits >= 10 then return jsonb_build_object('ok',false,'error','busy'); end if;
  delete from booking_lookup_hits where at < now() - interval '2 hours';
  insert into booking_lookup_hits(slug, kind) values (v_key, 'review');
  if coalesce(o.status,'new') <> 'done' then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if exists (select 1 from reviews where slug = p_slug and order_id = o.id) then return jsonb_build_object('ok',false,'error','exists'); end if;
  insert into reviews(slug, order_id, code, phone, name, rating, text)
  values (p_slug, o.id, o.code, left(v_ph, 20), left(coalesce(o.customer,''),120), p_rating, left(coalesce(p_text,''),600));
  return jsonb_build_object('ok',true,'rating',p_rating);
end $function$;

do $check$
declare v text;
begin
  select pg_get_functiondef(p.oid) into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'order_track';
  if v not like '%p_slug%' or v not like '%order-phone%' then
    raise exception 'order_track was not replaced with the counted version';
  end if;
  select pg_get_functiondef(p.oid) into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'order_pay_proof';
  if v not like '%''pay''%' then raise exception 'order_pay_proof was not replaced'; end if;
  select pg_get_functiondef(p.oid) into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'review_create';
  if v not like '%''review''%' then raise exception 'review_create was not replaced'; end if;
end $check$;

commit;
