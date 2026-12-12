-- Reversible shop closure is separate from the daily orders switch and from erase.
-- Only owners can act; no existing shop rows are closed or erased by this migration.
begin;

alter table public.shops add column if not exists retired_at timestamptz;
alter table public.shops add column if not exists retired_message text not null default '';
alter table public.shops add column if not exists retired_contact boolean not null default false;
alter table public.shops add column if not exists erase_pending boolean not null default false;

-- An erased handle stays reserved. This table has no public access; the RPC returns only
-- a deliberately published notice (or an anonymous closed state).
create table if not exists public.retired_shop_links (
  alias text primary key,
  name text not null default '',
  message text not null default '',
  contact text not null default '',
  lang text not null default 'ar',
  created_at timestamptz not null default now()
);
alter table public.retired_shop_links enable row level security;
revoke all on public.retired_shop_links from public, anon, authenticated;

create or replace function public.retired_shop_contact(p_phone text)
returns text language sql immutable set search_path to 'public' as $f$
  select case when n = '01000000000' or n !~ '^[0-9]{8,15}$' or n ~ '0{6,}$' then '' else n end
  from (select regexp_replace(coalesce(p_phone,''),'[^0-9]','','g') as n) a;
$f$;

create or replace function public.shop_retire_set(p_slug text, p_retire boolean, p_message text default '', p_show_contact boolean default false)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare s shops;
begin
  select * into s from shops where slug=p_slug and owner_user=auth.uid() for update;
  if not found then return jsonb_build_object('ok',false,'error','auth'); end if;
  if s.erase_pending then return jsonb_build_object('ok',false,'error','erasing'); end if;
  if p_retire is true and p_show_contact is true and public.retired_shop_contact(coalesce(nullif(s.whatsapp,''),s.phone))='' then
    return jsonb_build_object('ok',false,'error','contact');
  end if;
  update shops set retired_at=case when p_retire is true then coalesce(s.retired_at,now()) end,
    retired_message=case when p_retire is true then left(trim(coalesce(p_message,'')),300) else '' end,
    retired_contact=(p_retire is true and p_show_contact is true), updated_at=now() where slug=s.slug;
  return jsonb_build_object('ok',true);
end $f$;
revoke all on function public.shop_retire_set(text,boolean,text,boolean) from public, anon;
grant execute on function public.shop_retire_set(text,boolean,text,boolean) to authenticated;

-- SELECT FOR SHARE serializes any new row with the owner's retire or erase decision.
-- Existing records can be tracked, completed and amended without this trigger.
create or replace function public.rs_require_accepting_shop() returns trigger
language plpgsql security definer set search_path to 'public' as $f$
declare s shops; k text;
begin
  k:=case when tg_table_name='site_requests' then to_jsonb(new)->>'shop_slug' else to_jsonb(new)->>'slug' end;
  select * into s from shops where slug=k for share;
  if not found or s.retired_at is not null or s.erase_pending then
    raise exception 'Shop is closed to new requests' using errcode='23514';
  end if;
  return new;
end $f$;
revoke all on function public.rs_require_accepting_shop() from public, anon, authenticated;

do $f$ declare t text; begin
  foreach t in array array['orders','bookings','rental_bookings','site_requests'] loop
    execute format('drop trigger if exists rs_require_accepting_shop on public.%I',t);
    execute format('create trigger rs_require_accepting_shop before insert on public.%I for each row execute function public.rs_require_accepting_shop()',t);
  end loop;
end $f$;

create or replace function public.rs_shop_has_active_work(p_slug text) returns boolean
language sql stable set search_path to 'public' as $f$
  select exists (select from orders where slug=p_slug and status not in ('done','cancelled'))
    or exists (select from bookings where slug=p_slug and status in ('new','confirmed'))
    or exists (select from rental_bookings where slug=p_slug and status in ('new','confirmed') and d_to>=(now() at time zone 'Africa/Cairo')::date)
    or exists (select from site_requests where shop_slug=p_slug and status in ('new','seen'));
$f$;
revoke all on function public.rs_shop_has_active_work(text) from public, anon, authenticated;

-- Start erase before file removal. A failed file operation leaves the shop closed and
-- lets the same owner retry, without advertising a deletion that did not complete.
create or replace function public.shop_erase_begin(p_slug text, p_confirm text) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare s shops;
begin
  select * into s from shops where slug=p_slug and owner_user=auth.uid() for update;
  if not found or trim(coalesce(p_confirm,''))<>trim(coalesce(s.name,'')) then return jsonb_build_object('ok',false,'error','confirm'); end if;
  if s.retired_at is null then return jsonb_build_object('ok',false,'error','retire'); end if;
  if public.rs_shop_has_active_work(s.slug) then return jsonb_build_object('ok',false,'error','active'); end if;
  update shops set erase_pending=true where slug=s.slug;
  return jsonb_build_object('ok',true);
end $f$;
revoke all on function public.shop_erase_begin(text,text) from public, anon;
grant execute on function public.shop_erase_begin(text,text) to authenticated;

create or replace function public.shop_erase_finish(p_slug text, p_confirm text, p_keep_notice boolean default false) returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare s shops; ids text[]; kept_contact text := '';
begin
  select * into s from shops where slug=p_slug and owner_user=auth.uid() for update;
  if not found or not s.erase_pending or trim(coalesce(p_confirm,''))<>trim(coalesce(s.name,'')) then
    return jsonb_build_object('ok',false,'error','confirm');
  end if;
  if public.rs_shop_has_active_work(s.slug) then return jsonb_build_object('ok',false,'error','active'); end if;
  ids:=array(select distinct lower(x) from unnest(array[s.slug,s.handle]) x where nullif(trim(x),'') is not null);
  -- Do not remove the shop row until uploaded product images and receipts really are gone.
  if exists(select from storage.objects o where (o.bucket_id='shop-images' and split_part(o.name,'/',1)=s.slug)
    or (o.bucket_id='receipts' and split_part(o.name,'/',1) in
      (select upper(code) from orders where slug=any(ids) union select upper(code) from orders_archive where slug=any(ids) or shop_slug=any(ids)))) then
    return jsonb_build_object('ok',false,'error','files');
  end if;
  if p_keep_notice is true and s.retired_contact then kept_contact:=public.retired_shop_contact(coalesce(nullif(s.whatsapp,''),s.phone)); end if;
  insert into retired_shop_links(alias,name,message,contact,lang)
    select x,case when p_keep_notice is true then s.name else '' end,
      case when p_keep_notice is true then s.retired_message else '' end,kept_contact,s.lang from unnest(ids) x;
  delete from orders_archive where slug=any(ids) or shop_slug=any(ids);
  delete from booking_reminders where slug=any(ids);
  delete from reviews where slug=any(ids);
  delete from orders where slug=any(ids);
  delete from bookings where slug=any(ids);
  delete from rental_bookings where slug=any(ids);
  delete from coupons where slug=any(ids);
  delete from site_requests where shop_slug=any(ids);
  update leads set shop_slug=null where shop_slug=any(ids);
  delete from products where slug=any(ids);
  delete from push_subs where slug=any(ids);
  delete from order_blocked where slug=any(ids);
  delete from booking_lookup_hits where slug=any(ids);
  delete from shop_save_unknown_keys where slug=any(ids);
  delete from shops where slug=s.slug;
  return jsonb_build_object('ok',true);
end $f$;
revoke all on function public.shop_erase_finish(text,text,boolean) from public, anon;
grant execute on function public.shop_erase_finish(text,text,boolean) to authenticated;

-- Older clients must not bypass the owner-facing retirement and deletion checks.
create or replace function public.shop_delete(p_slug text, p_confirm text) returns boolean
language sql security definer set search_path to 'public' as $f$ select false; $f$;

CREATE OR REPLACE FUNCTION public.shop_public(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
with s as (select * from shops where slug = p_slug or lower(handle) = lower(p_slug) limit 1)
select case when exists(select from s where retired_at is not null or erase_pending) then
  (select jsonb_build_object('shop',jsonb_build_object('retired',true,'slug',s.slug,'handle',s.handle,
    'template',s.template,'name',s.name,'name_en',s.name_en,'lang',s.lang,'message',s.retired_message,
    'contact',case when s.retired_contact then public.retired_shop_contact(coalesce(nullif(s.whatsapp,''),s.phone)) else '' end,
    'theme',jsonb_build_object('primary',s.theme->>'primary','bg',s.theme->>'bg','text',s.theme->>'text','dark',s.theme->'dark'))) from s)
  when not exists(select from s) and exists(select from retired_shop_links where alias=lower(p_slug)) then
  (select jsonb_build_object('shop',jsonb_build_object('retired',true,'erased',true,'name',l.name,'message',l.message,'contact',l.contact,'lang',l.lang))
    from retired_shop_links l where alias=lower(p_slug))
  else jsonb_build_object(
  'shop', (select jsonb_build_object('slug',s.slug,'handle',s.handle,'template',s.template,'name',s.name,'name_en',s.name_en,'tagline',s.tagline,'tagline_en',s.tagline_en,
    'phone',s.phone,'whatsapp',s.whatsapp,'hours',s.hours,'hours_en',s.hours_en,'address',s.address,'address_en',s.address_en,'currency',s.currency,
    'theme',s.theme,'menu_order',coalesce(s.menu_order,'[]'::jsonb),'hero',s.hero,'og_image',s.og_image,'claimed',(s.owner_user is not null),'demo',coalesce(s.is_demo,false),
    'delivery_fee',coalesce(s.delivery_fee,0),'min_order',coalesce(s.min_order,0),'free_ship_over',coalesce(s.free_ship_over,0),'lang',coalesce(s.lang,'ar'),'cod_fee',coalesce(s.cod_fee,0),'pay',coalesce(s.pay,'{}'::jsonb),'menu_only',coalesce(s.menu_only,false),'kind',public.shop_kind(s.template),'menu_forced',public.shop_menu_forced(s.template),'num_style',coalesce(s.num_style,'western'),'structure',coalesce(s.structure,'a'),'closed',coalesce(s.closed,false),'dine_in',coalesce(s.dine_in,false),
    'delivery_areas',coalesce(s.delivery_areas,'[]'::jsonb),'hours_struct',coalesce(s.hours_struct,'[]'::jsonb),
    'schedule_on',coalesce(s.schedule_on,false),'prep_minutes',coalesce(s.prep_minutes,30),
    'social',coalesce(s.social,'{}'::jsonb),'gallery',coalesce(s.gallery,'[]'::jsonb)) from s),
  'products', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'image',p.image,'og_image',p.og_image,
    'category',p.category,'descr',p.descr,'sort',p.sort,'sold_out',coalesce(p.sold_out,false),'variants',coalesce(p.variants,'[]'::jsonb),'name_en',p.name_en,'descr_en',p.descr_en,'category_en',p.category_en) order by p.sort, p.id),'[]'::jsonb) from products p where p.slug = (select slug from s) and p.active),
  'reviews', (select coalesce(jsonb_agg(jsonb_build_object('rating',r.rating,'text',r.text,'name',r.name,'at',r.created_at) order by r.id desc),'[]'::jsonb)
    from (select * from reviews where slug = (select slug from s) and approved order by id desc limit 20) r),
  'review_count', (select count(*) from reviews where slug = (select slug from s) and approved),
  'review_avg', (select round(avg(rating)::numeric,1) from reviews where slug = (select slug from s) and approved)
) end;
$function$;

CREATE OR REPLACE FUNCTION public.order_gate_open(p_slug text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  ), false);
$function$;

create or replace function public.site_request_create(
  p_slug text, p_kind text default 'enquiry', p_name text default null,
  p_phone text default null, p_service text default null,
  p_preferred text default null, p_message text default null,
  p_date date default null, p_time text default null, p_staff text default null)
returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  s shops; v_phone text; v_kind text; v_time text; v_staff text; v_name text;
begin
  if p_slug is null or length(trim(p_slug)) = 0 then
    return jsonb_build_object('ok', false, 'error', 'shop');
  end if;
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if not found then return jsonb_build_object('ok', false, 'error', 'shop'); end if;
  if s.retired_at is not null or s.erase_pending then return jsonb_build_object('ok',false,'error','closed'); end if;
  if coalesce(s.site_type,'shop') <> 'present' then
    return jsonb_build_object('ok', false, 'error', 'not_present');
  end if;
  v_phone := public.norm_phone(p_phone);
  if v_phone is null or length(v_phone) < 8 then
    return jsonb_build_object('ok', false, 'error', 'phone');
  end if;
  if not public.rs_write_hit('site_request') then
    return jsonb_build_object('ok', false, 'error', 'busy');
  end if;
  -- الساعة لازم تكون HH:MM؛ أي حاجة تانية بتترمي بدل ما تتخزن نص مش مفهوم
  v_time := nullif(trim(coalesce(p_time,'')),'');
  if v_time is not null and v_time !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
    return jsonb_build_object('ok', false, 'error', 'time');
  end if;
  if p_date is null then v_time := null; end if;
  -- اسم الموظف بيتحول لاسمه المعروض من إعدادات المحل لو الـ id اتبعت
  v_staff := nullif(trim(coalesce(p_staff,'')),'');
  if v_staff is not null then
    select coalesce(nullif(trim(st->>'name'),''), v_staff) into v_name
      from jsonb_array_elements(coalesce(s.booking->'staff','[]'::jsonb)) st
      where st->>'id' = v_staff limit 1;
    if v_name is not null then v_staff := v_name; end if;
  end if;
  v_kind := case when p_kind = 'booking' then 'booking' else 'enquiry' end;
  insert into site_requests (shop_slug, kind, name, phone, service, preferred, message, b_date, b_time, staff)
  values (s.slug, v_kind, nullif(trim(coalesce(p_name,'')),''), v_phone,
          nullif(trim(coalesce(p_service,'')),''), nullif(trim(coalesce(p_preferred,'')),''),
          nullif(trim(coalesce(p_message,'')),''), p_date, v_time, v_staff);
  return jsonb_build_object('ok', true, 'kind', v_kind, 'shop', s.slug);
end $f$;

CREATE OR REPLACE FUNCTION public.shop_index()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('handle',handle,'name',name,'template',template,'updated_at',updated_at) order by handle),'[]'::jsonb)
  from shops where handle is not null and owner_user is not null and retired_at is null and not erase_pending;
$function$;

CREATE OR REPLACE FUNCTION public.shop_create(p_template text, p_name text, p_theme jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_slug text; v_base text; v_uid uuid := auth.uid(); v_h text; v_hb text; v_have shops;
begin
  if v_uid is null then raise exception 'login required' using errcode='28000'; end if;
  perform pg_advisory_xact_lock(hashtextextended('shop-owner:'||v_uid::text,0));
  perform pg_advisory_xact_lock(hashtextextended('shop-link-allocation',0));
  select * into v_have from shops where owner_user = v_uid order by created_at desc,slug limit 1;
  if v_have.slug is not null then
    return jsonb_build_object('slug', v_have.slug, 'handle', v_have.handle, 'existing', true);
  end if;
  if (select count(*) from shops where owner_user = v_uid) >= 20 then raise exception 'shop limit' using errcode='54000'; end if;
  v_base := lower(regexp_replace(coalesce(nullif(trim(p_name),''),'shop'),'[^a-zA-Z0-9]+','-','g'));
  v_base := trim(both '-' from v_base);
  if v_base = '' then v_base := 'shop'; end if;
  v_base := left(v_base, 20);
  loop v_slug := v_base || '-' || substr(md5(random()::text),1,5); exit when not exists (select 1 from shops where slug = v_slug or lower(handle) = v_slug) and not exists (select from retired_shop_links where alias=v_slug); end loop;
  v_hb := left(nullif(public.shop_slugify(p_name),''),32);
  if v_hb is null then v_hb := v_base; end if;
  v_h := v_hb;
  while exists (select 1 from shops where lower(handle) = v_h or lower(slug) = v_h) or exists (select from retired_shop_links where alias=v_h) loop
    v_h := left(v_hb,28) || '-' || substr(md5(random()::text),1,4);
  end loop;
  insert into shops(slug, owner_key, template, name, theme, owner_user, handle)
  values (v_slug, substr(md5(random()::text || clock_timestamp()::text),1,20), coalesce(p_template,'shop'),
          left(coalesce(nullif(trim(p_name),''),'متجري'),80), coalesce(p_theme,'{}'::jsonb), v_uid, v_h);
  update shops set structure = coalesce((select structure from leads where user_id = v_uid), structure) where slug = v_slug;
  return jsonb_build_object('slug', v_slug, 'handle', v_h, 'existing', false);
end $function$;

CREATE OR REPLACE FUNCTION public.shop_handle_set(p_slug text, p_handle text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := auth.uid(); v_h text;
begin
  if v_uid is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  if not exists (select 1 from shops where slug = p_slug and owner_user = v_uid) then return jsonb_build_object('ok',false,'error','auth'); end if;
  perform pg_advisory_xact_lock(hashtextextended('shop-link-allocation',0));
  if exists(select from shops where slug=p_slug and (retired_at is not null or erase_pending)) then return jsonb_build_object('ok',false,'error','closed'); end if;
  v_h := left(public.shop_slugify(p_handle),40);
  if length(v_h) < 3 then return jsonb_build_object('ok',false,'error','format'); end if;
  if v_h in ('s','site','dashboard','index','api','admin','login','shop','shops','robots','sitemap','functions','assets','app','order','orders','booking','bookings','status') then
    return jsonb_build_object('ok',false,'error','reserved');
  end if;
  if exists (select 1 from shops where (lower(handle) = v_h or lower(slug) = v_h) and slug <> p_slug) or exists (select from retired_shop_links where alias=v_h) then
    return jsonb_build_object('ok',false,'error','taken');
  end if;
  update shops set handle = v_h, updated_at = now() where slug = p_slug;
  return jsonb_build_object('ok',true,'handle',v_h);
end $function$;

commit;
