-- Dine-in, said plainly on the order.
-- Until now an order had no mode at all: pickup survived only as the literal address text 'استلام من الفرع',
-- and everything else was assumed to be delivery. A shop could not record "دine-in, table 4" and could not
-- read it back later.
--
-- svc_mode is 'delivery', 'pickup' or 'dinein'; table_no is set only for dine-in. The old string stays as a
-- fallback for orders and tickets printed before this, so nothing is rewritten or deleted.

alter table public.orders add column if not exists svc_mode text;
alter table public.orders add column if not exists table_no text;

update public.orders
   set svc_mode = case when address = 'استلام من الفرع' then 'pickup' else 'delivery' end
 where svc_mode is null;

alter table public.orders alter column svc_mode set default 'delivery';
alter table public.orders alter column svc_mode set not null;

do $c$ begin
  if not exists (select 1 from pg_constraint where conname = 'orders_svc_mode_chk') then
    alter table public.orders add constraint orders_svc_mode_chk check (svc_mode in ('delivery','pickup','dinein'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'orders_dinein_table_chk') then
    alter table public.orders add constraint orders_dinein_table_chk check (svc_mode <> 'dinein' or coalesce(table_no,'') <> '');
  end if;
end $c$;

-- the archive copies columns by name, so it needs them too or archived orders lose their mode
alter table public.orders_archive add column if not exists svc_mode text;
alter table public.orders_archive add column if not exists table_no text;

-- a shop says whether people can sit in it; the cafe template (كافيه / مطعم) opens with it on
alter table public.shops add column if not exists dine_in boolean not null default false;
update public.shops set dine_in = true where template = 'cafe' and dine_in = false;

create or replace function public.shop_menu_default() returns trigger language plpgsql as $t$
begin
  if coalesce(new.menu_only,false) = false and new.template in ('cafe','bakery') then new.menu_only := true; end if;
  if new.dine_in is not true and new.template = 'cafe' then new.dine_in := true; end if;
  return new;
end $t$;

create or replace function public.shop_dine_in_set(p_slug text, p_on boolean)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $fn$
declare s shops;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s.slug is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set dine_in = coalesce(p_on,false) where slug = s.slug;
  return jsonb_build_object('ok',true,'dine_in',coalesce(p_on,false));
end $fn$;
grant execute on function public.shop_dine_in_set(text,boolean) to authenticated;

-- shop_public tells the storefront whether to offer dine-in
create or replace function public.shop_public(p_slug text)
 returns jsonb
 language sql
 security definer
 set search_path to 'public'
as $function$
with s as (select * from shops where slug = p_slug or lower(handle) = lower(p_slug) limit 1)
select jsonb_build_object(
  'shop', (select jsonb_build_object('slug',s.slug,'handle',s.handle,'template',s.template,'name',s.name,'name_en',s.name_en,'tagline',s.tagline,'tagline_en',s.tagline_en,
    'phone',s.phone,'whatsapp',s.whatsapp,'hours',s.hours,'hours_en',s.hours_en,'address',s.address,'address_en',s.address_en,'currency',s.currency,
    'theme',s.theme,'hero',s.hero,'claimed',(s.owner_user is not null),'demo',coalesce(s.is_demo,false),
    'delivery_fee',coalesce(s.delivery_fee,0),'min_order',coalesce(s.min_order,0),'free_ship_over',coalesce(s.free_ship_over,0),'lang',coalesce(s.lang,'ar'),'cod_fee',coalesce(s.cod_fee,0),'menu_only',coalesce(s.menu_only,false),'closed',coalesce(s.closed,false),'dine_in',coalesce(s.dine_in,false),
    'delivery_areas',coalesce(s.delivery_areas,'[]'::jsonb),
    'schedule_on',coalesce(s.schedule_on,false),'prep_minutes',coalesce(s.prep_minutes,30),
    'social',coalesce(s.social,'{}'::jsonb),'gallery',coalesce(s.gallery,'[]'::jsonb)) from s),
  'products', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'image',p.image,
    'category',p.category,'descr',p.descr,'sort',p.sort,'sold_out',coalesce(p.sold_out,false),'variants',coalesce(p.variants,'[]'::jsonb),'name_en',p.name_en,'descr_en',p.descr_en,'category_en',p.category_en) order by p.sort, p.id),'[]'::jsonb) from products p where p.slug = (select slug from s) and p.active),
  'reviews', (select coalesce(jsonb_agg(jsonb_build_object('rating',r.rating,'text',r.text,'name',r.name,'at',r.created_at) order by r.id desc),'[]'::jsonb)
    from (select * from reviews where slug = (select slug from s) and approved order by id desc limit 20) r),
  'review_count', (select count(*) from reviews where slug = (select slug from s) and approved),
  'review_avg', (select round(avg(rating)::numeric,1) from reviews where slug = (select slug from s) and approved)
);
$function$;

-- order_create: the mode is validated on the server, and the order remembers it.
-- The 11-argument version is dropped, not left beside this one: a defaulted extra argument would have
-- kept an unvalidated path callable, and PostgREST refuses an ambiguous name.
drop function if exists public.order_create(text, text, text, text, text, jsonb, boolean, text, timestamp with time zone, text, text);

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
    case when v_when is null then '' else to_char(v_when at time zone 'Africa/Cairo', 'DD/MM · HH24:MI') end, v_disc, v_coupon, v_cod)
  returning id into v_id;
  if v_coupon <> '' then update coupons set used = used + 1 where slug = p_slug and upper(code) = v_coupon; end if;
  return jsonb_build_object('id', v_id, 'code', v_code, 'total', v_total, 'fee', v_fee, 'sub', v_sub, 'area', coalesce(v_area,''), 'when_at', v_when, 'discount', v_disc, 'coupon', v_coupon, 'cod_fee', v_cod, 'mode', v_mode, 'table', v_table);
end $function$;

grant execute on function public.order_create(text, text, text, text, text, jsonb, boolean, text, timestamp with time zone, text, text, text, text) to anon, authenticated;

CREATE OR REPLACE FUNCTION public.shop_delete(p_slug text, p_confirm text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops;
begin
  if auth.uid() is null then return false; end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s is null then return false; end if;
  if trim(coalesce(p_confirm,'')) <> trim(coalesce(s.name,'')) then return false; end if;
  insert into orders_archive (id, slug, code, customer, phone, address, notes, items, total, status,
                              created_at, status_at, fee, area, when_at, when_text, discount, coupon,
                              shop_slug, shop_name, owner_user, archived_from_id, svc_mode, table_no)
    select id, slug, code, customer, phone, address, notes, items, total, status,
           created_at, status_at, fee, area, when_at, when_text, discount, coupon,
           p_slug, s.name, s.owner_user, id, svc_mode, table_no
      from orders where slug = p_slug;
  delete from orders where slug = p_slug;
  delete from bookings where slug = p_slug;
  /* الإيجار: shop_delete مكانش بيمسح rental_bookings، فكانت بتفضل معلقة بعد حذف المحل */
  delete from rental_bookings where slug = p_slug;
  /* الكوبونات والتقييمات بتخص المحل، فبتمشي معاه */
  delete from coupons where slug = p_slug;
  delete from reviews where slug = p_slug;
  /* الليد بيفضل لأنه شخص سجّل، بس مش بيفضل بيشاور على محل اتمسح */
  update leads set shop_slug = null where shop_slug = p_slug;
  delete from products where slug = p_slug;
  delete from shops where slug = p_slug;
  return true;
end $function$;

CREATE OR REPLACE FUNCTION public.shop_orders_archive(p_limit integer DEFAULT 200)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(x order by x.deleted_at desc), '[]'::jsonb)
  from (
    select code, customer, phone, total, status, created_at, deleted_at, address, svc_mode, table_no,
           shop_name, shop_slug,
           coalesce(items, '[]'::jsonb) as items
      from orders_archive
     where owner_user = auth.uid()
     order by deleted_at desc
     limit greatest(1, least(coalesce(p_limit, 200), 500))
  ) x;
$function$;

notify pgrst, 'reload schema';
