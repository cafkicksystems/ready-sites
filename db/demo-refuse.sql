-- demo shops refuse real orders, bookings and rentals in the write functions.
--
-- Why: the demo flag was only a UI block. A demo shop still accepted a real order or booking if
-- the create function was called directly, so a visitor could place an order nobody answers.
-- orders already had the orders_demo_guard trigger as a backstop; bookings and rental_bookings
-- had nothing, and the order path raised an exception instead of answering with a reason.
--
-- What this changes, and nothing else:
--   order_create_ungated_v2      - returns {ok:false,error:'demo'} right after the shop row is read
--   booking_create_multi_ungated - same, right after the kind check (covers every booking caller)
--   rental_book_ungated          - same, right after the kind check
--   order_gate_open              - drops the caf-f5ed2 / shop-165e9 exception; both shops now carry
--                                  is_demo, so the is_demo branch above it already covers them
--
-- Every body below is the live definition with one guard added (or one line removed), not retyped.
-- CREATE OR REPLACE keeps the existing grants, so no grant statement is needed.
--
-- Check: a demo shop refuses an order, a booking and a rental through a direct call; a non-demo
-- shop still writes all three.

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
  /* محل ديمو: الطلب مش بيتسجل عليه من أي مسار. الواجهة بتمنع الفورم من الأول، والـtrigger
     orders_demo_guard بيمنع الإدخال على مستوى الجدول، وهنا بنرجّع خطأ مفهوم للمتصل المباشر
     بدل ما ياخد استثناء من غير ما يعرف سببه */
  if coalesce(s.is_demo,false) then return jsonb_build_object('ok',false,'error','demo'); end if;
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


CREATE OR REPLACE FUNCTION public.booking_create_multi_ungated(p_slug text, p_services jsonb, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text, p_party integer DEFAULT 1)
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
  v_sfrom text; v_sto text; v_hor int; v_closed boolean; v_party int; v_party_pricing text; v_heads int; v_books int; v_staffs int; v_heads_all int;
begin
  if coalesce(p_party,1) < 1 or coalesce(p_party,1) > 20 then return jsonb_build_object('ok',false,'error','party','max',20); end if;
  v_party := coalesce(p_party,1);
  /* سعر الحجز: نوع النشاط بيقول هل السعر للفرد ولا للحجز كله، وصاحب المحل يقدر يغيّرها */
  v_party_pricing := coalesce((booking_defaults((select s.template from shops s where s.slug = p_slug)) || coalesce((select s.booking from shops s where s.slug = p_slug),'{}'::jsonb))->>'party_pricing','once');
  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce((select kind from shops where slug = p_slug),'order') <> 'booking' then
    return jsonb_build_object('ok',false,'error','wrong_kind','kind',coalesce((select kind from shops where slug = p_slug),'order'));
  end if;
  /* محل ديمو: مفيش حجز حقيقي عليه. نفس قاعدة الطلبات — رفض واضح قبل أي قراءة أو كتابة،
     عشان الحجز المرفوض مايسيبش أثر ومحدش يستنى رد من محل مش موجود */
  if coalesce((select is_demo from shops where slug = p_slug),false) then
    return jsonb_build_object('ok',false,'error','demo');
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
  select booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb), coalesce(s.closed,false) into v_set, v_closed from shops s where s.slug = p_slug;
  if coalesce(v_closed,false) then return jsonb_build_object('ok',false,'error','closed'); end if;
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
  select count(*), coalesce(sum(coalesce(b.party_size,1)),0) into v_books, v_heads from bookings b
  where b.slug = p_slug and b.b_date = p_date and b.status in ('new','confirmed')
    and (v_staff = '' or b.staff_id = v_staff)
    and (b.b_time::time) < v_end and (b.b_time::time + (b.dur_min||' minutes')::interval) > v_t;
  /* مع الموظفين: الميعاد فيه كراسي بعدد الموظفين، والمجموعة بتاخد كرسي لكل فرد —
     خمسة أفراد مع موظف واحد وعد واحد مش حقيقة، زي ما ١/٣ في السعة مش حقيقة */
  v_staffs := jsonb_array_length(coalesce(v_set->'staff','[]'::jsonb));
  select coalesce(sum(coalesce(b.party_size,1)),0)::int into v_heads_all from bookings b
  where b.slug = p_slug and b.b_date = p_date and b.status in ('new','confirmed')
    and (b.b_time::time) < v_end and (b.b_time::time + (b.dur_min||' minutes')::interval) > v_t;
  if v_staffs > 0 then
    v_cap := least(v_cap, v_staffs);
    if v_staff <> '' and v_books >= 1 then
      return jsonb_build_object('ok',false,'error','full','why','staff','free',greatest(v_cap - v_heads_all,0));
    end if;
    if v_heads_all + v_party > v_cap then
      return jsonb_build_object('ok',false,'error','full','why','staff','free',greatest(v_cap - v_heads_all,0));
    end if;
  else
    if v_heads + v_party > v_cap then return jsonb_build_object('ok',false,'error','full','why','cap'); end if;
  end if;
  v_code := upper(substr(md5(random()::text),1,6));
  if v_party_pricing = 'per_head' then v_total := v_total * v_party; end if;
  insert into bookings(slug,product_id,service_name,service_name_en,staff_id,staff_name,code,customer,phone,notes,b_date,b_time,dur_min,total,status,items,party_size)
  values (p_slug,v_first,left(v_names,200),left(coalesce((select name_en from products where id=v_first),''),200),v_staff,coalesce(v_staff_name,''),v_code,left(coalesce(p_customer,''),120),left(coalesce(trim(p_phone),''),30),left(coalesce(p_notes,''),1000),p_date,to_char(v_t,'HH24:MI'),v_dur,v_total,'new',v_items,v_party)
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id,'code',v_code,'total',v_total,'duration',v_dur,'date',p_date,'time',to_char(v_t,'HH24:MI'),'staff_id',v_staff,'staff_name',coalesce(v_staff_name,''),'status','new','items',v_items,'service_name',v_names,'party',v_party);
end $function$;


CREATE OR REPLACE FUNCTION public.rental_book_ungated(p_slug text, p_unit bigint, p_from date, p_to date, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_price numeric; v_min int; v_nights int; v_total numeric; v_code text; v_id bigint; v_today date := (now() at time zone 'Africa/Cairo')::date; v_busy_from date; v_busy_to date; v_shop_hits int; v_phone_hits int;
begin
  /* الشكل بيتقري من عمود المحل، مش من القالب: عمود kind هو المرجع */
  if coalesce((select kind from shops where slug = p_slug),'order') <> 'rental' then
    return jsonb_build_object('ok', false, 'error', 'wrong_kind', 'kind', coalesce((select kind from shops where slug = p_slug),'order'));
  end if;
  /* محل ديمو: مفيش تأجير حقيقي عليه — رفض واضح قبل أي قراءة أو كتابة */
  if coalesce((select is_demo from shops where slug = p_slug),false) then
    return jsonb_build_object('ok', false, 'error', 'demo');
  end if;
  /* المحل المقفول مؤقتًا مش بياخد حجوزات جديدة، زي الطلبات والمواعيد بالظبط.
     المكان هنا قبل أي قراءة أو كتابة، فالحجز المرفوض مابيسيبش أثر. */
  if coalesce((select closed from shops where slug = p_slug), false) then
    return jsonb_build_object('ok', false, 'error', 'closed');
  end if;
  if p_slug is null or p_unit is null or p_from is null or p_to is null then return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  select price, coalesce(min_days,1) into v_price, v_min from products where id = p_unit and slug = p_slug and active;
  if v_price is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if p_from < v_today then return jsonb_build_object('ok', false, 'error', 'past'); end if;
  if p_to <= p_from then return jsonb_build_object('ok', false, 'error', 'range'); end if;
  v_nights := p_to - p_from;
  if v_nights > 365 then return jsonb_build_object('ok', false, 'error', 'range'); end if;
  if v_nights < v_min then return jsonb_build_object('ok', false, 'error', 'min_days', 'min_days', v_min); end if;
  if length(coalesce(trim(p_phone),'')) < 7 then return jsonb_build_object('ok', false, 'error', 'phone'); end if;
  select count(*) into v_shop_hits from rental_bookings where slug = p_slug and created_at > now() - interval '1 hour';
  if v_shop_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
  select count(*) into v_phone_hits from rental_bookings where slug = p_slug and phone = left(coalesce(trim(p_phone),''),30) and created_at > now() - interval '10 minutes';
  if v_phone_hits >= 4 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
  perform pg_advisory_xact_lock(hashtext('rental:' || p_slug || ':' || p_unit::text)::bigint);
  select d_from, d_to into v_busy_from, v_busy_to from rental_bookings where slug = p_slug and product_id = p_unit and status in ('new','confirmed','blocked') and d_from < p_to and d_to > p_from order by d_from limit 1;
  if found then return jsonb_build_object('ok', false, 'error', 'booked', 'busy_from', v_busy_from, 'busy_to', v_busy_to); end if;
  v_total := v_price * v_nights;
  v_code := upper(substr(md5(random()::text), 1, 6));
  insert into rental_bookings(slug, product_id, code, customer, phone, notes, d_from, d_to, nights, total, status) values (p_slug, p_unit, v_code, left(coalesce(p_customer,''),120), left(coalesce(p_phone,''),30), left(coalesce(p_notes,''),1000), p_from, p_to, v_nights, v_total, 'new') returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id, 'code', v_code, 'nights', v_nights, 'total', v_total, 'd_from', p_from, 'd_to', p_to, 'status', 'new');
end $function$;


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
      else length(regexp_replace(coalesce(s.phone, ''), '[^0-9]', '', 'g')) >= 8
       and regexp_replace(coalesce(s.phone, ''), '[^0-9]', '', 'g') <> '01000000000'
    end
    from shops s
    where s.slug = p_slug or s.handle = p_slug
    limit 1
  ), false);
$function$
