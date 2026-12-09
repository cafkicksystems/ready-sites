-- حارس نوع المحل (2026-12-09): عمود shops.kind هو المرجع، محسوب من القالب عند الإنشاء أو تغييره.
-- order_create / order_create_checked بيرفضوا أي محل مش kind='order'، وbooking_create / booking_create_multi
-- بيرفضوا أي محل مش kind='booking'، والرد {ok:false, error:'wrong_kind', kind:...} وبيتعرض في المتجر بلغة العميل.
-- النسخة اللي اتطبقت على قاعدة البيانات زي ما هي، والنسخة القديمة من الدوال في bak.fn_20261209v5.
create schema if not exists bak;

create table if not exists bak.fn_20261209v5 as
select p.proname, pg_get_functiondef(p.oid) as def
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('order_create','order_create_checked','booking_create','booking_create_multi');

create or replace function public.shop_kind(p_template text) returns text
language sql immutable as $f$
  select case
    when coalesce(p_template,'') in ('barber','beauty','gym','dental','carwash') then 'booking'
    when coalesce(p_template,'') in ('apt','car') then 'rental'
    else 'order' end
$f$;

alter table shops add column if not exists kind text;
update shops set kind = public.shop_kind(template)
 where kind is distinct from public.shop_kind(template);
alter table shops alter column kind set default 'order';
alter table shops alter column kind set not null;

do $do$ begin
  if not exists (select 1 from pg_constraint where conname = 'shops_kind_chk') then
    alter table shops add constraint shops_kind_chk check (kind in ('booking','order','rental'));
  end if;
end $do$;

create or replace function public.shops_kind_sync() returns trigger
language plpgsql as $f$
begin
  if tg_op = 'INSERT' or new.template is distinct from old.template then
    new.kind := public.shop_kind(new.template);
  end if;
  return new;
end $f$;

drop trigger if exists shops_kind_sync on shops;
create trigger shops_kind_sync before insert or update of template on shops
for each row execute function public.shops_kind_sync();

CREATE OR REPLACE FUNCTION public.order_create(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_code text; v_id bigint; v_total numeric; v_items jsonb; v_want int; v_shop_hits int; v_phone_hits int; s shops; v_sold jsonb;
  v_fee numeric := 0; v_sub numeric; v_area text := nullif(trim(coalesce(p_area,'')),''); v_af numeric; v_when timestamptz := p_when;
  v_cj jsonb; v_disc numeric := 0; v_coupon text := ''; v_cod numeric := 0;
  v_mode text; v_table text; v_addr text;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return null; end if;
  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce(s.kind,'order') <> 'order' then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce(s.kind,'order'));
  end if;

  /* mode is checked here, not in the form: a client that skips it cannot zero a delivery fee by
     claiming dine-in, and delivery cannot arrive without an address */
  v_mode := lower(trim(coalesce(p_mode, case when coalesce(p_pickup,false) then 'pickup' else 'delivery' end)));
  if v_mode not in ('delivery','pickup','dinein') then return jsonb_build_object('ok',false,'error','mode'); end if;
  if v_mode = 'dinein' and not coalesce(s.dine_in,false) then return jsonb_build_object('ok',false,'error','mode'); end if;
  v_table := left(trim(coalesce(p_table,'')), 12);
  if v_mode = 'dinein' and v_table = '' then return jsonb_build_object('ok',false,'error','table'); end if;
  if v_mode <> 'dinein' then v_table := null; end if;
  if v_mode = 'delivery' and length(trim(coalesce(p_address,''))) < 4 then return jsonb_build_object('ok',false,'error','address'); end if;
  v_addr := case when v_mode = 'delivery' then left(coalesce(p_address,''),300)
                 when v_mode = 'pickup' then 'استلام من الفرع' else '' end;
  if coalesce(s.closed,false) then return jsonb_build_object('ok',false,'error','closed'); end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 50 then return null; end if;
  if length(coalesce(trim(p_phone),'')) < 7 then return null; end if;
  select count(*) into v_shop_hits from orders where slug = p_slug and created_at > now() - interval '1 hour';
  if v_shop_hits >= 300 then return null; end if;
  select count(*) into v_phone_hits from orders where slug = p_slug and phone = left(coalesce(trim(p_phone),''),30) and created_at > now() - interval '10 minutes';
  if v_phone_hits >= 6 then return null; end if;
  select count(*) into v_want from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int,0) > 0;
  select jsonb_agg(p.name) into v_sold
  from (select distinct (x->>'id')::bigint as id from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int,0) > 0) q
  join products p on p.id = q.id and p.slug = p_slug
  where coalesce(p.sold_out,false);
  if v_sold is not null then return jsonb_build_object('ok',false,'error','sold_out','names',v_sold); end if;
  /* خيار خلص: السلة القديمة أو طلب من بره الواجهة — السيرفر هو الحكم */
  if exists (
    select 1 from (select distinct (x->>'id')::bigint as id, nullif(trim(coalesce(x->>'variant','')),'') as vk
                     from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int,0) > 0) q
      join products p on p.id = q.id and p.slug = p_slug
     where q.vk is not null and exists (
       select 1 from jsonb_array_elements(coalesce(p.variants,'[]'::jsonb)) e
        where (e->>'name' = q.vk or e->>'key' = q.vk) and coalesce((e->>'sold')::boolean,false))
  ) then
    return jsonb_build_object('ok',false,'error','sold_out','names',(
      select jsonb_agg(p.name || ' (' || q.vk || ')')
        from (select distinct (x->>'id')::bigint as id, nullif(trim(coalesce(x->>'variant','')),'') as vk
                from jsonb_array_elements(p_items) x where coalesce((x->>'qty')::int,0) > 0) q
        join products p on p.id = q.id and p.slug = p_slug
       where q.vk is not null and exists (
         select 1 from jsonb_array_elements(coalesce(p.variants,'[]'::jsonb)) e
          where (e->>'name' = q.vk or e->>'key' = q.vk) and coalesce((e->>'sold')::boolean,false))));
  end if;
  select jsonb_agg(jsonb_build_object('id',p.id,'name',case when v.vname is null then p.name else p.name || ' (' || v.vname || ')' end,'price',coalesce(v.vprice,p.price),'qty',q.qty,'variant',v.vname)), sum(coalesce(v.vprice,p.price)*q.qty) into v_items, v_sub
  from (select (x->>'id')::bigint as id, least(coalesce((x->>'qty')::int,0),99) as qty, nullif(trim(coalesce(x->>'variant','')),'') as vk from jsonb_array_elements(p_items) x) q
  join products p on p.id = q.id and p.slug = p_slug and p.active and not coalesce(p.sold_out,false) left join lateral (select e->>'name' as vname, nullif(e->>'price','')::numeric as vprice from jsonb_array_elements(coalesce(p.variants,'[]'::jsonb)) e where q.vk is not null and (e->>'name' = q.vk or e->>'key' = q.vk) limit 1) v on true where q.qty > 0;
  if v_items is null or jsonb_array_length(v_items) <> v_want then return null; end if;
  if coalesce(s.min_order,0) > 0 and v_sub < s.min_order then return jsonb_build_object('ok',false,'error','min','min',s.min_order,'sub',v_sub); end if;
  if v_mode = 'delivery' then
    if v_area is not null then
      select (a->>'fee')::numeric into v_af from jsonb_array_elements(coalesce(s.delivery_areas,'[]'::jsonb)) a where a->>'name' = v_area limit 1;
      if v_af is null then return jsonb_build_object('ok',false,'error','area'); end if;
      v_fee := greatest(v_af, 0);
    else v_fee := coalesce(s.delivery_fee,0); end if;
  else v_area := null; v_fee := 0; end if;
  if not coalesce(s.schedule_on,false) then v_when := null; end if;
  if v_when is not null then
    if v_when < now() + ((coalesce(s.prep_minutes,30))::text || ' minutes')::interval then
      return jsonb_build_object('ok',false,'error','when_early','prep',coalesce(s.prep_minutes,30)); end if;
    if v_when > now() + interval '7 days' then return jsonb_build_object('ok',false,'error','when_far'); end if;
  end if;
  if nullif(trim(coalesce(p_coupon,'')),'') is not null then
    v_cj := coupon_eval(p_slug, p_coupon, v_sub);
    if not coalesce((v_cj->>'ok')::boolean,false) then
      return jsonb_build_object('ok',false,'error',coalesce(v_cj->>'error','coupon'),'min',(v_cj->>'min')::numeric);
    end if;
    v_disc := coalesce((v_cj->>'discount')::numeric,0);
    v_coupon := v_cj->>'code';
  end if;
  if v_fee > 0 and coalesce(s.free_ship_over,0) > 0 and (v_sub - v_disc) >= s.free_ship_over then v_fee := 0; end if; if v_mode = 'delivery' and lower(coalesce(p_pay_method,'cash')) = 'cod' and coalesce(s.cod_fee,0) > 0 then v_cod := coalesce(s.cod_fee,0); end if; v_total := greatest(0, v_sub - v_disc) + v_fee + v_cod;
  v_code := upper(substr(md5(random()::text),1,6));
  insert into orders(slug, code, customer, phone, address, notes, items, total, fee, area, when_at, when_text, discount, coupon, cod_fee, svc_mode, table_no)
  values (p_slug, v_code, left(coalesce(p_customer,''),120), left(coalesce(trim(p_phone),''),30), v_addr, left(coalesce(p_notes,''),1000), v_items, v_total, v_fee, coalesce(v_area,''), v_when,
    case when v_when is null then '' else to_char(v_when at time zone 'Africa/Cairo', 'DD/MM · HH24:MI') end, v_disc, v_coupon, v_cod, v_mode, v_table)
  returning id into v_id;
  if v_coupon <> '' then update coupons set used = used + 1 where slug = p_slug and upper(code) = v_coupon; end if;
  return jsonb_build_object('id', v_id, 'code', v_code, 'total', v_total, 'fee', v_fee, 'sub', v_sub, 'area', coalesce(v_area,''), 'when_at', v_when, 'discount', v_disc, 'coupon', v_coupon, 'cod_fee', v_cod, 'mode', v_mode, 'table', v_table);
end $function$;

CREATE OR REPLACE FUNCTION public.order_create_checked(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_shop int; v_phone int; v_kind text;
begin
  select coalesce(kind,'order') into v_kind from shops where slug = p_slug;
  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce(v_kind,'order') <> 'order' then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce(v_kind,'order'));
  end if;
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

CREATE OR REPLACE FUNCTION public.booking_create(p_slug text, p_service bigint, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_price numeric; v_dur int; v_name text; v_set jsonb; v_cap int; v_step int;
  v_open time; v_close time; v_t time; v_end time; v_today date; v_now time;
  v_staff text := coalesce(nullif(trim(p_staff),''),'');
  v_staff_name text := ''; v_free text; v_taken int; v_code text; v_id bigint;
  v_shop_hits int; v_phone_hits int;
begin
  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce((select kind from shops where slug = p_slug),'order') <> 'booking' then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce((select kind from shops where slug = p_slug),'order'));
  end if;
  if p_slug is null or p_service is null or p_date is null or nullif(trim(p_time),'') is null then
    return jsonb_build_object('ok',false,'error','invalid'); end if;
  select p.price, greatest(coalesce(p.dur_min,30),5), p.name into v_price, v_dur, v_name
    from products p where p.id = p_service and p.slug = p_slug and p.active;
  if v_price is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  select booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb) into v_set from shops s where s.slug = p_slug;
  if v_set is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  v_open := (v_set->>'open')::time; v_close := (v_set->>'close')::time;
  v_step := greatest(coalesce((v_set->>'step')::int,30),5);
  v_cap  := greatest(coalesce((v_set->>'capacity')::int,1),1);
  begin v_t := p_time::time; exception when others then return jsonb_build_object('ok',false,'error','invalid'); end;
  v_today := (now() at time zone 'Africa/Cairo')::date;
  v_now := (now() at time zone 'Africa/Cairo')::time;
  if p_date < v_today then return jsonb_build_object('ok',false,'error','past'); end if;
  if p_date = v_today and v_t < v_now then return jsonb_build_object('ok',false,'error','past'); end if;
  if v_t < v_open or v_t >= v_close then return jsonb_build_object('ok',false,'error','hours'); end if;
  if ((extract(epoch from (v_t - v_open))/60)::int % v_step) <> 0 then return jsonb_build_object('ok',false,'error','slot'); end if;
  v_end := v_t + (v_dur || ' minutes')::interval;
  if v_end > v_close then return jsonb_build_object('ok',false,'error','hours'); end if;
  if length(coalesce(trim(p_phone),'')) < 7 then return jsonb_build_object('ok',false,'error','phone'); end if;
  select count(*) into v_shop_hits from bookings where slug = p_slug and created_at > now() - interval '1 hour';
  if v_shop_hits >= 60 then return jsonb_build_object('ok',false,'error','busy'); end if;
  select count(*) into v_phone_hits from bookings where slug = p_slug and phone = left(coalesce(trim(p_phone),''),30) and created_at > now() - interval '10 minutes';
  if v_phone_hits >= 4 then return jsonb_build_object('ok',false,'error','busy'); end if;
  perform pg_advisory_xact_lock(hashtext('booking:'||p_slug||':'||p_date::text)::bigint);
  if v_staff <> '' then
    select coalesce(e->>'name','') into v_staff_name from jsonb_array_elements(coalesce(v_set->'staff','[]'::jsonb)) e where e->>'id' = v_staff limit 1;
    if coalesce(v_staff_name,'') = '' then return jsonb_build_object('ok',false,'error','staff'); end if;
  elsif jsonb_array_length(coalesce(v_set->'staff','[]'::jsonb)) > 0 then
    select e->>'id' into v_free from jsonb_array_elements(v_set->'staff') e
      where not exists (select 1 from bookings b where b.slug = p_slug and b.b_date = p_date and b.staff_id = (e->>'id') and b.status in ('new','confirmed')
        and (b.b_time::time) < v_end and (b.b_time::time + (b.dur_min||' minutes')::interval) > v_t)
      limit 1;
    if v_free is null then return jsonb_build_object('ok',false,'error','full'); end if;
    v_staff := v_free;
    select e->>'name' into v_staff_name from jsonb_array_elements(v_set->'staff') e where e->>'id' = v_staff limit 1;
  end if;
  select count(*) into v_taken from bookings b
    where b.slug = p_slug and b.b_date = p_date and b.status in ('new','confirmed')
      and (v_staff = '' or b.staff_id = v_staff)
      and (b.b_time::time) < v_end and (b.b_time::time + (b.dur_min||' minutes')::interval) > v_t;
  if v_staff <> '' then
    if v_taken >= 1 then return jsonb_build_object('ok',false,'error','full'); end if;
  else
    if v_taken >= v_cap then return jsonb_build_object('ok',false,'error','full'); end if;
  end if;
  v_code := upper(substr(md5(random()::text),1,6));
  insert into bookings(slug,product_id,service_name,service_name_en,staff_id,staff_name,code,customer,phone,notes,b_date,b_time,dur_min,total,status)
  values (p_slug,p_service,left(v_name,120),left(coalesce((select name_en from products where id=p_service),''),120),v_staff,coalesce(v_staff_name,''),v_code,left(coalesce(p_customer,''),120),left(coalesce(trim(p_phone),''),30),left(coalesce(p_notes,''),1000),p_date,to_char(v_t,'HH24:MI'),v_dur,v_price,'new')
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id,'code',v_code,'total',v_price,'duration',v_dur,'date',p_date,'time',to_char(v_t,'HH24:MI'),'staff_id',v_staff,'staff_name',coalesce(v_staff_name,''),'status','new');
end $function$;

CREATE OR REPLACE FUNCTION public.booking_create_multi(p_slug text, p_services jsonb, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_set jsonb; v_cap int; v_step int; v_open time; v_close time; v_t time; v_end time;
  v_today date; v_now time; v_dur int; v_total numeric; v_items jsonb; v_names text; v_first bigint;
  v_staff text := coalesce(nullif(trim(p_staff),''),''); v_staff_name text := ''; v_free text;
  v_taken int; v_code text; v_id bigint; v_shop_hits int; v_phone_hits int; v_n int; v_broke int;
  v_sfrom text; v_sto text; v_hor int;
begin
  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce((select kind from shops where slug = p_slug),'order') <> 'booking' then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce((select kind from shops where slug = p_slug),'order'));
  end if;
  if p_slug is null or p_date is null or nullif(trim(p_time),'') is null then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  if p_services is null or jsonb_typeof(p_services) <> 'array' or jsonb_array_length(p_services) = 0 or jsonb_array_length(p_services) > 8 then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  select count(*) into v_n from jsonb_array_elements(p_services) e;
  select coalesce(sum(p.price),0), coalesce(sum(greatest(coalesce(p.dur_min,30),5)),0),
         jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'dur_min',greatest(coalesce(p.dur_min,30),5)) order by p.sort, p.id),
         string_agg(p.name, ' + ' order by p.sort, p.id), (array_agg(p.id order by p.sort, p.id))[1]
    into v_total, v_dur, v_items, v_names, v_first
  from jsonb_array_elements(p_services) e
  join products p on p.id = (e->>'id')::bigint and p.slug = p_slug and p.active;
  if v_items is null or jsonb_array_length(v_items) <> v_n then
    return jsonb_build_object('ok',false,'error','not_found');
  end if;
  select booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb) into v_set from shops s where s.slug = p_slug;
  if v_set is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  v_open := (v_set->>'open')::time; v_close := (v_set->>'close')::time;
  v_step := greatest(coalesce((v_set->>'step')::int,30),5);
  v_cap := greatest(coalesce((v_set->>'capacity')::int,1),1);
  begin v_t := p_time::time; exception when others then return jsonb_build_object('ok',false,'error','invalid'); end;
  v_today := (now() at time zone 'Africa/Cairo')::date;
  v_now := (now() at time zone 'Africa/Cairo')::time;
  if p_date < v_today then return jsonb_build_object('ok',false,'error','past'); end if;
  if p_date = v_today and v_t < v_now then return jsonb_build_object('ok',false,'error','past'); end if;
  if v_t < v_open or v_t >= v_close then return jsonb_build_object('ok',false,'error','hours'); end if;
  /* a weekday the shop never opens */
  if jsonb_typeof(coalesce(v_set->'closed_days','[]'::jsonb)) = 'array'
     and (v_set->'closed_days') @> to_jsonb(extract(dow from p_date)::int) then
    return jsonb_build_object('ok',false,'error','closed');
  end if;
  if ((extract(epoch from (v_t - v_open))/60)::int % v_step) <> 0 then
    return jsonb_build_object('ok',false,'error','slot');
  end if;
  v_end := v_t + (v_dur || ' minutes')::interval;
  if v_end > v_close then return jsonb_build_object('ok',false,'error','hours'); end if;
  /* a closed window inside the day: the booking may not run through it */
  if jsonb_typeof(coalesce(v_set->'breaks','[]'::jsonb)) = 'array' then
    select count(*) into v_broke from jsonb_array_elements(v_set->'breaks') e
    where nullif(e->>'from','') is not null and nullif(e->>'to','') is not null
      and v_t < (e->>'to')::time and v_end > (e->>'from')::time;
    if v_broke > 0 then return jsonb_build_object('ok',false,'error','closed'); end if;
  end if;
  v_hor := greatest(coalesce((v_set->>'horizon')::int,21),1);
  if p_date > v_today + v_hor then return jsonb_build_object('ok',false,'error','far'); end if;
  if length(coalesce(trim(p_phone),'')) < 7 then return jsonb_build_object('ok',false,'error','phone'); end if;
  select count(*) into v_shop_hits from bookings where slug = p_slug and created_at > now() - interval '1 hour';
  if v_shop_hits >= 60 then return jsonb_build_object('ok',false,'error','busy'); end if;
  select count(*) into v_phone_hits from bookings where slug = p_slug and phone = left(coalesce(trim(p_phone),''),30) and created_at > now() - interval '10 minutes';
  if v_phone_hits >= 4 then return jsonb_build_object('ok',false,'error','busy'); end if;
  perform pg_advisory_xact_lock(hashtext('booking:'||p_slug||':'||p_date::text)::bigint);
  if v_staff <> '' then
    select coalesce(e->>'name',''), nullif(e->>'from',''), nullif(e->>'to','')
      into v_staff_name, v_sfrom, v_sto
      from jsonb_array_elements(coalesce(v_set->'staff','[]'::jsonb)) e where e->>'id' = v_staff limit 1;
    if coalesce(v_staff_name,'') = '' then return jsonb_build_object('ok',false,'error','staff'); end if;
    if v_sfrom is not null and v_sto is not null and (v_t < v_sfrom::time or v_end > v_sto::time) then
      return jsonb_build_object('ok',false,'error','closed');
    end if;
  elsif jsonb_array_length(coalesce(v_set->'staff','[]'::jsonb)) > 0 then
    select e->>'id' into v_free from jsonb_array_elements(v_set->'staff') e
    where (nullif(e->>'from','') is null or nullif(e->>'to','') is null
           or (v_t >= (e->>'from')::time and v_end <= (e->>'to')::time))
      and not exists (select 1 from bookings b where b.slug = p_slug and b.b_date = p_date and b.staff_id = (e->>'id')
      and b.status in ('new','confirmed') and (b.b_time::time) < v_end and (b.b_time::time + (b.dur_min||' minutes')::interval) > v_t)
    limit 1;
    if v_free is null then return jsonb_build_object('ok',false,'error','full'); end if;
    v_staff := v_free;
    select e->>'name' into v_staff_name from jsonb_array_elements(v_set->'staff') e where e->>'id' = v_staff limit 1;
  end if;
  select count(*) into v_taken from bookings b
  where b.slug = p_slug and b.b_date = p_date and b.status in ('new','confirmed')
    and (v_staff = '' or b.staff_id = v_staff)
    and (b.b_time::time) < v_end and (b.b_time::time + (b.dur_min||' minutes')::interval) > v_t;
  if v_staff <> '' then
    if v_taken >= 1 then return jsonb_build_object('ok',false,'error','full'); end if;
  else
    if v_taken >= v_cap then return jsonb_build_object('ok',false,'error','full'); end if;
  end if;
  v_code := upper(substr(md5(random()::text),1,6));
  insert into bookings(slug,product_id,service_name,service_name_en,staff_id,staff_name,code,customer,phone,notes,b_date,b_time,dur_min,total,status,items)
  values (p_slug,v_first,left(v_names,200),left(coalesce((select name_en from products where id=v_first),''),200),v_staff,coalesce(v_staff_name,''),v_code,left(coalesce(p_customer,''),120),left(coalesce(trim(p_phone),''),30),left(coalesce(p_notes,''),1000),p_date,to_char(v_t,'HH24:MI'),v_dur,v_total,'new',v_items)
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id,'code',v_code,'total',v_total,'duration',v_dur,'date',p_date,'time',to_char(v_t,'HH24:MI'),'staff_id',v_staff,'staff_name',coalesce(v_staff_name,''),'status','new','items',v_items,'service_name',v_names);
end $function$;

do $do$
declare r record; v_n int := 0;
begin
  for r in select p.proname, pg_get_functiondef(p.oid) as def
           from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public'
             and p.proname in ('order_create','order_create_checked','booking_create','booking_create_multi')
  loop
    if position('wrong_kind' in r.def) = 0 then raise exception 'guard missing in %', r.proname; end if;
    v_n := v_n + 1;
  end loop;
  if v_n <> 4 then raise exception 'expected 4 functions, got %', v_n; end if;
  if (select count(*) from shops where kind is null) > 0 then raise exception 'shops with null kind'; end if;
end $do$;

select kind, count(*) as shops from shops group by 1 order by 1;