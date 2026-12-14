-- Atomic checkout cutover. Read-only recovery remains at the old storefront RPC.

begin;

CREATE OR REPLACE FUNCTION public.order_create_attempt(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text, p_hp text DEFAULT NULL::text, p_attempt uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hash bytea;
  v_existing public.order_attempt_receipts%rowtype;
begin
  if p_attempt is null or nullif(p_slug,'') is null then return jsonb_build_object('error','attempt_invalid'); end if;
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('error','bot'); end if;
  v_hash := sha256(convert_to(jsonb_build_array(p_customer, p_phone, p_address, p_notes,
    p_items,p_pickup,p_area,extract(epoch from p_when),p_coupon,p_pay_method,p_mode,p_table)::text,'UTF8'));
  perform pg_advisory_xact_lock(hashtextextended('order-attempt:' || p_slug || ':' || p_attempt::text, 0));
  select * into v_existing from public.order_attempt_receipts where shop_slug=p_slug and attempt=p_attempt;
  if found then
    if v_existing.request_hash <> v_hash then return jsonb_build_object('error','attempt_mismatch'); end if;
    if not exists(select from public.orders where slug=p_slug and id=v_existing.order_id) then
      return jsonb_build_object('error','attempt_removed');
    end if;
    return v_existing.result;
  end if;
  return jsonb_build_object('ok',false,'error','checkout_refresh');
end $function$
;

CREATE OR REPLACE FUNCTION public.order_create_ungated_v2(p_seen_total numeric, p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  if coalesce(s.min_order,0) > 0 and v_sub < s.min_order then return jsonb_build_object('ok',false,'error','min','min',s.min_order,'sub',v_sub); end if;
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
    v_cj := coupon_eval(p_slug, p_coupon, v_sub);
    if not coalesce((v_cj->>'ok')::boolean,false) then
      v_coupon_error := coalesce(v_cj->>'error','coupon');
    else
      v_disc := coalesce((v_cj->>'discount')::numeric,0);
      v_coupon := v_cj->>'code';
    end if;
  end if;
  if v_fee > 0 and coalesce(s.free_ship_over,0) > 0 and (v_sub - v_disc) >= s.free_ship_over then v_fee := 0; end if; if v_mode = 'delivery' and lower(coalesce(p_pay_method,'cash')) = 'cod' and coalesce(s.cod_fee,0) > 0 then v_cod := coalesce(s.cod_fee,0); end if; v_total := greatest(0, v_sub - v_disc) + v_fee + v_cod;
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
end $function$
;

revoke all on function public.order_create_ungated_v2(numeric, text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text) from public, anon, authenticated;

revoke all on function public.order_create_ungated(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.order_create_core_v2(p_seen_total numeric, p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean, p_area text, p_when timestamp with time zone, p_coupon text, p_pay_method text, p_mode text, p_table text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_slug text; v_bad text;
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;

  select s.slug into v_slug from shops s where s.slug = p_slug or s.handle = p_slug limit 1;

  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) = 0 then
    return jsonb_build_object('ok', false, 'error', 'empty');
  end if;

  if jsonb_typeof(p_items) = 'array' then
    /* أي صنف في الطلب لازم يكون من أصناف المحل نفسه */
    select coalesce(i.value->>'id', '') into v_bad
    from jsonb_array_elements(p_items) as i(value)
    where coalesce(i.value->>'id', '') !~ '^[0-9]+$'
       or not exists (
            select 1 from products p
            where p.slug = v_slug and p.id = (i.value->>'id')::bigint)
    limit 1;
    if v_bad is not null then
      return jsonb_build_object('ok', false, 'error', 'item', 'item', v_bad);
    end if;

    /* والكمية لازم تكون عدد صحيح واحد أو أكتر: صفر أو سالب أو ناقصة = طلب مالوش معنى */
    select coalesce(i.value->>'id', '') into v_bad
    from jsonb_array_elements(p_items) as i(value)
    where coalesce(i.value->>'qty', '') !~ '^[0-9]+$'
       or (i.value->>'qty')::bigint < 1
    limit 1;
    if v_bad is not null then
      return jsonb_build_object('ok', false, 'error', 'qty', 'item', v_bad);
    end if;

    /* سقف ثابت 99 للصنف الواحد: طلب فيه 9,999 ساندوتش مش طلب، ده إصبع زلّ */
    select coalesce(i.value->>'id', '') into v_bad
    from jsonb_array_elements(p_items) as i(value)
    where (i.value->>'qty')::bigint > 99
    limit 1;
    if v_bad is not null then
      return jsonb_build_object('ok', false, 'error', 'qty_max', 'item', v_bad, 'max', 99);
    end if;
  end if;

  return public.order_create_ungated_v2(p_seen_total, p_slug, p_customer, p_phone, p_address, p_notes, p_items,
                                     p_pickup, p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $function$
;

revoke all on function public.order_create_core_v2(numeric, text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text) from public, anon, authenticated;

revoke all on function public.order_create_core(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.order_create_v2(p_seen_total numeric, p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean, p_area text, p_when timestamp with time zone, p_coupon text, p_pay_method text, p_mode text, p_table text, p_hp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('ok',false,'error','bot'); end if;
  begin
    return public.order_create_core_v2(p_seen_total, p_slug,p_customer,p_phone,p_address,p_notes,p_items,p_pickup,p_area,p_when,p_coupon,p_pay_method,p_mode,p_table);
  exception when others then
    if sqlerrm like 'rate_limited%' then
      return jsonb_build_object('ok',false,'error','rate','message',sqlerrm);
    end if;
    raise;
  end;
end $function$
;

revoke all on function public.order_create_v2(numeric, text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text) from public, anon, authenticated;

revoke all on function public.order_create(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.order_create_checked_ungated_v2(p_seen_total numeric, p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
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
  return public.order_create_v2(p_seen_total, p_slug, p_customer, p_phone, p_address, p_notes, p_items, p_pickup,
                             p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $function$
;

revoke all on function public.order_create_checked_ungated_v2(numeric, text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text) from public, anon, authenticated;

revoke all on function public.order_create_checked_ungated(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.order_create_checked_core_v2(p_seen_total numeric, p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  /* البوابة قبل حدود المعدل، عشان محل مقفول مايتكتبلهش صفوف في order_blocked */
  if not exists (select 1 from shops s where s.slug = p_slug and (s.menu_confirmed_at is not null or s.is_demo)) then
    return jsonb_build_object('ok', false, 'error', 'menu');
  end if;
  /* محل قافل دلوقتي: الطلب بيتقبل لو وقته جوه فتحة جاية (طلب مبرمج)، وإلا بيترفض */
  if not public.shop_open_now(p_slug)
     and not (p_when is not null and public.shop_open_at(p_slug, p_when)) then
    return jsonb_build_object('ok', false, 'error', 'closed', 'next_open', public.shop_next_open(p_slug));
  end if;
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.order_create_checked_ungated_v2(p_seen_total, p_slug, p_customer, p_phone, p_address, p_notes, p_items,
                                             p_pickup, p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $function$
;

revoke all on function public.order_create_checked_core_v2(numeric, text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text) from public, anon, authenticated;

revoke all on function public.order_create_checked_core(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.order_create_checked_v2(p_seen_total numeric, p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean, p_area text, p_when timestamp with time zone, p_coupon text, p_pay_method text, p_mode text, p_table text, p_hp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('ok',false,'error','bot'); end if;
  begin
    return public.order_create_checked_core_v2(p_seen_total, p_slug,p_customer,p_phone,p_address,p_notes,p_items,p_pickup,p_area,p_when,p_coupon,p_pay_method,p_mode,p_table);
  exception when others then
    if sqlerrm like 'rate_limited%' then
      return jsonb_build_object('ok',false,'error','rate','message',sqlerrm);
    end if;
    raise;
  end;
end $function$
;

revoke all on function public.order_create_checked_v2(numeric, text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text) from public, anon, authenticated;

revoke all on function public.order_create_checked(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.order_create_attempt_v2(p_seen_total numeric, p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text, p_hp text DEFAULT NULL::text, p_attempt uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hash bytea;
  v_existing public.order_attempt_receipts%rowtype;
  v_result jsonb;
begin
  if p_attempt is null or nullif(p_slug,'') is null then return jsonb_build_object('error','attempt_invalid'); end if;
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('error','bot'); end if;
  v_hash := sha256(convert_to(jsonb_build_array(p_customer, p_phone, p_address, p_notes,
    p_items,p_pickup,p_area,extract(epoch from p_when),p_coupon,p_pay_method,p_mode,p_table)::text,'UTF8'));
  perform pg_advisory_xact_lock(hashtextextended('order-attempt:' || p_slug || ':' || p_attempt::text, 0));
  select * into v_existing from public.order_attempt_receipts where shop_slug=p_slug and attempt=p_attempt;
  if found then
    if v_existing.request_hash <> v_hash then return jsonb_build_object('error','attempt_mismatch'); end if;
    if not exists(select from public.orders where slug=p_slug and id=v_existing.order_id) then
      return jsonb_build_object('error','attempt_removed');
    end if;
    return v_existing.result;
  end if;
  if p_seen_total is null or p_seen_total < 0 or p_seen_total::text in ('NaN','Infinity','-Infinity') then
    return jsonb_build_object('ok',false,'error','checkout_refresh');
  end if;
  v_result := public.order_create_checked_v2(p_seen_total, p_slug,p_customer,p_phone,p_address,p_notes,
    p_items,p_pickup,p_area,p_when,p_coupon,p_pay_method,p_mode,p_table,p_hp);
  if nullif(v_result->>'code','') is not null then
    insert into public.order_attempt_receipts(shop_slug,attempt,request_hash,order_id,result)
    values(p_slug,p_attempt,v_hash,(v_result->>'id')::bigint,v_result);
  end if;
  return v_result;
end $function$
;

revoke all on function public.order_create_attempt_v2(numeric, text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text,uuid) from public, anon, authenticated;

grant execute on function public.order_create_attempt_v2(numeric, text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text,uuid) to anon, authenticated;

notify pgrst, 'reload schema';

commit;
