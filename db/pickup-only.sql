-- pickup only: a shop that has not configured delivery takes pickup, not delivery.
--
-- Before: shops_delivery_seed_trg writes template defaults into a new shop (cafe 15/50,
-- shop 20/100, bakery 20/80, pharmacy 15/0, flowers 25/0, clothes 30/0, elec 30/0, else 20/0)
-- with delivery_set still false, and the pricing path never read delivery_set, so a new shop's
-- customer paid a fee the owner never chose. Measured on a fixture: a 100 EGP order priced 120.
--
-- After: a delivery order is refused with {'ok':false,'error':'pickup_only'} in both pricing
-- bodies (order_create_ungated and order_create_ungated_v2) until the owner
-- turns delivery on, which is the existing shop_delivery_mark, set when the owner touches the
-- delivery numbers and saves. shop_public reports pickup_only and reports zero fee and minimum
-- while it is false, so the page never shows a price the server will not charge.
--
-- Existing shops keep behaving exactly as they do now: all of them read delivery_set false
-- today, so this file backfills delivery_set = true for every existing row in the same
-- transaction. Their customers keep paying 0 delivery with no minimum, as today.
--
-- Check on a test shop: delivery_set false -> a delivery order is refused 'pickup_only', a
-- pickup order is accepted, and shop_public reports pickup_only true with fee 0 and minimum 0;
-- after shop_delivery_mark with a fee, delivery is accepted again and the fee is charged.

begin;

CREATE OR REPLACE FUNCTION public.order_create_ungated(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$;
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
  /* الساعات بتمنع الطلب برضه: نفس رسالة القفل، وبإمتى بيفتح، عشان الشاشة والسيرفر يقولوا نفس الكلام */
  begin
    if coalesce((public.shop_hours_state(p_slug)->>'open')::boolean,true) = false then
      /* المحل قافل دلوقتي: بناخد الطلب لو الوقت المطلوب جوه ساعات فتحة جاية،
         وإلا بنرفض ونقول إمتى بيفتح */
      if v_when is not null and public.shop_open_at(p_slug, v_when) then
        null;
      else
        return jsonb_build_object('ok',false,'error','closed','by','hours','next_open',(public.shop_hours_state(p_slug)->>'next_open'));
      end if;
    end if;
  end;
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
  select jsonb_agg(jsonb_build_object('id',p.id,'name',case when v.vname is null then p.name else p.name || ' (' || v.vname || ')' end,'price',coalesce(v.vprice,p.price),'qty',q.qty,'variant',v.vname,'image',p.image,'name_en',case when nullif(p.name_en,'') is null then null when v.vname is null then p.name_en else p.name_en || ' (' || coalesce(v.vname_en,v.vname) || ')' end,'variant_en',v.vname_en)), sum(coalesce(v.vprice,p.price)*q.qty) into v_items, v_sub
  from (select (x->>'id')::bigint as id, least(coalesce((x->>'qty')::int,0),99) as qty, nullif(trim(coalesce(x->>'variant','')),'') as vk from jsonb_array_elements(p_items) x) q
  join products p on p.id = q.id and p.slug = p_slug and p.active and not coalesce(p.sold_out,false) left join lateral (select e->>'name' as vname, nullif(e->>'name_en','') as vname_en, nullif(e->>'price','')::numeric as vprice from jsonb_array_elements(coalesce(p.variants,'[]'::jsonb)) e where q.vk is not null and (e->>'name' = q.vk or e->>'key' = q.vk) limit 1) v on true where q.qty > 0;
  if v_items is null or jsonb_array_length(v_items) <> v_want then return null; end if;
  if coalesce(s.delivery_set,false) and coalesce(s.min_order,0) > 0 and v_sub < s.min_order then return jsonb_build_object('ok',false,'error','min','min',s.min_order,'sub',v_sub); end if;
  /* التوصيل مقفول لحد ما صاحب المحل يفعّله: المحل اللي لسه ما ظبطش التوصيل
     بيستقبل استلام بس، ومفيش رسوم توصيل بتتحسب ولا بتتعرض عليه */
  if v_mode = 'delivery' and not coalesce(s.delivery_set,false) then
    return jsonb_build_object('ok',false,'error','pickup_only');
  end if;
  if v_mode = 'delivery' then
    if v_area is not null then
      select (a->>'fee')::numeric into v_af from jsonb_array_elements(coalesce(s.delivery_areas,'[]'::jsonb)) a where a->>'name' = v_area limit 1;
      if v_af is null then return jsonb_build_object('ok',false,'error','area'); end if;
      v_fee := greatest(v_af, 0);
    else
      /* محل ليه مناطق توصيل: الطلب من غير منطقة مش صالح — الرسوم بتيجي من المنطقة اللي العميل اختارها */
      if jsonb_array_length(coalesce(s.delivery_areas,'[]'::jsonb)) > 0 then return jsonb_build_object('ok',false,'error','area'); end if;
      v_fee := coalesce(s.delivery_fee,0);
    end if;
  else v_area := null; v_fee := 0; end if;
  /*rs-laundry-slot*/
  if s.template='laundry' then
    if lower(coalesce(p_pay_method,'')) not in ('','cash') then return jsonb_build_object('ok',false,'error','laundry_estimate'); end if;
    if v_mode<>'delivery' then return jsonb_build_object('ok',false,'error','mode'); end if;
    if not exists(select 1 from public.laundry_pickup_times(s.hours_struct,s.hours,s.prep_minutes,now()) t where t.slot=v_when) then
      return jsonb_build_object('ok',false,'error','laundry_slot');
    end if;
  elsif not coalesce(s.schedule_on,false) then v_when := null; end if;
  if v_when is not null then
    if v_when < now() + ((coalesce(s.prep_minutes,30))::text || ' minutes')::interval then
      return jsonb_build_object('ok',false,'error','when_early','prep',coalesce(s.prep_minutes,30)); end if;
    if v_when > now() + interval '7 days' then return jsonb_build_object('ok',false,'error','when_far'); end if;
    /* الوقت المطلوب لازم يكون جوه ساعات المحل، حتى لو المحل قافل دلوقتي */
    if not public.shop_open_at(p_slug, v_when) then
      return jsonb_build_object('ok',false,'error','when_closed','next_open',(public.shop_hours_state(p_slug)->>'next_open'));
    end if;
  end if;
  if nullif(trim(coalesce(p_coupon,'')),'') is not null then
    v_cj := coupon_eval(p_slug, p_coupon, v_sub, p_phone);
    /* reuse is refused without saying whether this number had a prior order */
    if v_cj->>'error' = 'coupon_used_before' then
      return jsonb_build_object('ok',false,'error','coupon_unavailable');
    end if;
    if not coalesce((v_cj->>'ok')::boolean,false) then
      return jsonb_build_object('ok',false,'error',coalesce(v_cj->>'error','coupon'),'min',(v_cj->>'min')::numeric);
    end if;
    v_disc := coalesce((v_cj->>'discount')::numeric,0);
    v_coupon := v_cj->>'code';
  end if;
  if v_fee > 0 and coalesce(s.free_ship_over,0) > 0 and v_sub >= s.free_ship_over then v_fee := 0; end if; if v_mode = 'delivery' and lower(coalesce(p_pay_method,'cash')) = 'cod' and coalesce(s.cod_fee,0) > 0 then v_cod := coalesce(s.cod_fee,0); end if; if v_disc < 0 then v_disc := 0; end if; v_total := greatest(0, v_sub - v_disc) + v_fee + v_cod;
  if v_disc > 0 and round(v_total,2) > round(v_sub + v_fee + v_cod,2) then return jsonb_build_object('ok',false,'error','coupon_no_gain'); end if;
  v_code := upper(substr(md5(random()::text),1,6));
  insert into orders(slug, code, customer, phone, address, notes, items, total, fee, area, when_at, when_text, discount, coupon, cod_fee, svc_mode, table_no)
  values (p_slug, v_code, left(coalesce(p_customer,''),120), left(coalesce(trim(p_phone),''),30), v_addr, left(coalesce(p_notes,''),1000), v_items, v_total, v_fee, coalesce(v_area,''), v_when,
    case when v_when is null then '' else to_char(v_when at time zone 'Africa/Cairo', 'DD/MM · HH24:MI') end, v_disc, v_coupon, v_cod, v_mode, v_table)
  returning id into v_id;
  /*rs-order-snapshot*/ update orders set pay_method = left(lower(coalesce(p_pay_method,'cash')),20), pay_state = 'chosen' where id = v_id;
  if v_coupon <> '' then update coupons set used = used + 1 where slug = p_slug and upper(code) = v_coupon; end if;
  return jsonb_build_object('id', v_id, 'code', v_code, 'total', v_total, 'fee', v_fee, 'sub', v_sub, 'area', coalesce(v_area,''), 'when_at', v_when, 'discount', v_disc, 'coupon', v_coupon, 'cod_fee', v_cod, 'mode', v_mode, 'table', v_table);
end $function$;

CREATE OR REPLACE FUNCTION public.order_create_ungated_v2(p_seen_total numeric, p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$;
declare v_code text; v_id bigint; v_total numeric; v_items jsonb; v_want int; v_shop_hits int; v_phone_hits int; s shops; v_sold jsonb;
  v_fee numeric := 0; v_sub numeric; v_area text := nullif(trim(coalesce(p_area,'')),''); v_af numeric; v_when timestamptz := p_when;
  v_cj jsonb; v_coupon_error text; v_disc numeric := 0; v_coupon text := ''; v_cod numeric := 0;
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
  /* الساعات بتمنع الطلب برضه: نفس رسالة القفل، وبإمتى بيفتح، عشان الشاشة والسيرفر يقولوا نفس الكلام */
  begin
    if coalesce((public.shop_hours_state(p_slug)->>'open')::boolean,true) = false then
      /* المحل قافل دلوقتي: بناخد الطلب لو الوقت المطلوب جوه ساعات فتحة جاية،
         وإلا بنرفض ونقول إمتى بيفتح */
      if v_when is not null and public.shop_open_at(p_slug, v_when) then
        null;
      else
        return jsonb_build_object('ok',false,'error','closed','by','hours','next_open',(public.shop_hours_state(p_slug)->>'next_open'));
      end if;
    end if;
  end;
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
  select jsonb_agg(jsonb_build_object('id',p.id,'name',case when v.vname is null then p.name else p.name || ' (' || v.vname || ')' end,'price',coalesce(v.vprice,p.price),'qty',q.qty,'variant',v.vname,'image',p.image,'name_en',case when nullif(p.name_en,'') is null then null when v.vname is null then p.name_en else p.name_en || ' (' || coalesce(v.vname_en,v.vname) || ')' end,'variant_en',v.vname_en)), sum(coalesce(v.vprice,p.price)*q.qty) into v_items, v_sub
  from (select (x->>'id')::bigint as id, least(coalesce((x->>'qty')::int,0),99) as qty, nullif(trim(coalesce(x->>'variant','')),'') as vk from jsonb_array_elements(p_items) x) q
  join products p on p.id = q.id and p.slug = p_slug and p.active and not coalesce(p.sold_out,false) left join lateral (select e->>'name' as vname, nullif(e->>'name_en','') as vname_en, nullif(e->>'price','')::numeric as vprice from jsonb_array_elements(coalesce(p.variants,'[]'::jsonb)) e where q.vk is not null and (e->>'name' = q.vk or e->>'key' = q.vk) limit 1) v on true where q.qty > 0;
  if v_items is null or jsonb_array_length(v_items) <> v_want then return null; end if;
  if coalesce(s.delivery_set,false) and coalesce(s.min_order,0) > 0 and v_sub < s.min_order then return jsonb_build_object('ok',false,'error','min','min',s.min_order,'sub',v_sub); end if;
  /* التوصيل مقفول لحد ما صاحب المحل يفعّله */
  if v_mode = 'delivery' and not coalesce(s.delivery_set,false) then
    return jsonb_build_object('ok',false,'error','pickup_only');
  end if;
  if v_mode = 'delivery' then
    if v_area is not null then
      select (a->>'fee')::numeric into v_af from jsonb_array_elements(coalesce(s.delivery_areas,'[]'::jsonb)) a where a->>'name' = v_area limit 1;
      if v_af is null then return jsonb_build_object('ok',false,'error','area'); end if;
      v_fee := greatest(v_af, 0);
    else
      /* محل ليه مناطق توصيل: الطلب من غير منطقة مش صالح — الرسوم بتيجي من المنطقة اللي العميل اختارها */
      if jsonb_array_length(coalesce(s.delivery_areas,'[]'::jsonb)) > 0 then return jsonb_build_object('ok',false,'error','area'); end if;
      v_fee := coalesce(s.delivery_fee,0);
    end if;
  else v_area := null; v_fee := 0; end if;
  /*rs-laundry-slot*/
  if s.template='laundry' then
    if lower(coalesce(p_pay_method,'')) not in ('','cash') then return jsonb_build_object('ok',false,'error','laundry_estimate'); end if;
    if v_mode<>'delivery' then return jsonb_build_object('ok',false,'error','mode'); end if;
    if not exists(select 1 from public.laundry_pickup_times(s.hours_struct,s.hours,s.prep_minutes,now()) t where t.slot=v_when) then
      return jsonb_build_object('ok',false,'error','laundry_slot');
    end if;
  elsif not coalesce(s.schedule_on,false) then v_when := null; end if;
  if v_when is not null then
    if v_when < now() + ((coalesce(s.prep_minutes,30))::text || ' minutes')::interval then
      return jsonb_build_object('ok',false,'error','when_early','prep',coalesce(s.prep_minutes,30)); end if;
    if v_when > now() + interval '7 days' then return jsonb_build_object('ok',false,'error','when_far'); end if;
    /* الوقت المطلوب لازم يكون جوه ساعات المحل، حتى لو المحل قافل دلوقتي */
    if not public.shop_open_at(p_slug, v_when) then
      return jsonb_build_object('ok',false,'error','when_closed','next_open',(public.shop_hours_state(p_slug)->>'next_open'));
    end if;
  end if;
  if nullif(trim(coalesce(p_coupon,'')),'') is not null then
    perform 1 from coupons where slug=p_slug and upper(code)=upper(trim(p_coupon)) for update;
    v_cj := coupon_eval(p_slug, p_coupon, v_sub, p_phone);
    if v_cj->>'error' = 'coupon_used_before' then
      return jsonb_build_object('ok',false,'error','coupon_unavailable');
    end if;
    if not coalesce((v_cj->>'ok')::boolean,false) then
      v_coupon_error := coalesce(v_cj->>'error','coupon');
    else
      v_disc := coalesce((v_cj->>'discount')::numeric,0);
      v_coupon := v_cj->>'code';
    end if;
  end if;
  if v_fee > 0 and coalesce(s.free_ship_over,0) > 0 and v_sub >= s.free_ship_over then v_fee := 0; end if; if v_mode = 'delivery' and lower(coalesce(p_pay_method,'cash')) = 'cod' and coalesce(s.cod_fee,0) > 0 then v_cod := coalesce(s.cod_fee,0); end if; if v_disc < 0 then v_disc := 0; end if; v_total := greatest(0, v_sub - v_disc) + v_fee + v_cod;
  if v_disc > 0 and round(v_total,2) > round(v_sub + v_fee + v_cod,2) then return jsonb_build_object('ok',false,'error','coupon_no_gain'); end if;
  if v_coupon_error is not null or round(v_total,2) is distinct from round(p_seen_total,2) then
    return jsonb_build_object('ok',false,'error','total_mismatch','total',round(v_total,2),
      'sub',v_sub,'fee',v_fee,'discount',v_disc,'coupon',v_coupon,'cod_fee',v_cod,
      'coupon_error',v_coupon_error,'coupon_min',(v_cj->>'min')::numeric);
  end if;
  v_total := round(v_total,2);
  v_code := upper(substr(md5(random()::text),1,6));
  insert into orders(slug, code, customer, phone, address, notes, items, total, fee, area, when_at, when_text, discount, coupon, cod_fee, svc_mode, table_no)
  values (p_slug, v_code, left(coalesce(p_customer,''),120), left(coalesce(trim(p_phone),''),30), v_addr, left(coalesce(p_notes,''),1000), v_items, v_total, v_fee, coalesce(v_area,''), v_when,
    case when v_when is null then '' else to_char(v_when at time zone 'Africa/Cairo', 'DD/MM · HH24:MI') end, v_disc, v_coupon, v_cod, v_mode, v_table)
  returning id into v_id;
  /*rs-order-snapshot*/ update orders set pay_method = left(lower(coalesce(p_pay_method,'cash')),20), pay_state = 'chosen' where id = v_id;
  if v_coupon <> '' then update coupons set used = used + 1 where slug = p_slug and upper(code) = v_coupon; end if;
  return jsonb_build_object('id', v_id, 'code', v_code, 'total', v_total, 'fee', v_fee, 'sub', v_sub, 'area', coalesce(v_area,''), 'when_at', v_when, 'discount', v_disc, 'coupon', v_coupon, 'cod_fee', v_cod, 'mode', v_mode, 'table', v_table);
end $function$;

CREATE OR REPLACE FUNCTION public.shop_public(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$;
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
  'shop', (select jsonb_build_object('menu_confirmed',(s.menu_confirmed_at is not null or s.is_demo),'slug',s.slug,'handle',s.handle,'template',s.template,'name',s.name,'name_en',s.name_en,'tagline',s.tagline,'tagline_en',s.tagline_en,
    'phone',s.phone,'whatsapp',s.whatsapp,'hours',s.hours,'hours_en',s.hours_en,'address',s.address,'address_en',s.address_en,'currency',s.currency,
    'theme',s.theme,'menu_order',coalesce(s.menu_order,'[]'::jsonb),'hero',s.hero,'og_image',s.og_image,'claimed',(s.owner_user is not null),'demo',coalesce(s.is_demo,false),
    'delivery_fee',case when coalesce(s.delivery_set,false) then coalesce(s.delivery_fee,0) else 0 end,'min_order',case when coalesce(s.delivery_set,false) then coalesce(s.min_order,0) else 0 end,'pickup_only',not coalesce(s.delivery_set,false),'free_ship_over',coalesce(s.free_ship_over,0),'lang',coalesce(s.lang,'ar'),'cod_fee',coalesce(s.cod_fee,0),'pay',coalesce(s.pay,'{}'::jsonb),'menu_only',coalesce(s.menu_only,false),'kind',public.shop_kind(s.template),'menu_forced',public.shop_menu_forced(s.template),'num_style',coalesce(s.num_style,'western'),'structure',coalesce(s.structure,'a'),'closed',coalesce(s.closed,false),'open_now',public.shop_open_now(s.slug),'next_open',public.shop_next_open(s.slug),'dine_in',coalesce(s.dine_in,false),
    'delivery_areas',coalesce(s.delivery_areas,'[]'::jsonb),'hours_struct',coalesce(s.hours_struct,'[]'::jsonb),
    'schedule_on',coalesce(s.schedule_on,false),'prep_minutes',coalesce(s.prep_minutes,30),
    'social',coalesce(s.social,'{}'::jsonb),'gallery',coalesce(s.gallery,'[]'::jsonb)) from s),
  'products', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'image',p.image,'og_image',p.og_image,
    'category',p.category,'descr',p.descr,'sort',p.sort,'sold_out',coalesce(p.sold_out,false),'variants',coalesce(p.variants,'[]'::jsonb),'name_en',p.name_en,'descr_en',p.descr_en,'category_en',p.category_en) order by p.sort, p.id),'[]'::jsonb) from products p where p.slug = (select slug from s) and p.active),
  'reviews', (select coalesce(jsonb_agg(jsonb_build_object('rating',r.rating,'text',r.text,'name',r.name,'at',r.created_at,'reply',r.reply,'reply_at',r.reply_at) order by r.id desc),'[]'::jsonb)
    from (select * from reviews where slug = (select slug from s) and approved order by id desc limit 20) r),
  'review_count', (select count(*) from reviews where slug = (select slug from s) and approved),
  'review_avg', (select round(avg(rating)::numeric,1) from reviews where slug = (select slug from s) and approved)
) end;
$function$;

-- existing shops keep the behaviour they have today
update shops set delivery_set = true where coalesce(delivery_set,false) = false;

commit;
