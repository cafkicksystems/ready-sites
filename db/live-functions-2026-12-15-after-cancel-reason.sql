-- booking_admin(text)
CREATE OR REPLACE FUNCTION public.booking_admin(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return null; end if;
  return jsonb_build_object(
    'settings', (select booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb) from shops s where s.slug = p_slug),
    'services', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'category',p.category,'image',p.image,'descr',p.descr,'sort',p.sort,'dur_min',p.dur_min,'active',p.active) order by p.sort,p.id),'[]'::jsonb) from products p where p.slug = p_slug),
    'bookings', (select coalesce(jsonb_agg(to_jsonb(b) order by b.b_date desc, b.b_time desc, b.id desc),'[]'::jsonb) from bookings b where b.slug = p_slug and b.b_date >= (now() at time zone 'Africa/Cairo')::date - 60)
  );
end $function$
;

-- booking_cancel(text,text,text,text)
CREATE OR REPLACE FUNCTION public.booking_cancel(p_code text, p_phone text, p_slug text DEFAULT NULL::text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$

declare b bookings%rowtype; v_phone text; v_start timestamp; v_slug text; v_key text; v_hits int;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then
    return jsonb_build_object('ok', false, 'error', 'code');
  end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  /* A lookup with no slug still has to be counted. A code that exists pins it to its own shop;
     a code that matches nothing goes into one shared bucket, so leaving the slug out is never
     cheaper than sending it. */
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  if v_key is not null then
    select count(*) into v_hits from booking_lookup_hits
      where slug = v_key and kind = 'cancel' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (v_key, 'cancel');
  end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and norm_phone(phone) = norm_phone(v_phone)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then
    /* No shop was known and nothing matched. Count the guess now, not before the match, so a real
       customer opening an old link never spends this shared allowance. */
    if v_key is null then
      select count(*) into v_hits from booking_lookup_hits
        where slug = '(no-shop)' and kind = 'cancel' and at > now() - interval '1 hour';
      if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
      delete from booking_lookup_hits where at < now() - interval '2 hours';
      insert into booking_lookup_hits(slug, kind) values ('(no-shop)', 'cancel');
    end if;
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if b.status not in ('new','confirmed') then return jsonb_build_object('ok', false, 'error', 'status'); end if;
  v_start := (b.b_date::text || ' ' || coalesce(b.b_time,'00:00'))::timestamp;
  if v_start <= (now() at time zone 'Africa/Cairo') then return jsonb_build_object('ok', false, 'error', 'past'); end if;
  /* حجز مدفوع بيتلغي زي أي حجز، بس الفلوس بتبقى سؤال مفتوح لصاحب المحل: بنعلّم الحجز
     «ملغي بعد الدفع» عشان يظهر في قايمة لوحده لحد ما يقرر. العلامة على الحجز نفسه،
     فإلغاء وترجيع وإلغاء تاني ما بيعملوش عد مكرر. */
  update bookings set status = 'cancelled',
    paid_cancel = coalesce(b.paid,false),
    paid_cancel_at = case when coalesce(b.paid,false) then now() else null end,
    paid_cancel_done_at = null,
    cancel_reason = left(nullif(trim(coalesce(p_reason,'')),''),200)
   where id = b.id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$
;

-- booking_create_core(text,bigint,date,text,text,text,text,text,integer)
CREATE OR REPLACE FUNCTION public.booking_create_core(p_slug text, p_service bigint, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text, p_party integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.booking_create_ungated(p_slug, p_service, p_date, p_time, p_staff, p_customer, p_phone, p_notes, p_party);
end $function$
;

-- booking_create_multi_core(text,jsonb,date,text,text,text,text,text,integer)
CREATE OR REPLACE FUNCTION public.booking_create_multi_core(p_slug text, p_services jsonb, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text, p_party integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.booking_create_multi_ungated(p_slug, p_services, p_date, p_time, p_staff, p_customer, p_phone, p_notes, p_party);
end $function$
;

-- booking_create_multi_ungated(text,jsonb,date,text,text,text,text,text,integer)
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
end $function$
;

-- booking_create_multi(text,jsonb,date,text,text,text,text,text,text,integer)
CREATE OR REPLACE FUNCTION public.booking_create_multi(p_slug text, p_services jsonb, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text, p_hp text DEFAULT NULL::text, p_party integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('ok',false,'error','bot'); end if;
  begin
    return public.booking_create_multi_core(p_slug,p_services,p_date,p_time,p_staff,p_customer,p_phone,p_notes,p_party);
  exception when others then
    if sqlerrm like 'rate_limited%' then
      return jsonb_build_object('ok',false,'error','rate','message',sqlerrm);
    end if;
    raise;
  end;
end $function$
;

-- booking_create_ungated(text,bigint,date,text,text,text,text,text,integer)
CREATE OR REPLACE FUNCTION public.booking_create_ungated(p_slug text, p_service bigint, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text, p_party integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  /* مسار واحد للقواعد: خدمة واحدة = قايمة فيها خدمة واحدة */
  select public.booking_create_multi(p_slug, jsonb_build_array(jsonb_build_object('id', p_service)), p_date, p_time, p_staff, p_customer, p_phone, p_notes, p_party => p_party);
$function$
;

-- booking_create_ungated(text,bigint,date,text,text,text,text,text)
CREATE OR REPLACE FUNCTION public.booking_create_ungated(p_slug text, p_service bigint, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  /* مسار واحد للقواعد: خدمة واحدة = قايمة فيها خدمة واحدة */
  select public.booking_create_multi(p_slug, jsonb_build_array(jsonb_build_object('id', p_service)), p_date, p_time, p_staff, p_customer, p_phone, p_notes);
$function$
;

-- booking_create(text,bigint,date,text,text,text,text,text,text,integer)
CREATE OR REPLACE FUNCTION public.booking_create(p_slug text, p_service bigint, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text, p_hp text DEFAULT NULL::text, p_party integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('ok',false,'error','bot'); end if;
  begin
    return public.booking_create_core(p_slug,p_service,p_date,p_time,p_staff,p_customer,p_phone,p_notes,p_party);
  exception when others then
    if sqlerrm like 'rate_limited%' then
      return jsonb_build_object('ok',false,'error','rate','message',sqlerrm);
    end if;
    raise;
  end;
end $function$
;

-- booking_defaults(text)
CREATE OR REPLACE FUNCTION public.booking_defaults(p_template text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select (case p_template
    when 'carwash' then jsonb_build_object('open','09:00','close','23:00','step',30,'capacity',2,'staff','[]'::jsonb)
    when 'beauty' then jsonb_build_object('open','10:00','close','22:00','step',30,'capacity',1,'staff','[]'::jsonb)
    when 'gym' then jsonb_build_object('open','06:00','close','23:00','step',60,'capacity',3,'staff','[]'::jsonb)
    when 'dental' then jsonb_build_object('open','14:00','close','22:00','step',30,'capacity',1,'staff','[]'::jsonb)
    else jsonb_build_object('open','10:00','close','23:00','step',30,'capacity',1,'staff','[]'::jsonb)
  /* سعر المجموعة: 'once' يعني الحجز بسعر واحد مهما كان عدد الأفراد، و'per_head' يعني السعر لكل فرد.
     الافتراضي لكل الأنواع دلوقتي 'once' (سلوك النهاردة)، لحد ما نوع النشاط يتحدد لكل قالب. */
  end) || jsonb_build_object('closed_days','[]'::jsonb,'breaks','[]'::jsonb,'horizon',21,'party_pricing','once')
$function$
;

-- booking_delete(text,bigint)
CREATE OR REPLACE FUNCTION public.booking_delete(p_slug text, p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_paid boolean;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select paid into v_paid from bookings where id = p_id and slug = p_slug;
  if v_paid is true then
    return jsonb_build_object('ok',false,'error','paid');
  end if;
  delete from bookings where id = p_id and slug = p_slug;
  return jsonb_build_object('ok',true);
end $function$
;

-- booking_paid_cancel_done(text,bigint,text)
CREATE OR REPLACE FUNCTION public.booking_paid_cancel_done(p_slug text, p_id bigint, p_kind text DEFAULT 'booking'::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  if coalesce(p_kind,'booking') = 'rental' then
    update rental_bookings set paid_cancel_done_at = now()
     where id = p_id and slug = p_slug and paid_cancel and paid_cancel_done_at is null;
  else
    update bookings set paid_cancel_done_at = now()
     where id = p_id and slug = p_slug and paid_cancel and paid_cancel_done_at is null;
  end if;
  return found;
end $function$
;

-- booking_paid_cancels(text)
CREATE OR REPLACE FUNCTION public.booking_paid_cancels(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare out jsonb;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return null; end if;
  select coalesce(jsonb_agg(x.j order by x.at desc nulls last), '[]'::jsonb) into out from (
    select b.paid_cancel_at as at, jsonb_build_object(
      'kind','booking','id',b.id,'code',b.code,'customer',b.customer,'phone',b.phone,
      'date',b.b_date,'time',b.b_time,'total',b.total,'service',b.service_name,
      'reason',b.cancel_reason,'at',b.paid_cancel_at) as j
      from bookings b where b.slug = p_slug and b.paid_cancel and b.paid_cancel_done_at is null
    union all
    select r.paid_cancel_at as at, jsonb_build_object(
      'kind','rental','id',r.id,'code',r.code,'customer',r.customer,'phone',r.phone,
      'date',r.d_from,'to',r.d_to,'time',null,'total',r.total,
      'service',coalesce((select p.name from products p where p.id = r.product_id),''),
      'reason',r.cancel_reason,'at',r.paid_cancel_at) as j
      from rental_bookings r where r.slug = p_slug and r.paid_cancel and r.paid_cancel_done_at is null
  ) x;
  return out;
end $function$
;

-- booking_paid(text,bigint,boolean)
CREATE OR REPLACE FUNCTION public.booking_paid(p_slug text, p_id bigint, p_paid boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  update bookings set paid = coalesce(p_paid,true) where id = p_id and slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'paid',coalesce(p_paid,true));
end $function$
;

-- booking_party_add(text,bigint,integer)
CREATE OR REPLACE FUNCTION public.booking_party_add(p_slug text, p_id bigint, p_extra integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings; s shops; v_set jsonb; v_cap int; v_heads int; v_add int; v_staffs int;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s is null then return jsonb_build_object('ok',false,'error','owner'); end if;
  select * into b from bookings where id = p_id and slug = p_slug;
  if b.id is null then return jsonb_build_object('ok',false,'error','missing'); end if;
  /* الزيادة والنقصان من نفس الزرار: p_extra سالب بينقّص، والعدد ما ينزلش تحت واحد */
  v_add := coalesce(p_extra,1);
  if v_add = 0 then return jsonb_build_object('ok',false,'error','invalid'); end if;
  if b.party_size + v_add < 1 then return jsonb_build_object('ok',false,'error','min','party',b.party_size); end if;
  /* السقف ٢٠ بيرفض بصريح الكلام، ما بيقصّش العدد في السر */
  if b.party_size + v_add > 20 then
    return jsonb_build_object('ok',false,'error','party','max',20,'party',b.party_size);
  end if;
  v_set := booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb);
  v_cap := greatest(coalesce((v_set->>'capacity')::int,1),1);
  /* مع الموظفين الكراسي بعدد الموظفين، فكل فرد زيادة بياخد كرسي */
  v_staffs := jsonb_array_length(coalesce(v_set->'staff','[]'::jsonb));
  if v_staffs > 0 then v_cap := least(v_cap, v_staffs); end if;
  select coalesce(sum(coalesce(x.party_size,1)),0) into v_heads from bookings x
   where x.slug = p_slug and x.b_date = b.b_date and x.status in ('new','confirmed') and x.id <> b.id
     and (x.b_time::time) < (b.b_time::time + (b.dur_min||' minutes')::interval)
     and (x.b_time::time + (x.dur_min||' minutes')::interval) > b.b_time::time;
  if v_heads + b.party_size + v_add > v_cap then
    return jsonb_build_object('ok',false,'error','full','party',b.party_size);
  end if;
  update bookings set party_size = b.party_size + v_add where id = b.id;
  return jsonb_build_object('ok',true,'party',b.party_size + v_add);
end $function$
;

-- booking_public(text)
CREATE OR REPLACE FUNCTION public.booking_public(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
select jsonb_build_object(
  'shop', (select jsonb_build_object('slug',s.slug,'template',s.template,'name',s.name,'tagline',s.tagline,'phone',s.phone,'whatsapp',s.whatsapp,'hours',s.hours,'address',s.address,'currency',s.currency,'theme',s.theme,'hero',s.hero) from shops s where s.slug = p_slug),
  'settings', (select booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb) from shops s where s.slug = p_slug),
  'services', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'image',p.image,'category',p.category,'descr',p.descr,'name_en',p.name_en,'descr_en',p.descr_en,'category_en',p.category_en,'sort',p.sort,'dur_min',p.dur_min) order by p.sort,p.id),'[]'::jsonb) from products p where p.slug = p_slug and p.active),
  'busy', (select coalesce(jsonb_agg(jsonb_build_object('p',b.product_id,'s',b.staff_id,'d',b.b_date,'t',b.b_time,'m',b.dur_min,'k',coalesce(b.party_size,1)) order by b.b_date,b.b_time),'[]'::jsonb) from bookings b where b.slug = p_slug and b.status in ('new','confirmed') and b.b_date >= (now() at time zone 'Africa/Cairo')::date and b.b_date <= (now() at time zone 'Africa/Cairo')::date + 60)
);
$function$
;

-- booking_refunded(text,bigint,boolean)
CREATE OR REPLACE FUNCTION public.booking_refunded(p_slug text, p_id bigint, p_refunded boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug=p_slug and owner_user=auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select * into b from bookings where id=p_id and slug=p_slug;
  if b.id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if b.status <> 'cancelled' then return jsonb_build_object('ok',false,'error','status'); end if;
  update bookings set refunded_at = case when p_refunded then now() else null end where id=p_id and slug=p_slug;
  return jsonb_build_object('ok',true,'id',p_id,'refunded',p_refunded);
end $function$
;

-- booking_reminders_fire()
CREATE OR REPLACE FUNCTION public.booking_reminders_fire()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; n int := 0;
begin
  for r in
    select b.id, b.slug, b.code, b.phone, b.service_name, b.b_date, b.b_time
    from bookings b
    where b.status in ('new','confirmed')
      and b.phone is not null and length(regexp_replace(b.phone,'\D','','g')) >= 8
      and ((b.b_date + b.b_time::time) at time zone 'Africa/Cairo') between now() and now() + interval '60 minutes'
      and not exists (select 1 from booking_reminders x where x.booking_id = b.id and x.sent_at is not null)
      and not exists (select 1 from booking_reminders x where x.booking_id = b.id and x.result = 'no_subs')
  loop
    if public.push_ready(r.slug) then
      perform net.http_post(
        url := 'https://preview-tpl.ready-sites.pages.dev/api/push-notify',
        body := jsonb_build_object('code', r.code, 'phone', r.phone, 'slug', r.slug,
                 'title', 'تذكير بموعدك', 'text', coalesce(r.service_name,'') || ' — ' || to_char(r.b_time::time,'HH24:MI')),
        headers := '{"Content-Type":"application/json"}'::jsonb
      );
      insert into booking_reminders(booking_id, slug, code, due_at, sent_at, result)
        values (r.id, r.slug, r.code, ((r.b_date + r.b_time::time) at time zone 'Africa/Cairo'), now(), 'queued')
        on conflict (booking_id) do update set sent_at = now(), result = 'queued';
      n := n + 1;
    else
      insert into booking_reminders(booking_id, slug, code, due_at, result)
        values (r.id, r.slug, r.code, ((r.b_date + r.b_time::time) at time zone 'Africa/Cairo'), 'no_subs')
        on conflict (booking_id) do update set result = 'no_subs' where booking_reminders.sent_at is null;
    end if;
  end loop;
  return n;
end $function$
;

-- booking_reschedule(text,bigint,date,text,text)
CREATE OR REPLACE FUNCTION public.booking_reschedule(p_slug text, p_id bigint, p_date date, p_time text, p_staff text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_dur int; v_set jsonb; v_cap int; v_step int; v_open time; v_close time; v_t time; v_end time;
  v_staff text := coalesce(nullif(trim(p_staff),''),''); v_staff_name text := ''; v_taken int; v_broke int; v_party int;
  v_sfrom text; v_sto text; v_hor int; v_staffs int; v_heads int;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select dur_min, coalesce(party_size,1) into v_dur, v_party from bookings where id = p_id and slug = p_slug;
  if v_dur is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  select booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb) into v_set from shops s where s.slug = p_slug;
  v_open := (v_set->>'open')::time; v_close := (v_set->>'close')::time;
  v_step := greatest(coalesce((v_set->>'step')::int,30),5);
  v_cap := greatest(coalesce((v_set->>'capacity')::int,1),1);
  begin v_t := p_time::time; exception when others then return jsonb_build_object('ok',false,'error','invalid'); end;
  if p_date < (now() at time zone 'Africa/Cairo')::date then return jsonb_build_object('ok',false,'error','past'); end if;
  if v_t < v_open or v_t >= v_close then return jsonb_build_object('ok',false,'error','hours'); end if;
  if jsonb_typeof(coalesce(v_set->'closed_days','[]'::jsonb)) = 'array'
     and (v_set->'closed_days') @> to_jsonb(extract(dow from p_date)::int) then
    return jsonb_build_object('ok',false,'error','closed');
  end if;
  if ((extract(epoch from (v_t - v_open))/60)::int % v_step) <> 0 then return jsonb_build_object('ok',false,'error','slot'); end if;
  v_end := v_t + (v_dur || ' minutes')::interval;
  if v_end > v_close then return jsonb_build_object('ok',false,'error','hours'); end if;
  if jsonb_typeof(coalesce(v_set->'breaks','[]'::jsonb)) = 'array' then
    select count(*) into v_broke from jsonb_array_elements(v_set->'breaks') e
    where nullif(e->>'from','') is not null and nullif(e->>'to','') is not null
      and v_t < (e->>'to')::time and v_end > (e->>'from')::time;
    if v_broke > 0 then return jsonb_build_object('ok',false,'error','closed'); end if;
  end if;
  v_hor := greatest(coalesce((v_set->>'horizon')::int,21),1);
  if p_date > (now() at time zone 'Africa/Cairo')::date + v_hor then return jsonb_build_object('ok',false,'error','far'); end if;
  perform pg_advisory_xact_lock(hashtext('booking:'||p_slug||':'||p_date::text)::bigint);
  if v_staff <> '' then
    select coalesce(e->>'name',''), nullif(e->>'from',''), nullif(e->>'to','')
      into v_staff_name, v_sfrom, v_sto
      from jsonb_array_elements(coalesce(v_set->'staff','[]'::jsonb)) e where e->>'id' = v_staff limit 1;
    if coalesce(v_staff_name,'') = '' then return jsonb_build_object('ok',false,'error','staff'); end if;
    if v_sfrom is not null and v_sto is not null and (v_t < v_sfrom::time or v_end > v_sto::time) then
      return jsonb_build_object('ok',false,'error','closed');
    end if;
  end if;
  /* السعة بتتعد بالرؤوس مش بعدد الحجوزات — نفس اللي مسار الحجز بيحسبه،
     وإلا حجزين فردين في سعة ٣ يعدّوا الاتنين ويفضل المكان مزنوق */
  select coalesce(sum(coalesce(b.party_size,1)),0)::int into v_taken from bookings b
  where b.slug = p_slug and b.id <> p_id and b.b_date = p_date and b.status in ('new','confirmed')
    and (v_staff = '' or b.staff_id = v_staff)
    and (b.b_time::time) < v_end and (b.b_time::time + (b.dur_min||' minutes')::interval) > v_t;
  /* السعة بالرؤوس: اللي في الميعاد + أفراد الحجز اللي بننقله، وإلا حجزين فردين
     يعدّوا في سعة ٣ ويفضل المكان مزنوق من غير ما حد ياخد باله */
  v_staffs := jsonb_array_length(coalesce(v_set->'staff','[]'::jsonb));
  select coalesce(sum(coalesce(b.party_size,1)),0)::int into v_heads from bookings b
  where b.slug = p_slug and b.id <> p_id and b.b_date = p_date and b.status in ('new','confirmed')
    and (b.b_time::time) < v_end and (b.b_time::time + (b.dur_min||' minutes')::interval) > v_t;
  if v_staffs > 0 then
    v_cap := least(v_cap, v_staffs);
    if v_staff <> '' and v_taken >= 1 then return jsonb_build_object('ok',false,'error','full','why','staff'); end if;
    if v_heads + coalesce(v_party,1) > v_cap then
      return jsonb_build_object('ok',false,'error','full','why','staff','free',greatest(v_cap - v_heads,0));
    end if;
  elsif v_taken + coalesce(v_party,1) > v_cap then
    return jsonb_build_object('ok',false,'error','full','why','cap');
  end if;
  update bookings set b_date = p_date, b_time = to_char(v_t,'HH24:MI'), staff_id = v_staff, staff_name = coalesce(v_staff_name,'') where id = p_id and slug = p_slug;
  return jsonb_build_object('ok',true,'id',p_id,'date',p_date,'time',to_char(v_t,'HH24:MI'),'staff_id',v_staff,'staff_name',coalesce(v_staff_name,''));
end $function$
;

-- booking_settings_save(text,jsonb)
CREATE OR REPLACE FUNCTION public.booking_settings_save(p_slug text, p_settings jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return jsonb_build_object('ok',false,'error','auth'); end if;
  if p_settings is null or jsonb_typeof(p_settings) <> 'object' then return jsonb_build_object('ok',false,'error','invalid'); end if;
  update shops set booking = coalesce(booking,'{}'::jsonb) || p_settings, updated_at = now() where slug = p_slug;
  return jsonb_build_object('ok',true,'settings',(select booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb) from shops s where s.slug = p_slug));
end $function$
;

-- booking_status(text,bigint,text)
CREATE OR REPLACE FUNCTION public.booking_status(p_slug text, p_id bigint, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings; s shops; v_set jsonb; v_cap int; v_heads int; v_taken int; v_staffs int;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return jsonb_build_object('ok',false,'error','auth'); end if;
  if p_status not in ('new','confirmed','done','cancelled','no_show') then return jsonb_build_object('ok',false,'error','status'); end if;
  select * into b from bookings where id = p_id and slug = p_slug;
  if b.id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  /* رجوع حجز ملغي (أو لم يحضر) للسعة بياخد رؤوس تاني: لازم نتأكد إن المكان لسه فاضي،
     لأن حجز تاني ممكن يكون خد السعة في الوقت ده بعد ما الحجز ده اتلغى */
  if p_status in ('new','confirmed') and coalesce(b.status,'') not in ('new','confirmed') then
    select * into s from shops where slug = p_slug;
    v_set := booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb);
    v_cap := greatest(coalesce((v_set->>'capacity')::int,1),1);
    perform pg_advisory_xact_lock(hashtext('booking:'||p_slug||':'||b.b_date::text)::bigint);
    v_staffs := jsonb_array_length(coalesce(v_set->'staff','[]'::jsonb));
    select coalesce(sum(coalesce(x.party_size,1)),0)::int into v_heads from bookings x
     where x.slug = p_slug and x.id <> b.id and x.b_date = b.b_date and x.status in ('new','confirmed')
       and (x.b_time::time) < (b.b_time::time + (b.dur_min||' minutes')::interval)
       and (x.b_time::time + (x.dur_min||' minutes')::interval) > b.b_time::time;
    if b.staff_id is not null and b.staff_id <> '' then
      select count(*) into v_taken from bookings x
       where x.slug = p_slug and x.id <> b.id and x.b_date = b.b_date and x.status in ('new','confirmed')
         and x.staff_id = b.staff_id
         and (x.b_time::time) < (b.b_time::time + (b.dur_min||' minutes')::interval)
         and (x.b_time::time + (x.dur_min||' minutes')::interval) > b.b_time::time;
      if v_taken >= 1 then return jsonb_build_object('ok',false,'error','full','why','staff'); end if;
    end if;
    if v_staffs > 0 then v_cap := least(v_cap, v_staffs); end if;
    if v_heads + coalesce(b.party_size,1) > v_cap then
      return jsonb_build_object('ok',false,'error','full','why',case when v_staffs>0 then 'staff' else 'cap' end,'free',greatest(v_cap-v_heads,0));
    end if;
  end if;
  /* «تم» معناها الخدمة اتعملت والفلوس اتاخدت في المحل — بنعلّمها مدفوعة افتراضيًا،
     وصاحب المحل يقدر يقلبها «لم يُدفع» بضغطة لو الحالة غير كده */
  update bookings set status = p_status,
    paid = case when p_status = 'done' and coalesce(b.status,'') <> 'done' and b.paid is null then true else paid end,
    paid_cancel = case when p_status = 'cancelled' then (paid_cancel or coalesce(b.paid,false)) else false end,
    paid_cancel_at = case when p_status = 'cancelled' then coalesce(paid_cancel_at, case when coalesce(b.paid,false) then now() else null end) else null end,
    paid_cancel_done_at = case when p_status = 'cancelled' then paid_cancel_done_at else null end
   where id = p_id and slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'status',p_status);
end $function$
;

-- booking_track(text,text,text)
CREATE OR REPLACE FUNCTION public.booking_track(p_code text, p_phone text, p_slug text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 declare b bookings%rowtype; s shops%rowtype; v_phone text; v_start timestamp; v_slug text; v_key text; v_hits int;
 begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return null; end if;
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and norm_phone(phone) = norm_phone(v_phone)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then
    /* العدّاد على المحاولة الغلط بس، زي rental_track: الحجز الصح مايستهلكش رصيد المحل */
    if v_key is not null then
      select count(*) into v_hits from booking_lookup_hits where slug = v_key and kind = 'track' and at > now() - interval '1 hour';
      if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
      delete from booking_lookup_hits where at < now() - interval '2 hours';
      insert into booking_lookup_hits(slug, kind) values (v_key, 'track');
    else
      /* سلة (no-shop) مشتركة بين كل المحلات: اللي بيحرقها بيقفل البحث من غير slug للكل ساعة،
         فكل لينك بيعمله المنتج لازم ياخد slug المحل معاه. */
      select count(*) into v_hits from booking_lookup_hits where slug = '(no-shop)' and kind = 'track' and at > now() - interval '1 hour';
      if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
      delete from booking_lookup_hits where at < now() - interval '2 hours';
      insert into booking_lookup_hits(slug, kind) values ('(no-shop)', 'track');
    end if;
    return null;
  end if;
  select * into s from shops where slug = b.slug;
  v_start := (b.b_date::text || ' ' || coalesce(b.b_time,'00:00'))::timestamp;
  return jsonb_build_object(
   'code', b.code, 'status', b.status, 'created_at', b.created_at,
   'date', b.b_date, 'time', b.b_time, 'dur_min', b.dur_min,
   'party_size', b.party_size, 'paid', b.paid, 'refunded', (b.refunded_at is not null),
   'service_name', b.service_name,
   'service_name_en', coalesce(nullif(b.service_name_en,''), (select p.name_en from products p where p.id = b.product_id), ''),
   'items', coalesce(b.items, '[]'::jsonb), 'staff_name', b.staff_name, 'total', b.total, 'notes', b.notes,
   'cancellable', (b.status in ('new','confirmed') and v_start > (now() at time zone 'Africa/Cairo')),
   'reviewed',exists(select 1 from reviews r where r.slug=b.slug and r.booking_id=b.id),'shop', jsonb_build_object('name', s.name, 'slug', s.slug, 'handle', s.handle, 'phone', s.phone, 'whatsapp', s.whatsapp, 'currency', s.currency, 'address', s.address)
  );
 end $function$
;

-- coupon_check(text,text,numeric,text)
CREATE OR REPLACE FUNCTION public.coupon_check(p_slug text, p_code text, p_sub numeric DEFAULT 0, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.coupon_eval(p_slug, p_code, p_sub, null::text);
$function$
;

-- coupon_delete(text,bigint)
CREATE OR REPLACE FUNCTION public.coupon_delete(p_slug text, p_id bigint)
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
  delete from coupons where id = p_id and slug = p_slug;
  return true;
end $function$
;

-- coupon_eval(text,text,numeric,text)
CREATE OR REPLACE FUNCTION public.coupon_eval(p_slug text, p_code text, p_sub numeric, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c coupons; v_disc numeric; v_code text := upper(trim(coalesce(p_code,''))); v_ph text := regexp_replace(trim(coalesce(p_phone,'')), '\D', '', 'g');
begin
  if v_code = '' then return jsonb_build_object('ok',false,'error','coupon_missing'); end if;
  select * into c from coupons where slug = p_slug and upper(code) = v_code;
  if c.id is null then return jsonb_build_object('ok',false,'error','coupon_missing'); end if;
  if not c.active then return jsonb_build_object('ok',false,'error','coupon_paused'); end if;
  if c.expires_at is not null and c.expires_at < current_date then return jsonb_build_object('ok',false,'error','coupon_expired'); end if;
  if c.max_uses is not null and c.max_uses > 0 and c.used >= c.max_uses then return jsonb_build_object('ok',false,'error','coupon_used_up'); end if;
  if length(v_ph) >= 7 and exists (
       select 1 from orders o
        where o.slug = p_slug and upper(o.coupon) = v_code
          and coalesce(o.status,'') <> 'cancelled'
          and regexp_replace(coalesce(o.phone,''), '\D', '', 'g') = v_ph) then
    return jsonb_build_object('ok',false,'error','coupon_used_before');
  end if;
  if coalesce(c.min_order,0) > 0 and coalesce(p_sub,0) < c.min_order then
    return jsonb_build_object('ok',false,'error','coupon_min','min',c.min_order);
  end if;
  if c.kind = 'percent' then
    v_disc := round(coalesce(p_sub,0) * least(greatest(c.value,0),100) / 100, 2);
  else
    v_disc := greatest(c.value,0);
  end if;
  v_disc := least(v_disc, coalesce(p_sub,0));
  return jsonb_build_object('ok',true,'code',upper(c.code),'kind',c.kind,'value',c.value,'discount',v_disc);
end $function$
;

-- coupon_list(text)
CREATE OR REPLACE FUNCTION public.coupon_list(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops;
begin
  if auth.uid() is null then return null; end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s is null then return null; end if;
  return (select coalesce(jsonb_agg(to_jsonb(c) order by c.id desc),'[]'::jsonb) from coupons c where c.slug = p_slug);
end $function$
;

-- coupon_save(text,jsonb)
CREATE OR REPLACE FUNCTION public.coupon_save(p_slug text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops; c coupons; v_code text; v_kind text; v_val numeric; v_min numeric; v_max int; v_id bigint; v_exp date;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  v_code := upper(regexp_replace(trim(coalesce(p->>'code','')), '\s+', '', 'g'));
  if length(v_code) < 2 or length(v_code) > 20 or v_code !~ '^[A-Z0-9_-]+$' then
    return jsonb_build_object('ok',false,'error','code');
  end if;
  v_kind := case when p->>'kind' = 'fixed' then 'fixed' else 'percent' end;
  v_val := coalesce((p->>'value')::numeric, 0);
  if v_kind = 'percent' then v_val := least(greatest(v_val,0),100); else v_val := greatest(v_val,0); end if;
  v_min := greatest(coalesce((p->>'min_order')::numeric,0),0);
  if btrim(coalesce(p->>'max_uses','')) <> '' and btrim(p->>'max_uses') !~ '^[0-9]+$' then return jsonb_build_object('ok',false,'error','uses'); end if;
  v_max := case when btrim(coalesce(p->>'max_uses','')) = '' then null when (p->>'max_uses')::int = 0 then null else (p->>'max_uses')::int end;
  v_exp := case when coalesce(p->>'expires_at','') = '' then null else (p->>'expires_at')::date end;
  v_id := nullif(p->>'id','')::bigint;
  if v_id is null then
    insert into coupons(slug, code, kind, value, min_order, max_uses, active, expires_at)
    values (p_slug, v_code, v_kind, v_val, v_min, v_max, coalesce((p->>'active')::boolean,true), v_exp)
    returning * into c;
  else
    update coupons set code=v_code, kind=v_kind, value=v_val, min_order=v_min, max_uses=v_max,
      active=coalesce((p->>'active')::boolean, active), expires_at=v_exp
    where id = v_id and slug = p_slug returning * into c;
    if c.id is null then return jsonb_build_object('ok',false,'error','notfound'); end if;
  end if;
  return jsonb_build_object('ok',true,'coupon',to_jsonb(c));
exception when unique_violation then
  return jsonb_build_object('ok',false,'error','dup');
end $function$
;

-- delivery_defaults(text)
CREATE OR REPLACE FUNCTION public.delivery_defaults(p_template text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
AS $function$
  select case coalesce(p_template,'')
    when 'cafe'     then jsonb_build_object('fee',15,'min',50)
    when 'shop'     then jsonb_build_object('fee',20,'min',100)
    when 'bakery'   then jsonb_build_object('fee',20,'min',80)
    when 'pharmacy' then jsonb_build_object('fee',15,'min',0)
    when 'flowers'  then jsonb_build_object('fee',25,'min',0)
    when 'clothes'  then jsonb_build_object('fee',30,'min',0)
    when 'elec'     then jsonb_build_object('fee',30,'min',0)
    else jsonb_build_object('fee',20,'min',0)
  end;
$function$
;

-- laundry_pickup_calendar(text)
CREATE OR REPLACE FUNCTION public.laundry_pickup_calendar(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((
    select jsonb_build_object('slots',coalesce((
      select jsonb_agg(t.slot order by t.slot)
      from public.laundry_pickup_times(s.hours_struct,s.hours,s.prep_minutes,now()) t
    ),'[]'::jsonb))
    from shops s where s.slug=p_slug and s.template='laundry' and coalesce(s.kind,'order')='order'
      and not coalesce(s.closed,false) and public.order_gate_open(s.slug)
  ),jsonb_build_object('slots','[]'::jsonb))
$function$
;

-- laundry_pickup_minutes(jsonb,text,integer)
CREATE OR REPLACE FUNCTION public.laundry_pickup_minutes(p_hours jsonb, p_text text, p_day integer)
 RETURNS integer[]
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
declare r jsonb; m text[]; h int; n int; a int; b int; s text;
begin
  if jsonb_typeof(p_hours)='array' then
    select value into r from jsonb_array_elements(p_hours)
     where value->>'d'=p_day::text limit 1;
  end if;
  if r is not null then
    if r->>'x'='true' then return null; end if;
    if coalesce(r->>'o','') !~ '^([01]?[0-9]|2[0-3]):[0-5][0-9]$'
      or coalesce(r->>'c','') !~ '^([01]?[0-9]|2[0-3]):[0-5][0-9]$' then return null; end if;
    a := split_part(r->>'o',':',1)::int*60+split_part(r->>'o',':',2)::int;
    b := split_part(r->>'c',':',1)::int*60+split_part(r->>'c',':',2)::int;
  else
    s := lower(translate(trim(coalesce(p_text,'')),'٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹','01234567890123456789'));
    if s ~ '^24[[:space:]]*(ساعة|hours?)$' then return array[0,1440]; end if;
    m := regexp_match(s,'^([0-9]{1,2})(?::([0-9]{2}))?[[:space:]]*(ص|م|am|pm)?[[:space:]]*[-–—][[:space:]]*([0-9]{1,2})(?::([0-9]{2}))?[[:space:]]*(ص|م|am|pm)?$');
    if m is null or ((m[3] is null) <> (m[6] is null)) then return null; end if;
    h:=m[1]::int; n:=coalesce(m[2],'0')::int;
    if n>59 or h>23 or (m[3] is not null and (h<1 or h>12)) then return null; end if;
    a := case when m[3] is null then h else (h%12)+case when m[3] in ('م','pm') then 12 else 0 end end * 60+n;
    h:=m[4]::int; n:=coalesce(m[5],'0')::int;
    if n>59 or h>23 or (m[6] is not null and (h<1 or h>=12)) then return null; end if;
    b := case when m[6] is null then h else (h%12)+case when m[6] in ('م','pm') then 12 else 0 end end * 60+n;
  end if;
  if a=b then return null; end if;
  if b<a then b:=b+1440; end if;
  return array[a,b];
end;
$function$
;

-- laundry_pickup_times(jsonb,text,integer,timestamp with time zone)
CREATE OR REPLACE FUNCTION public.laundry_pickup_times(p_hours jsonb, p_text text, p_prep integer, p_now timestamp with time zone)
 RETURNS TABLE(slot timestamp with time zone)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  with local_days as (
    select ((p_now at time zone 'Africa/Cairo')::date + n) as day
    from generate_series(-1,6) n
  ), bounds as (
    select day, public.laundry_pickup_minutes(p_hours,p_text,extract(dow from day)::int) as hrs from local_days
  ), candidate as (
    select distinct c.t as local_at, (c.t at time zone 'Africa/Cairo') as at
    from bounds b cross join lateral generate_series(b.hrs[1],b.hrs[2]-1,30) m
    cross join lateral (select b.day::timestamp + (m * interval '1 minute') as t) c
  )
  select at from candidate
  where at >= p_now + (greatest(0,coalesce(p_prep,30)) * interval '1 minute')
    and local_at::date < (p_now at time zone 'Africa/Cairo')::date+7
    and at at time zone 'Africa/Cairo'=local_at
  order by at
$function$
;

-- lead_create_core(jsonb)
CREATE OR REPLACE FUNCTION public.lead_create_core(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_phone text; v_id bigint;
begin
  v_phone := regexp_replace(coalesce(p->>'phone',''),'\D','','g');
  if length(v_phone) < 8 then return jsonb_build_object('ok',false,'error','phone'); end if;
  if (select count(*) from leads where phone = v_phone and created_at > now() - interval '10 minutes') >= 2 then
    return jsonb_build_object('ok',false,'error','slow');
  end if;
  insert into leads(shop_slug, template, preset, shop_name, owner_name, phone, email, payment_method, plan_price, note)
  values (nullif(p->>'shop_slug',''), nullif(p->>'template',''), nullif(p->>'preset',''),
          left(coalesce(p->>'shop_name',''),80), left(coalesce(p->>'owner_name',''),80), v_phone,
          left(coalesce(p->>'email',''),120), nullif(p->>'payment_method',''),
          nullif(p->>'plan_price','')::numeric, left(coalesce(p->>'note',''),300))
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end $function$
;

-- lead_create(jsonb,text)
CREATE OR REPLACE FUNCTION public.lead_create(p jsonb, p_hp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('ok',false,'error','bot'); end if;
  begin
    return public.lead_create_core(p);
  exception when others then
    if sqlerrm like 'rate_limited%' then
      return jsonb_build_object('ok',false,'error','rate','message',sqlerrm);
    end if;
    raise;
  end;
end $function$
;

-- lead_get()
CREATE OR REPLACE FUNCTION public.lead_get()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select jsonb_build_object('ok',true,'template',template,'preset',preset,'shop_name',shop_name,
           'owner_name',owner_name,'phone',phone,'email',email,'font',font,'num_style',num_style,
           'structure',structure,'note',note)
    into r from leads where user_id = auth.uid();
  if r is null then return jsonb_build_object('ok',true,'none',true); end if;
  return r;
end $function$
;

-- lead_upsert(jsonb)
CREATE OR REPLACE FUNCTION public.lead_upsert(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_phone text; v_id bigint;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  v_phone := regexp_replace(coalesce(p->>'phone',''),'\D','','g');
  insert into leads(user_id, template, preset, shop_name, owner_name, phone, email, font, num_style, structure, note)
  values (auth.uid(), nullif(p->>'template',''), nullif(p->>'preset',''),
          left(coalesce(p->>'shop_name',''),80), left(coalesce(p->>'owner_name',''),80),
          nullif(v_phone,''), left(coalesce(p->>'email',''),120),
          nullif(p->>'font',''), nullif(p->>'num_style',''),
          case when p->>'structure' in ('a','b','c') then p->>'structure' else null end,
          left(coalesce(p->>'note',''),300))
  on conflict (user_id) where user_id is not null do update set
    template = excluded.template, preset = excluded.preset, shop_name = excluded.shop_name,
    owner_name = excluded.owner_name, phone = excluded.phone, email = excluded.email,
    font = excluded.font, num_style = excluded.num_style, structure = excluded.structure,
    note = excluded.note, created_at = now()
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end $function$
;

-- norm_phone(text)
CREATE OR REPLACE FUNCTION public.norm_phone(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
AS $function$
  select case
           when d = '' then null
           when d like '0020%' then '0' || substr(d, 5)
           when d like '20%' and length(d) = 12 then '0' || substr(d, 3)
           else d
         end
  from (select regexp_replace(translate(coalesce(p,''),'٠١٢٣٤٥٦٧٨٩','0123456789'),'\D','','g') d) s
$function$
;

-- notify_new_row()
CREATE OR REPLACE FUNCTION public.notify_new_row()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_secret text;
        v_kind text := case when tg_table_name = 'bookings' then 'booking' else 'order' end;
begin
  select value into v_secret from app_secrets where name = 'push_secret';
  if v_secret is null then return new; end if;
  begin
    perform net.http_post(
      url := 'https://readysites-eg.pages.dev/api/push-notify',
      headers := jsonb_build_object('Content-Type','application/json','X-Push-Secret',v_secret),
      body := jsonb_build_object('kind',v_kind,'id',new.id),
      timeout_milliseconds := 5000);
  exception when others then null;
  end;
  return new;
end $function$
;

-- order_create_attempt_v2(numeric,text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text,uuid)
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

-- order_create_attempt(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text,uuid)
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

-- order_create_checked_core_v2(numeric,text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text)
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

-- order_create_checked_core(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text)
CREATE OR REPLACE FUNCTION public.order_create_checked_core(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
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
  return public.order_create_checked_ungated(p_slug, p_customer, p_phone, p_address, p_notes, p_items,
                                             p_pickup, p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $function$
;

-- order_create_checked_ungated_v2(numeric,text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text)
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

-- order_create_checked_ungated(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text)
CREATE OR REPLACE FUNCTION public.order_create_checked_ungated(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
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
end $function$
;

-- order_create_checked_v2(numeric,text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text)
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

-- order_create_checked(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text)
CREATE OR REPLACE FUNCTION public.order_create_checked(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean, p_area text, p_when timestamp with time zone, p_coupon text, p_pay_method text, p_mode text, p_table text, p_hp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('ok',false,'error','bot'); end if;
  begin
    return public.order_create_checked_core(p_slug,p_customer,p_phone,p_address,p_notes,p_items,p_pickup,p_area,p_when,p_coupon,p_pay_method,p_mode,p_table);
  exception when others then
    if sqlerrm like 'rate_limited%' then
      return jsonb_build_object('ok',false,'error','rate','message',sqlerrm);
    end if;
    raise;
  end;
end $function$
;

-- order_create_core_v2(numeric,text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text)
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

-- order_create_core(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text)
CREATE OR REPLACE FUNCTION public.order_create_core(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean, p_area text, p_when timestamp with time zone, p_coupon text, p_pay_method text, p_mode text, p_table text)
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

  return public.order_create_ungated(p_slug, p_customer, p_phone, p_address, p_notes, p_items,
                                     p_pickup, p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $function$
;

-- order_create_ungated_v2(numeric,text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text)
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
end $function$
;

-- order_create_ungated(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text)
CREATE OR REPLACE FUNCTION public.order_create_ungated(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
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
end $function$
;

-- order_create_v2(numeric,text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text)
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

-- order_create(text,text,text,text,text,jsonb,boolean,text,timestamp with time zone,text,text,text,text,text)
CREATE OR REPLACE FUNCTION public.order_create(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean, p_area text, p_when timestamp with time zone, p_coupon text, p_pay_method text, p_mode text, p_table text, p_hp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('ok',false,'error','bot'); end if;
  begin
    return public.order_create_core(p_slug,p_customer,p_phone,p_address,p_notes,p_items,p_pickup,p_area,p_when,p_coupon,p_pay_method,p_mode,p_table);
  exception when others then
    if sqlerrm like 'rate_limited%' then
      return jsonb_build_object('ok',false,'error','rate','message',sqlerrm);
    end if;
    raise;
  end;
end $function$
;

-- order_delete(text,bigint)
CREATE OR REPLACE FUNCTION public.order_delete(p_slug text, p_order bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  /* idempotent: ضغطة تانية أو تابين مفتوحين مش بيرجعوا خطأ ومش بيكرروا حاجة */
  update orders set archived_at = coalesce(archived_at, now())
   where id = p_order and slug = p_slug;
  return true;
end $function$
;

-- order_gate_open(text)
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
$function$
;

-- order_open_for_proof(text,text)
CREATE OR REPLACE FUNCTION public.order_open_for_proof(p_code text, p_phone text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from orders o
    where o.code = upper(trim(coalesce(p_code,'')))
      and norm_phone(o.phone) is not distinct from norm_phone(p_phone)
      and o.status in ('new','confirmed')
  );
$function$
;

-- order_pay_proof(text,text,text,text)
CREATE OR REPLACE FUNCTION public.order_pay_proof(p_code text, p_phone text, p_path text, p_method text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id bigint; v_slug text; v_state text; v_key text; v_hits int;
begin
  if nullif(trim(p_code),'') is null or nullif(trim(p_phone),'') is null or nullif(trim(p_path),'') is null then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  select id, slug, pay_state into v_id, v_slug, v_state from orders
   where upper(code) = upper(trim(p_code)) and phone = left(trim(p_phone),30) limit 1;
  if v_id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  /*rs-laundry-no-proof*/
  if exists(select 1 from shops where slug=v_slug and template='laundry') then return jsonb_build_object('ok',false,'error','laundry_estimate'); end if;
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
end $function$
;

-- order_pay_verify(text,bigint,boolean,text)
CREATE OR REPLACE FUNCTION public.order_pay_verify(p_slug text, p_id bigint, p_ok boolean, p_reason text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  update orders set pay_state = case when p_ok then 'confirmed' else 'rejected' end,
                    pay_note = case when p_ok then '' else left(btrim(coalesce(p_reason,'')),200) end,
                    status = case when p_ok then 'confirmed' else status end,
                    status_at = now()
   where id = p_id and slug = p_slug and pay_state = 'awaiting';
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'pay_state',case when p_ok then 'confirmed' else 'rejected' end);
end $function$
;

-- order_refunded(text,bigint,boolean)
CREATE OR REPLACE FUNCTION public.order_refunded(p_slug text, p_id bigint, p_refunded boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare o orders;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug=p_slug and owner_user=auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select * into o from orders where id=p_id and slug=p_slug;
  if o.id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  /* الفلوس اللي اتدفعت على طلب اتلغى: صاحب المحل بيسجّل إنه رجّعها، مش البرنامج بيفترض */
  if o.status <> 'cancelled' then return jsonb_build_object('ok',false,'error','status'); end if;
  update orders set refunded_at = case when p_refunded then now() else null end where id=p_id and slug=p_slug;
  return jsonb_build_object('ok',true,'id',p_id,'refunded',p_refunded);
end $function$
;

-- order_restore(text,bigint)
CREATE OR REPLACE FUNCTION public.order_restore(p_slug text, p_order bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  update orders set archived_at = null where id = p_order and slug = p_slug;
  return true;
end $function$
;

-- order_status(text,bigint,text)
CREATE OR REPLACE FUNCTION public.order_status(p_slug text, p_order bigint, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := lower(coalesce(p_status,'new')); v_row record;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug=p_slug and owner_user=auth.uid()) then return false; end if;
  if v not in ('new','preparing','ready','done','cancelled') then return false; end if;
  /* استخدام الكوبون بيرجع مرة واحدة بس لما الطلب يتلغي فعلاً، والعلامة على الطلب نفسه هي اللي
     بتضمن ده: التحديث مش بيحصل غير لو العلامة لسه false، فمفيش إرجاع مرتين مهما اتنادى الأمر.
     ولو الطلب رجع من الإلغاء لحالة شغالة، الاستخدام بيترجع يتحسب تاني عشان الحد الأقصى ما يتفتحش. */
  if v = 'cancelled' then
    update orders set coupon_released = true
      where id = p_order and slug = p_slug and coalesce(coupon,'') <> '' and coupon_released = false
      returning slug, coupon into v_row;
    if found then
      update coupons set used = greatest(0, coalesce(used,0) - 1)
        where slug = v_row.slug and upper(code) = upper(v_row.coupon);
    end if;
  else
    update orders set coupon_released = false
      where id = p_order and slug = p_slug and coalesce(coupon,'') <> '' and coupon_released = true
      returning slug, coupon into v_row;
    if found then
      update coupons set used = coalesce(used,0) + 1
        where slug = v_row.slug and upper(code) = upper(v_row.coupon);
    end if;
  end if;
  update orders set status_times = case when coalesce(status_times,'{}'::jsonb) ? v then status_times else coalesce(status_times,'{}'::jsonb) || jsonb_build_object(v, to_jsonb(now())) end, status=v, status_at=now() where id=p_order and slug=p_slug;
  return true;
end $function$
;

-- order_track(text,text,text)
CREATE OR REPLACE FUNCTION public.order_track(p_code text, p_phone text, p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    'total',o.total,'items',o.items,'address',o.address,'fee',o.fee,'area',o.area,'when_text',o.when_text,'estimate',coalesce(s.template='laundry',false) /*rs-laundry-track*/,
    'pay_state',o.pay_state,'pay_method',o.pay_method,'svc_mode',o.svc_mode,'table',o.table_no,'cod_fee',coalesce(o.cod_fee,0),'pay_note',o.pay_note,'refunded',(o.refunded_at is not null),'has_proof',(o.proof_path <> ''),
    'reviewed',exists(select 1 from reviews r where r.slug=o.slug and r.order_id=o.id),'shop',jsonb_build_object('name',s.name,'name_en',s.name_en,'address',s.address,'address_en',s.address_en,'slug',s.slug,'phone',s.phone,'whatsapp',s.whatsapp,'currency',s.currency,'handle',s.handle,'lang',coalesce(s.lang,'ar')));
end $function$
;

-- order_track(text,text)
CREATE OR REPLACE FUNCTION public.order_track(p_code text, p_phone text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.order_track(p_code, p_phone, null);
$function$
;

-- orders_demo_guard()
CREATE OR REPLACE FUNCTION public.orders_demo_guard()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if exists (select 1 from public.shops s where s.slug = new.slug and coalesce(s.is_demo,false)) then
    raise exception 'demo_shop: الطلبات على محل تجريبي مش بتتسجل' using errcode = 'P0001';
  end if;
  return new;
end $function$
;

-- policy_defaults(text)
CREATE OR REPLACE FUNCTION public.policy_defaults(p_template text)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select jsonb_build_object(
    'delivery_min', case p_template
      when 'cafe' then 45 when 'restaurant' then 45 when 'bakery' then 60
      when 'shop' then 60 when 'pharmacy' then 120 when 'flowers' then 180
      when 'clothes' then 2880 when 'elec' then 2880 else 120 end,
    'return_days', case p_template
      when 'clothes' then 14 when 'elec' then 14 when 'shop' then 3
      when 'cafe' then 0 when 'restaurant' then 0 when 'bakery' then 0 else 3 end,
    'cancel_hours', case p_template
      when 'cafe' then 1 when 'restaurant' then 1 when 'bakery' then 2 else 2 end
  )
$function$
;

-- push_claim_code(text)
CREATE OR REPLACE FUNCTION public.push_claim_code(p_code text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id bigint;
begin
  select o.id into v_id from orders o where upper(o.code) = upper(trim(coalesce(p_code,'')))
    and o.created_at > now() - interval '1 day' order by o.created_at desc limit 1;
  if v_id is null then return true; end if;
  return public.push_claim('order', v_id);
end $function$
;

-- push_claim(text,bigint)
CREATE OR REPLACE FUNCTION public.push_claim(p_kind text, p_id bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_kind,'') not in ('order','booking') or p_id is null then return false; end if;
  insert into push_send_log(kind,row_id) values (p_kind,p_id) on conflict do nothing;
  return found;
end $function$
;

-- push_mark(text,boolean,text)
CREATE OR REPLACE FUNCTION public.push_mark(p_endpoint text, p_ok boolean, p_secret text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if nullif(trim(coalesce(p_secret,'')),'') is null then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  update push_subs set last_ok = case when p_ok then now() else last_ok end,
                       fails   = case when p_ok then 0 else fails + 1 end
   where endpoint = left(p_endpoint,600) and secret = p_secret;
  if not found then return jsonb_build_object('ok',false,'error','auth'); end if;
  delete from push_subs where endpoint = left(p_endpoint,600) and secret = p_secret and fails >= 5;
  return jsonb_build_object('ok',true);
end $function$
;

-- push_ready(text)
CREATE OR REPLACE FUNCTION public.push_ready(p_slug text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists(select 1 from push_subs s where s.slug = p_slug and coalesce(s.fails,0) < 5)
$function$
;

-- push_sub_drop(text)
CREATE OR REPLACE FUNCTION public.push_sub_drop(p_endpoint text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from push_subs p using shops s
   where p.endpoint = left(p_endpoint,600) and s.slug = p.slug and s.owner_user = auth.uid();
  return jsonb_build_object('ok',true);
end $function$
;

-- push_sub_save(text,text,text,text,text)
CREATE OR REPLACE FUNCTION public.push_sub_save(p_slug text, p_endpoint text, p_p256dh text, p_auth text, p_ua text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops%rowtype;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  if length(coalesce(p_endpoint,'')) < 20 or length(coalesce(p_p256dh,'')) < 20 then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  insert into push_subs(slug,endpoint,p256dh,auth,ua)
  values (s.slug, left(p_endpoint,600), left(p_p256dh,200), left(coalesce(p_auth,''),120), left(coalesce(p_ua,''),200))
  on conflict (endpoint) do update set slug=excluded.slug, p256dh=excluded.p256dh, auth=excluded.auth, ua=excluded.ua, fails=0;
  return jsonb_build_object('ok',true);
end $function$
;

-- push_targets_row(text,bigint)
CREATE OR REPLACE FUNCTION public.push_targets_row(p_kind text, p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_slug text; v_code text; v_subs jsonb;
begin
  if p_kind = 'booking' then
    select b.slug, b.code into v_slug, v_code from bookings b where b.id = p_id;
  else
    select o.slug, o.code into v_slug, v_code from orders o where o.id = p_id;
  end if;
  if v_slug is null then return null; end if;
  select coalesce(jsonb_agg(jsonb_build_object('endpoint',p.endpoint,'p256dh',p.p256dh,'auth',p.auth,'secret',p.secret)),'[]'::jsonb)
    into v_subs from push_subs p where p.slug = v_slug;
  return jsonb_build_object('slug', v_slug, 'code', v_code, 'subs', v_subs);
end $function$
;

-- push_targets(text,text)
CREATE OR REPLACE FUNCTION public.push_targets(p_code text, p_phone text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('endpoint',p.endpoint,'p256dh',p.p256dh,'auth',p.auth,'secret',p.secret)),'[]'::jsonb)
  from push_subs p
  join orders o on o.slug = p.slug
  where upper(o.code) = upper(trim(coalesce(p_code,'')))
    and norm_phone(o.phone) is not distinct from norm_phone(p_phone)
    and o.created_at > now() - interval '1 day';
$function$
;

-- receipt_owned_by(text)
CREATE OR REPLACE FUNCTION public.receipt_owned_by(p_code text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from orders o join shops s on s.slug = o.slug
                 where o.code = upper(trim(coalesce(p_code,''))) and s.owner_user = auth.uid());
$function$
;

-- reminder_gap(text)
CREATE OR REPLACE FUNCTION public.reminder_gap(p_slug text)
 RETURNS integer
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select count(*)::int
  from bookings b
  join booking_reminders r on r.booking_id = b.id
  where b.slug = p_slug
    and b.status in ('new','confirmed')
    and r.sent_at is null and r.result = 'no_subs'
    and ((b.b_date + b.b_time::time) at time zone 'Africa/Cairo') > now()
    and ((b.b_date + b.b_time::time) at time zone 'Africa/Cairo') <= now() + interval '60 minutes'
$function$
;

-- rental_admin(text)
CREATE OR REPLACE FUNCTION public.rental_admin(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return null;
  end if;
  return jsonb_build_object(
    'bookings', (select coalesce(jsonb_agg(to_jsonb(b) order by b.d_from, b.id),'[]'::jsonb)
                 from rental_bookings b where b.slug = p_slug),
    'units', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,
                'min_days',p.min_days,'active',p.active) order by p.sort, p.id),'[]'::jsonb)
              from products p where p.slug = p_slug)
  );
end $function$
;

-- rental_block(text,bigint,date,date,text)
CREATE OR REPLACE FUNCTION public.rental_block(p_slug text, p_unit bigint, p_from date, p_to date, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id bigint; v_busy_from date; v_busy_to date;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok', false, 'error', 'auth');
  end if;
  if not exists (select 1 from products where id = p_unit and slug = p_slug) then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  if p_from is null or p_to is null or p_to <= p_from then
    return jsonb_build_object('ok', false, 'error', 'range');
  end if;
  perform pg_advisory_xact_lock(hashtext('rental:' || p_slug || ':' || p_unit::text)::bigint);
  select d_from, d_to into v_busy_from, v_busy_to
    from rental_bookings
   where slug = p_slug and product_id = p_unit and status in ('new','confirmed','blocked')
     and d_from < p_to and d_to > p_from
   order by d_from limit 1;
  if found then
    return jsonb_build_object('ok', false, 'error', 'booked', 'busy_from', v_busy_from, 'busy_to', v_busy_to);
  end if;
  insert into rental_bookings(slug, product_id, code, customer, phone, notes, d_from, d_to, nights, total, status)
  values (p_slug, p_unit, '', '', '', left(coalesce(p_note,''),1000), p_from, p_to, p_to - p_from, 0, 'blocked')
  returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $function$
;

-- rental_book_ungated(text,bigint,date,date,text,text,text)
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
end $function$
;

-- rental_book(text,bigint,date,date,text,text,text)
CREATE OR REPLACE FUNCTION public.rental_book(p_slug text, p_unit bigint, p_from date, p_to date, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.rental_book_ungated(p_slug, p_unit, p_from, p_to, p_customer, p_phone, p_notes);
end $function$
;

-- rental_cancel(text,text,text,text)
CREATE OR REPLACE FUNCTION public.rental_cancel(p_code text, p_phone text, p_slug text DEFAULT NULL::text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b rental_bookings%rowtype; v_phone text; v_slug text; v_key text; v_hits int;
begin
  v_phone := regexp_replace(coalesce(p_phone,''),'[^0-9]','','g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return jsonb_build_object('ok',false,'error','code'); end if;
  v_slug := nullif(trim(coalesce(p_slug,'')),'');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return jsonb_build_object('ok',false,'error','not_found'); end if;
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from rental_bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  if v_key is not null then
    select count(*) into v_hits from booking_lookup_hits where slug = v_key and kind = 'rcancel' and at > now() - interval '1 hour';
    if v_hits >= 60 then return jsonb_build_object('ok',false,'error','busy'); end if;
    delete from booking_lookup_hits where at < now() - interval '2 hours';
    insert into booking_lookup_hits(slug, kind) values (v_key, 'rcancel');
  end if;
  select * into b from rental_bookings
   where upper(code) = upper(trim(p_code)) and norm_phone(phone) = norm_phone(v_phone)
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if coalesce(b.status,'') not in ('new','confirmed') then return jsonb_build_object('ok',false,'error','status'); end if;
  if b.d_from is null or b.d_from <= (now() at time zone 'Africa/Cairo')::date then return jsonb_build_object('ok',false,'error','started'); end if;
  update rental_bookings set status = 'cancelled',
    paid_cancel = coalesce(b.paid,false),
    paid_cancel_at = case when coalesce(b.paid,false) then now() else null end,
    paid_cancel_done_at = null,
    cancel_reason = left(nullif(trim(coalesce(p_reason,'')),''),200)
   where id = b.id;
  return jsonb_build_object('ok',true,'status','cancelled');
end $function$
;

-- rental_delete(text,bigint)
CREATE OR REPLACE FUNCTION public.rental_delete(p_slug text, p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_status text;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select status into v_status from rental_bookings where id = p_id and slug = p_slug;
  if v_status = 'confirmed' then
    return jsonb_build_object('ok',false,'error','confirmed');
  end if;
  delete from rental_bookings where id = p_id and slug = p_slug;
  return jsonb_build_object('ok',true);
end $function$
;

-- rental_paid(text,bigint,boolean)
CREATE OR REPLACE FUNCTION public.rental_paid(p_slug text, p_id bigint, p_paid boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  update rental_bookings set paid = coalesce(p_paid,true) where id = p_id and slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'paid',coalesce(p_paid,true));
end $function$
;

-- rental_public(text)
CREATE OR REPLACE FUNCTION public.rental_public(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select jsonb_build_object( 'shop', (select jsonb_build_object('slug',s.slug,'template',s.template,'name',s.name,'tagline',s.tagline, 'phone',s.phone,'whatsapp',s.whatsapp,'hours',s.hours,'address',s.address,'currency',s.currency, 'theme',s.theme,'hero',s.hero) from shops s where s.slug = p_slug), 'units', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'image',p.image, 'name_en',p.name_en,'category',p.category,'category_en',p.category_en,'descr',p.descr,'descr_en',p.descr_en,'sort',p.sort,'min_days',p.min_days) order by p.sort, p.id),'[]'::jsonb) from products p where p.slug = p_slug and p.active), 'busy', (select coalesce(jsonb_agg(jsonb_build_object('u',b.product_id,'a',b.d_from,'b',b.d_to,'k',b.status) order by b.d_from, b.id),'[]'::jsonb) from rental_bookings b where b.slug = p_slug and b.status in ('new','confirmed','blocked') and b.d_to >= (now() at time zone 'Africa/Cairo')::date) ); $function$
;

-- rental_refunded(text,bigint,boolean)
CREATE OR REPLACE FUNCTION public.rental_refunded(p_slug text, p_id bigint, p_refunded boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b rental_bookings;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select * into b from rental_bookings where id = p_id and slug = p_slug;
  if b.id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if b.status <> 'cancelled' then return jsonb_build_object('ok',false,'error','status'); end if;
  update rental_bookings set refunded_at = case when p_refunded then now() else null end where id = p_id and slug = p_slug;
  return jsonb_build_object('ok',true,'id',p_id,'refunded',p_refunded);
end $function$
;

-- rental_status(text,bigint,text)
CREATE OR REPLACE FUNCTION public.rental_status(p_slug text, p_id bigint, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  if coalesce(p_status,'') not in ('new','confirmed','cancelled') then return false; end if;
  update rental_bookings
     set status = p_status,
         paid = case when p_status = 'confirmed' and paid is null then true else paid end,
         paid_cancel = case when p_status = 'cancelled' then (paid_cancel or coalesce(paid,false)) else false end,
         paid_cancel_at = case when p_status = 'cancelled' then coalesce(paid_cancel_at, case when coalesce(paid,false) then now() else null end) else null end,
         paid_cancel_done_at = case when p_status = 'cancelled' then paid_cancel_done_at else null end
   where id = p_id and slug = p_slug and status <> 'blocked';
  return found;
end $function$
;

-- rental_track(text,text,text)
CREATE OR REPLACE FUNCTION public.rental_track(p_code text, p_phone text, p_slug text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 declare b rental_bookings%rowtype; s shops%rowtype; v_slug text; v_key text; v_hits int;
 begin
  if length(trim(coalesce(p_code,''))) < 4 then return null; end if;
  v_slug := nullif(trim(coalesce(p_slug,'')), '');
  if v_slug is not null and not exists (select 1 from shops where slug = v_slug) then return null; end if;
  v_key := v_slug;
  if v_key is null then
    select slug into v_key from rental_bookings where upper(code) = upper(trim(p_code)) order by created_at desc limit 1;
    v_slug := v_key;
  end if;
  select * into b from rental_bookings
   where upper(code) = upper(trim(p_code))
     and norm_phone(phone) = norm_phone(p_phone)
     and status <> 'blocked'
     and (v_slug is null or slug = v_slug)
   order by created_at desc limit 1;
  if b.id is null then
    /* العدّاد على المحاولة الغلط بس: العميل بيفتح حجزه كتير وماينفعش ياخد «مشغول» */
    if v_key is not null then
      select count(*) into v_hits from booking_lookup_hits where slug = v_key and kind = 'track' and at > now() - interval '1 hour';
      if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
      delete from booking_lookup_hits where at < now() - interval '2 hours';
      insert into booking_lookup_hits(slug, kind) values (v_key, 'track');
    else
      /* سلة (no-shop) مشتركة بين كل المحلات: اللي بيحرقها بيقفل البحث من غير slug للكل ساعة،
         فكل لينك بيعمله المنتج لازم ياخد slug المحل معاه. */
      select count(*) into v_hits from booking_lookup_hits where slug = '(no-shop)' and kind = 'track' and at > now() - interval '1 hour';
      if v_hits >= 60 then return jsonb_build_object('ok', false, 'error', 'busy'); end if;
      delete from booking_lookup_hits where at < now() - interval '2 hours';
      insert into booking_lookup_hits(slug, kind) values ('(no-shop)', 'track');
    end if;
    return null;
  end if;
  select * into s from shops where slug = b.slug;
  return jsonb_build_object(
   'code', b.code, 'status', b.status, 'created_at', b.created_at,
   'date_from', b.d_from, 'date_to', b.d_to, 'nights', b.nights, 'total', b.total, 'notes', b.notes, 'paid', b.paid, 'refunded_at', b.refunded_at,
   'unit_name', coalesce((select p.name from products p where p.id = b.product_id), ''),
   'unit_name_en', coalesce((select p.name_en from products p where p.id = b.product_id), ''),
   'reviewed',exists(select 1 from reviews r where r.slug=b.slug and r.rental_id=b.id),'shop', jsonb_build_object('name', s.name, 'name_en', s.name_en, 'slug', s.slug, 'handle', s.handle, 'template', s.template, 'phone', s.phone, 'whatsapp', s.whatsapp, 'currency', s.currency, 'address', s.address)
  );
 end $function$
;

-- rental_unblock(text,bigint)
CREATE OR REPLACE FUNCTION public.rental_unblock(p_slug text, p_id bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  delete from rental_bookings where id = p_id and slug = p_slug and status = 'blocked';
  return found;
end $function$
;

-- retired_shop_contact(text)
CREATE OR REPLACE FUNCTION public.retired_shop_contact(p_phone text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case when n = '01000000000' or n !~ '^[0-9]{8,15}$' or n ~ '0{6,}$' then '' else n end
  from (select regexp_replace(coalesce(p_phone,''),'[^0-9]','','g') as n) a;
$function$
;

-- review_create_booking(text,text,text,integer,text)
CREATE OR REPLACE FUNCTION public.review_create_booking(p_slug text, p_code text, p_phone text, p_rating integer, p_text text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings; v_ph text := regexp_replace(coalesce(p_phone,''),'\D','','g');
begin
  if p_rating is null or p_rating < 1 or p_rating > 5 then return jsonb_build_object('ok',false,'error','rating'); end if;
  select * into b from bookings where slug = p_slug and code = upper(trim(coalesce(p_code,''))) limit 1;
  if b.id is null then return jsonb_build_object('ok',false,'error','order'); end if;
  if norm_phone(b.phone) is distinct from norm_phone(v_ph) then return jsonb_build_object('ok',false,'error','order'); end if;
  if coalesce(b.status,'new') = 'cancelled' then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if (b.b_date + coalesce(nullif(b.b_time,'')::time,'00:00'::time)) > (now() at time zone 'Africa/Cairo')
     then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if exists (select 1 from reviews where slug = p_slug and booking_id = b.id) then return jsonb_build_object('ok',false,'error','exists'); end if;
  insert into reviews(slug, booking_id, code, phone, name, rating, text)
  values (p_slug, b.id, b.code, left(v_ph,20), left(coalesce(b.customer,''),120), p_rating, left(coalesce(p_text,''),600));
  return jsonb_build_object('ok',true,'rating',p_rating);
end $function$
;

-- review_create_rental(text,text,text,integer,text)
CREATE OR REPLACE FUNCTION public.review_create_rental(p_slug text, p_code text, p_phone text, p_rating integer, p_text text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r rental_bookings; v_ph text := regexp_replace(coalesce(p_phone,''),'\D','','g');
begin
  if p_rating is null or p_rating < 1 or p_rating > 5 then return jsonb_build_object('ok',false,'error','rating'); end if;
  select * into r from rental_bookings where slug = p_slug and code = upper(trim(coalesce(p_code,''))) limit 1;
  if r.id is null then return jsonb_build_object('ok',false,'error','order'); end if;
  if norm_phone(r.phone) is distinct from norm_phone(v_ph) then return jsonb_build_object('ok',false,'error','order'); end if;
  if coalesce(r.status,'new') = 'cancelled' then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if coalesce(r.d_to, r.d_from) >= (now() at time zone 'Africa/Cairo')::date
     then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if exists (select 1 from reviews where slug = p_slug and rental_id = r.id) then return jsonb_build_object('ok',false,'error','exists'); end if;
  insert into reviews(slug, rental_id, code, phone, name, rating, text)
  values (p_slug, r.id, r.code, left(v_ph,20), left(coalesce(r.customer,''),120), p_rating, left(coalesce(p_text,''),600));
  return jsonb_build_object('ok',true,'rating',p_rating);
end $function$
;

-- review_create(text,text,text,integer,text,text)
CREATE OR REPLACE FUNCTION public.review_create(p_slug text, p_code text, p_phone text, p_rating integer, p_text text DEFAULT ''::text, p_name text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

-- review_delete(text,bigint)
CREATE OR REPLACE FUNCTION public.review_delete(p_slug text, p_id bigint)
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
  delete from reviews where id = p_id and slug = p_slug;
  return true;
end $function$
;

-- review_list(text)
CREATE OR REPLACE FUNCTION public.review_list(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops;
begin
  if auth.uid() is null then return null; end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s is null then return null; end if;
  return (select coalesce(jsonb_agg(to_jsonb(r) order by r.id desc),'[]'::jsonb) from reviews r where r.slug = p_slug);
end $function$
;

-- review_reply(text,bigint,text)
CREATE OR REPLACE FUNCTION public.review_reply(p_slug text, p_id bigint, p_text text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops; t text;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s is null then return jsonb_build_object('ok',false,'error','owner'); end if;
  if not exists (select 1 from reviews where id = p_id and slug = p_slug) then
    return jsonb_build_object('ok',false,'error','missing');
  end if;
  t := nullif(btrim(coalesce(p_text,'')),'');
  if t is null then
    update reviews set reply = null, reply_at = null where id = p_id and slug = p_slug;
  else
    update reviews set reply = left(t, 800), reply_at = now() where id = p_id and slug = p_slug;
  end if;
  return jsonb_build_object('ok',true);
end $function$
;

-- review_set(text,bigint,boolean)
CREATE OR REPLACE FUNCTION public.review_set(p_slug text, p_id bigint, p_approved boolean)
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
  update reviews set approved = coalesce(p_approved,false) where id = p_id and slug = p_slug;
  return true;
end $function$
;

-- rl_gate(text,text,integer,integer)
CREATE OR REPLACE FUNCTION public.rl_gate(p_bucket text, p_key text, p_limit integer, p_window_s integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n int; first_at timestamptz;
begin
  if p_key is null or length(p_key) = 0 then return 0; end if;
  delete from rl_write where at < now() - interval '1 day' and random() < 0.02;
  select count(*), min(at) into n, first_at
    from rl_write where bucket = p_bucket and key = p_key and at > now() - make_interval(secs => p_window_s);
  if n >= p_limit then
    return greatest(1, ceil(extract(epoch from (first_at + make_interval(secs => p_window_s) - now())))::int);
  end if;
  insert into rl_write(bucket, key) values (p_bucket, p_key);
  return 0;
end $function$
;

-- rl_guard()
CREATE OR REPLACE FUNCTION public.rl_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_h json; v_ip text; v_x text; v_n int;
begin
  v_h := coalesce(nullif(current_setting('request.headers', true), ''), '{}')::json;
  v_ip := btrim(coalesce(nullif(v_h->>'cf-connecting-ip',''), nullif(v_h->>'sb-forwarded-for',''), ''));
  if v_ip = '' then
    v_x := coalesce(v_h->>'x-forwarded-for','');
    v_ip := btrim(coalesce((string_to_array(v_x, ','))[greatest(array_upper(string_to_array(v_x, ','), 1), 1)], ''));
  end if;
  if coalesce(v_ip,'') = '' then return new; end if;
  delete from public.rl_hits where ip = v_ip and ts < now() - interval '2 hours';
  select count(*) into v_n from public.rl_hits where ip = v_ip and ts > now() - interval '1 hour';
  if v_n >= 60 then raise exception 'rate_limited: too many writes from this address' using errcode = 'P0001'; end if;
  insert into public.rl_hits (ip, ts) values (v_ip, now());
  return new;
end $function$
;

-- rl_write_guard()
CREATE OR REPLACE FUNCTION public.rl_write_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare j jsonb; slug text; phone text; w int;
begin
  j := to_jsonb(new);
  slug := coalesce(j->>'slug', j->>'shop_slug');
  phone := regexp_replace(coalesce(j->>'phone',''), '\D', '', 'g');
  if length(phone) >= 8 then
    w := public.rl_gate('phone', phone, 10, 600);
    if w > 0 then raise exception 'rate_limited: جرب تاني بعد % ثانية', w using errcode = 'P0001'; end if;
  end if;
  if slug is not null and length(slug) > 0 then
    w := public.rl_gate('shop', slug, 60, 600);
    if w > 0 then raise exception 'rate_limited: المحل ده استقبل طلبات كتير دلوقتي، جرب تاني بعد % ثانية', w using errcode = 'P0001'; end if;
  end if;
  return new;
end $function$
;

-- rs_link_still_valid(timestamp with time zone)
CREATE OR REPLACE FUNCTION public.rs_link_still_valid(p_issued_at timestamp with time zone)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(
    (select p_issued_at >= r.reset_at from public.password_resets r where r.user_id = auth.uid()),
    true);
$function$
;

-- rs_password_reset_mark()
CREATE OR REPLACE FUNCTION public.rs_password_reset_mark()
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u uuid := auth.uid();
begin
  if u is null then return false; end if;
  insert into public.password_resets(user_id, reset_at) values (u, now())
    on conflict (user_id) do update set reset_at = now();
  return true;
end $function$
;

-- rs_require_accepting_shop()
CREATE OR REPLACE FUNCTION public.rs_require_accepting_shop()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops; k text;
begin
  k := case when tg_table_name = 'site_requests' then to_jsonb(new)->>'shop_slug' else to_jsonb(new)->>'slug' end;
  select * into s from shops where slug = k or lower(handle) = lower(coalesce(k,'')) limit 1 for share;
  if found and (s.retired_at is not null or s.erase_pending) then
    raise exception 'Shop is closed to new requests' using errcode = '23514';
  end if;
  return new;
end $function$
;

-- rs_shop_has_active_work(text)
CREATE OR REPLACE FUNCTION public.rs_shop_has_active_work(p_slug text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select exists (select from orders where slug=p_slug and status not in ('done','cancelled'))
    or exists (select from bookings where slug=p_slug and status in ('new','confirmed'))
    or exists (select from rental_bookings where slug=p_slug and status in ('new','confirmed') and d_to>=(now() at time zone 'Africa/Cairo')::date)
    or exists (select from site_requests where shop_slug=p_slug and status in ('new','seen'));
$function$
;

-- rs_write_guard()
CREATE OR REPLACE FUNCTION public.rs_write_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.rs_write_hit(tg_table_name) then
    raise exception 'busy: too many writes right now' using errcode = '53400';
  end if;
  return new;
end $function$
;

-- rs_write_hit(text)
CREATE OR REPLACE FUNCTION public.rs_write_hit(p_kind text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_min timestamptz := date_trunc('minute', now()); v_n int; v_cap int;
begin
  select coalesce((select cap from write_guard_cap where kind = p_kind),
                  (select cap from write_guard_cap where kind = 'all'),
                  900) into v_cap;
  insert into write_guard(minute, n) values (v_min, 1)
    on conflict (minute) do update set n = write_guard.n + 1
    returning n into v_n;
  if v_n = 1 then
    delete from write_guard where minute < v_min - interval '15 minutes';
  end if;
  return v_n <= v_cap;
end $function$
;

-- settings_public()
CREATE OR REPLACE FUNCTION public.settings_public()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 select jsonb_build_object(
   'payments', coalesce((select value from settings where key='payments'),'{}'::jsonb),
   'plan', coalesce((select value from settings where key='plan'),'{}'::jsonb));
$function$
;

-- shop_admin(text)
CREATE OR REPLACE FUNCTION public.shop_admin(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops;
begin
  if auth.uid() is null then return null; end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s is null then return null; end if;
  return jsonb_build_object(
    'shop', (to_jsonb(s) - 'owner_key' - 'owner_user') || jsonb_build_object('menu_confirmed', (s.menu_confirmed_at is not null or s.is_demo)),
    'products', (select coalesce(jsonb_agg((to_jsonb(p) - 'from_template') || jsonb_build_object('fromTemplate', coalesce(p.from_template,false)) order by p.sort,p.id),'[]'::jsonb) from products p where p.slug = p_slug),
    'orders', (select coalesce(jsonb_agg(to_jsonb(o) order by o.id desc),'[]'::jsonb) from orders o where o.slug = p_slug)
  );
end $function$
;

-- shop_blocked_count(text)
CREATE OR REPLACE FUNCTION public.shop_blocked_count(p_slug text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n int;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return -1;
  end if;
  select count(*) into n from order_blocked where slug = p_slug and now() - interval '24 hours' < at;
  return n;
end $function$
;

-- shop_claim(text,text)
CREATE OR REPLACE FUNCTION public.shop_claim(p_slug text, p_key text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then return false; end if;
  update shops set owner_user = auth.uid() where slug = p_slug and owner_key = p_key and owner_user is null;
  return found;
end $function$
;

-- shop_cod_set(text,numeric)
CREATE OR REPLACE FUNCTION public.shop_cod_set(p_slug text, p_fee numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops%rowtype; v numeric;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if s.owner_user is null or s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  v := least(greatest(coalesce(p_fee,0),0),1000000);
  update shops set cod_fee = v where slug = s.slug;
  return jsonb_build_object('ok',true,'cod_fee',v);
end $function$
;

-- shop_create(text,text,jsonb)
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
end $function$
;

-- shop_delivery_mark(text)
CREATE OR REPLACE FUNCTION public.shop_delivery_mark(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set delivery_set = true
   where slug = p_slug and owner_user = v_uid;
  if not found then return jsonb_build_object('ok',false,'error','owner'); end if;
  return jsonb_build_object('ok',true);
end $function$
;

-- shop_dine_in_set(text,boolean)
CREATE OR REPLACE FUNCTION public.shop_dine_in_set(p_slug text, p_on boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s.slug is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set dine_in = coalesce(p_on,false) where slug = s.slug;
  return jsonb_build_object('ok',true,'dine_in',coalesce(p_on,false));
end $function$
;

-- shop_erase_begin(text,text)
CREATE OR REPLACE FUNCTION public.shop_erase_begin(p_slug text, p_confirm text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops;
begin
  select * into s from shops where slug=p_slug and owner_user=auth.uid() for update;
  if not found or trim(coalesce(p_confirm,''))<>trim(coalesce(s.name,'')) then return jsonb_build_object('ok',false,'error','confirm'); end if;
  if s.retired_at is null then return jsonb_build_object('ok',false,'error','retire'); end if;
  if public.rs_shop_has_active_work(s.slug) then return jsonb_build_object('ok',false,'error','active'); end if;
  update shops set erase_pending=true where slug=s.slug;
  return jsonb_build_object('ok',true);
end $function$
;

-- shop_erase_finish(text,text,boolean)
CREATE OR REPLACE FUNCTION public.shop_erase_finish(p_slug text, p_confirm text, p_keep_notice boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

-- shop_files(text)
CREATE OR REPLACE FUNCTION public.shop_files(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ok boolean; v_codes text[];
begin
  if auth.uid() is null then return jsonb_build_object('codes', '[]'::jsonb); end if;
  select exists(select 1 from shops where slug = p_slug and owner_user = auth.uid()) into v_ok;
  if not v_ok then return jsonb_build_object('codes', '[]'::jsonb); end if;
  select coalesce(array_agg(distinct code), '{}') into v_codes from (
    select code from orders where slug = p_slug and code is not null
    union
    select code from orders_archive where (slug = p_slug or shop_slug = p_slug) and code is not null
  ) x;
  return jsonb_build_object('codes', to_jsonb(v_codes));
end $function$
;

-- shop_handle_set(text,text)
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
end $function$
;

-- shop_hours_state(text)
CREATE OR REPLACE FUNCTION public.shop_hours_state(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops; v_now timestamp; v_d int; v_row jsonb; v_today jsonb; v_o time; v_c time; v_next text;
begin
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if s.slug is null then return jsonb_build_object('open', false, 'reason', 'missing'); end if;
  if coalesce(s.closed, false) then return jsonb_build_object('open', false, 'reason', 'manual'); end if;
  if jsonb_typeof(coalesce(s.hours_struct, '[]'::jsonb)) <> 'array' then return jsonb_build_object('open', true, 'reason', ''); end if;
  if jsonb_array_length(coalesce(s.hours_struct, '[]'::jsonb)) = 0 then return jsonb_build_object('open', true, 'reason', ''); end if;

  v_now := (now() at time zone 'Africa/Cairo');
  v_d := extract(dow from v_now)::int;
  select x into v_row from jsonb_array_elements(s.hours_struct) x where coalesce((x->>'d')::int, -1) = v_d limit 1;
  v_today := v_row;   /* صف النهاردة بيتحفظ قبل ما البحث عن أول فتحة يكتب فوق v_row */

  /* أول فتحة جاية في السبع أيام اللي بعدها (النهاردة لو لسه فيه وقت) */
  <<scan>> for i in 0..7 loop
    select x into v_row from jsonb_array_elements(s.hours_struct) x
      where coalesce((x->>'d')::int, -1) = ((v_d + i) % 7) limit 1;
    continue when v_row is null;
    continue when coalesce((v_row->>'x')::boolean, false);
    begin
      v_o := (v_row->>'o')::time; v_c := (v_row->>'c')::time;
    exception when others then continue; end;
    continue when v_o is null or v_c is null or v_o = v_c;
    if i = 0 and v_now::time >= v_o then continue; end if;
    /* الوقت بتوقيت القاهرة زي ما صاحب المحل كتبه، مش UTC */
    v_next := to_char(((v_now::date + i + v_o) at time zone 'Africa/Cairo'), 'YYYY-MM-DD"T"HH24:MI:SSOF');
    exit scan;
  end loop;

  v_row := v_today;
  if v_row is null then return jsonb_build_object('open', true, 'reason', ''); end if;
  if coalesce((v_row->>'x')::boolean, false) then
    return jsonb_build_object('open', false, 'reason', 'day_off', 'next_open', v_next);
  end if;
  begin
    v_o := (v_row->>'o')::time; v_c := (v_row->>'c')::time;
  exception when others then
    return jsonb_build_object('open', true, 'reason', '');
  end;
  if v_o is null or v_c is null or v_o = v_c then return jsonb_build_object('open', true, 'reason', ''); end if;
  if v_c > v_o then
    if v_now::time >= v_o and v_now::time < v_c then return jsonb_build_object('open', true, 'reason', ''); end if;
    return jsonb_build_object('open', false, 'reason', 'hours', 'next_open', v_next);
  end if;
  if v_now::time >= v_o or v_now::time < v_c then return jsonb_build_object('open', true, 'reason', ''); end if;
  return jsonb_build_object('open', false, 'reason', 'hours', 'next_open', v_next);
end $function$
;

-- shop_index()
CREATE OR REPLACE FUNCTION public.shop_index()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('handle',handle,'updated_at',updated_at) order by handle),'[]'::jsonb)
  from shops where handle is not null and owner_user is not null and retired_at is null and not erase_pending;
$function$
;

-- shop_kind_set(text,text)
CREATE OR REPLACE FUNCTION public.shop_kind_set(p_slug text, p_template text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  s shops;
  v_tpl text := nullif(trim(coalesce(p_template,'')), '');
  v_sam int; v_own int; v_ord int; v_bk int; v_rn int; v_menu_cleared boolean := false;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s.slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;

  /* the same list app.js ships as window.TEMPLATES; scripts/ci.mjs compares the two on every push */
  if v_tpl is null or v_tpl not in ('barber','cafe','shop','clothes','elec','bakery','flowers','pharmacy','beauty','gym','dental','carwash','apt','car','laundry','tailor') then
    return jsonb_build_object('ok', false, 'error', 'template');
  end if;
  if v_tpl = s.template then
    return jsonb_build_object('ok', true, 'template', s.template, 'kind', s.kind, 'unchanged', true, 'sample_products', 0);
  end if;

  select count(*) filter (where from_template), count(*) filter (where not from_template)
    into v_sam, v_own from products where slug = p_slug;
  select count(*) into v_ord from orders where slug = p_slug;
  select count(*) into v_bk from bookings where slug = p_slug;
  select count(*) into v_rn from rental_bookings where slug = p_slug;

  if v_ord > 0 or v_bk > 0 or v_rn > 0 or v_own > 0 then
    return jsonb_build_object(
      'ok', false, 'error', 'not_empty',
      'blockers', jsonb_build_object('orders', v_ord, 'bookings', v_bk, 'rentals', v_rn,
                                     'products', v_own, 'sample_products', v_sam),
      'from_template', s.template, 'from_kind', s.kind);
  end if;

  /* cafe and bakery get menu_only = true from a trigger at creation, and nothing in the dashboard
     could turn it off, so it was never the owner's choice. A kind that cannot take orders at all
     must not inherit it: without this the switch shows in the dashboard and the storefront keeps
     rendering the old menu layout. Only this one flag, only when the new kind is booking or rental;
     an order-kind to order-kind switch leaves it alone because there the owner may have chosen it. */
  v_menu_cleared := public.shop_kind(v_tpl) <> 'order' and coalesce(s.menu_only, false);
  update shops set template = v_tpl,
                    menu_only = case when public.shop_kind(v_tpl) = 'order' then menu_only else false end,
                    updated_at = now()
   where slug = p_slug;
  select * into s from shops where slug = p_slug;
  return jsonb_build_object('ok', true, 'template', s.template, 'kind', s.kind, 'sample_products', v_sam,
                            'menu_cleared', v_menu_cleared);
end $function$
;

-- shop_kind(text)
CREATE OR REPLACE FUNCTION public.shop_kind(p_template text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case
    when coalesce(p_template,'') in ('barber','beauty','gym','dental','carwash','tailor') then 'booking'
    when coalesce(p_template,'') in ('apt','car') then 'rental'
    else 'order' end
$function$
;

-- shop_menu_confirm(text)
CREATE OR REPLACE FUNCTION public.shop_menu_confirm(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  if not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  update shops set menu_confirmed_at = now() where slug = p_slug and menu_confirmed_at is null;
  return jsonb_build_object('ok',true);
end $function$
;

-- shop_menu_default()
CREATE OR REPLACE FUNCTION public.shop_menu_default()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if public.shop_menu_forced(new.template) then
    new.menu_only := true;
  elsif new.menu_only is null then
    new.menu_only := false;
  end if;
  return new;
end $function$
;

-- shop_menu_forced(text)
CREATE OR REPLACE FUNCTION public.shop_menu_forced(p_template text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$ select false $function$
;

-- shop_menu_set(text,boolean)
CREATE OR REPLACE FUNCTION public.shop_menu_set(p_slug text, p_on boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops%rowtype;
begin
  select * into s from shops where slug = p_slug or handle = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if s.owner_user is null or s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set menu_only = coalesce(p_on,false) where slug = s.slug;
  return jsonb_build_object('ok',true,'menu_only',coalesce(p_on,false));
end $function$
;

-- shop_mine()
CREATE OR REPLACE FUNCTION public.shop_mine()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('slug',slug,'name',name,'template',template) order by created_at desc),'[]'::jsonb)
  from shops where owner_user = auth.uid() and auth.uid() is not null;
$function$
;

-- shop_next_open(text)
CREATE OR REPLACE FUNCTION public.shop_next_open(p_slug text)
 RETURNS timestamp with time zone
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select nullif(public.shop_hours_state(p_slug)->>'next_open','')::timestamptz
$function$
;

-- shop_num_style_set(text,text)
CREATE OR REPLACE FUNCTION public.shop_num_style_set(p_slug text, p_style text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  if p_style is null or p_style not in ('western','arabic') then
    return jsonb_build_object('ok',false,'error','style');
  end if;
  update shops set num_style = p_style, updated_at = now()
   where slug = p_slug and owner_user = auth.uid();
  if not found then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok',true,'num_style',p_style);
end $function$
;

-- shop_open_at(text,timestamp with time zone)
CREATE OR REPLACE FUNCTION public.shop_open_at(p_slug text, p_at timestamp with time zone)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops; v_loc timestamp; v_d int; v_row jsonb; v_o time; v_c time;
begin
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if s.slug is null then return false; end if;
  if coalesce(s.closed, false) then return false; end if;
  if jsonb_array_length(coalesce(s.hours_struct, '[]'::jsonb)) = 0 then return true; end if;
  v_loc := (p_at at time zone 'Africa/Cairo');
  v_d := extract(dow from v_loc)::int;
  select x into v_row from jsonb_array_elements(s.hours_struct) x where coalesce((x->>'d')::int, -1) = v_d limit 1;
  if v_row is null then return true; end if;
  if coalesce((v_row->>'x')::boolean, false) then return false; end if;
  begin v_o := (v_row->>'o')::time; v_c := (v_row->>'c')::time; exception when others then return true; end;
  if v_o is null or v_c is null or v_o = v_c then return true; end if;
  if v_c > v_o then return v_loc::time >= v_o and v_loc::time < v_c; end if;
  return v_loc::time >= v_o or v_loc::time < v_c;
end $function$
;

-- shop_open_now(text)
CREATE OR REPLACE FUNCTION public.shop_open_now(p_slug text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((public.shop_hours_state(p_slug)->>'open')::boolean, true)
$function$
;

-- shop_orders_archive(integer)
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
$function$
;

-- shop_orders_archived(text)
CREATE OR REPLACE FUNCTION public.shop_orders_archived(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(to_jsonb(o) order by o.archived_at desc),'[]'::jsonb)
    from orders o join shops s on s.slug = o.slug
   where o.slug = p_slug and s.owner_user = auth.uid() and o.archived_at is not null;
$function$
;

-- shop_owns_folder(text)
CREATE OR REPLACE FUNCTION public.shop_owns_folder(p_folder text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from shops where slug = p_folder and owner_user = auth.uid());
$function$
;

-- shop_pay_queue(text)
CREATE OR REPLACE FUNCTION public.shop_pay_queue(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops%rowtype; out jsonb;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return '[]'::jsonb; end if;
  if s.owner_user is null or s.owner_user is distinct from auth.uid() then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'code',o.code,'total',o.total,'customer',o.customer,
      'created_at',o.created_at,'pay_state',o.pay_state,'pay_method',o.pay_method,
      'proof_path',o.proof_path,'has_proof',(o.proof_path <> '')) order by o.created_at desc),'[]'::jsonb)
    into out from orders o
    where o.slug = p_slug and coalesce(o.pay_method,'') <> ''
      and o.created_at > now() - interval '120 days';
  return out;
end $function$
;

-- shop_pay_set(text,text[],text,text)
CREATE OR REPLACE FUNCTION public.shop_pay_set(p_slug text, p_methods text[], p_handle text, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops%rowtype;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if s.owner_user is null or s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set pay = jsonb_build_object(
      'methods', coalesce(to_jsonb(p_methods), '[]'::jsonb),
      'handle',  coalesce(btrim(p_handle), ''),
      'note',    coalesce(btrim(p_note), '')
    ) where slug = s.slug;
  return jsonb_build_object('ok', true);
end $function$
;

-- shop_pay(text)
CREATE OR REPLACE FUNCTION public.shop_pay(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'methods', coalesce(s.pay->'methods','[]'::jsonb),
    'handle', coalesce(s.pay->>'handle',''),
    'note', coalesce(s.pay->>'note','')
  )
  from shops s where s.slug = p_slug;
$function$
;

-- shop_policy_get(text)
CREATE OR REPLACE FUNCTION public.shop_policy_get(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.policy_defaults(coalesce(s.template,'')) || coalesce(s.policy,'{}'::jsonb)
  from shops s where s.slug = p_slug or s.handle = p_slug limit 1
$function$
;

-- shop_policy_set(text,jsonb)
CREATE OR REPLACE FUNCTION public.shop_policy_set(p_slug text, p_policy jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_min int; v_ret int; v_can int;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  if not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok', false, 'error', 'auth');
  end if;
  v_min := least(greatest(coalesce((p_policy->>'delivery_min')::int, 120), 0), 10080);
  v_ret := least(greatest(coalesce((p_policy->>'return_days')::int, 3), 0), 365);
  v_can := least(greatest(coalesce((p_policy->>'cancel_hours')::int, 2), 0), 720);
  update shops set policy = jsonb_build_object('delivery_min', v_min, 'return_days', v_ret, 'cancel_hours', v_can)
   where slug = p_slug;
  return jsonb_build_object('ok', true, 'policy', jsonb_build_object('delivery_min', v_min, 'return_days', v_ret, 'cancel_hours', v_can));
end $function$
;

-- shop_public(text)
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
  'shop', (select jsonb_build_object('menu_confirmed',(s.menu_confirmed_at is not null or s.is_demo),'slug',s.slug,'handle',s.handle,'template',s.template,'name',s.name,'name_en',s.name_en,'tagline',s.tagline,'tagline_en',s.tagline_en,
    'phone',s.phone,'whatsapp',s.whatsapp,'hours',s.hours,'hours_en',s.hours_en,'address',s.address,'address_en',s.address_en,'currency',s.currency,
    'theme',s.theme,'menu_order',coalesce(s.menu_order,'[]'::jsonb),'hero',s.hero,'og_image',s.og_image,'claimed',(s.owner_user is not null),'demo',coalesce(s.is_demo,false),
    'delivery_fee',coalesce(s.delivery_fee,0),'min_order',coalesce(s.min_order,0),'free_ship_over',coalesce(s.free_ship_over,0),'lang',coalesce(s.lang,'ar'),'cod_fee',coalesce(s.cod_fee,0),'pay',coalesce(s.pay,'{}'::jsonb),'menu_only',coalesce(s.menu_only,false),'kind',public.shop_kind(s.template),'menu_forced',public.shop_menu_forced(s.template),'num_style',coalesce(s.num_style,'western'),'structure',coalesce(s.structure,'a'),'closed',coalesce(s.closed,false),'open_now',public.shop_open_now(s.slug),'next_open',public.shop_next_open(s.slug),'dine_in',coalesce(s.dine_in,false),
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
$function$
;

-- shop_retire_set(text,boolean,text,boolean)
CREATE OR REPLACE FUNCTION public.shop_retire_set(p_slug text, p_retire boolean, p_message text DEFAULT ''::text, p_show_contact boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

-- shop_samples_flag_clear()
CREATE OR REPLACE FUNCTION public.shop_samples_flag_clear()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare v_slug text;
begin
  if tg_op = 'DELETE' then v_slug := old.slug; else v_slug := new.slug; end if;
  update shops set samples_from_template = null
   where slug = v_slug
     and samples_from_template is not null
     and not exists (select 1 from products p where p.slug = v_slug and p.from_template);
  return null;
end $function$
;

-- shop_save(text,jsonb,jsonb)
CREATE OR REPLACE FUNCTION public.shop_save(p_slug text, p_shop jsonb, p_products jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_unknown text[];
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;

  /* مفاتيح مش معروفة: تتسجل بدل ما تتشال في صمت */
  if jsonb_typeof(p_shop) = 'object' then
    select coalesce(array_agg(k order by k), '{}') into v_unknown
    from jsonb_object_keys(p_shop) as k
    where k not in ('name','tagline','phone','whatsapp','hours','address','currency','theme','hero','lang',
                    'name_en','tagline_en','address_en','hours_en','delivery_fee','min_order','closed',
                    'delivery_areas','schedule_on','prep_minutes','social','gallery','menu_order','hours_struct','og_image');
    if array_length(v_unknown, 1) > 0 then
      raise exception 'shop_save: unknown shop keys: use the field names the editor sends (%)', v_unknown;      
    end if;
  end if;

  if jsonb_typeof(p_products) = 'array' then
    select coalesce(array_agg(distinct k order by k), '{}') into v_unknown
    from jsonb_array_elements(p_products) as e, jsonb_object_keys(e) as k
    where k not in ('id','name','price','image','category','descr','sort','active','minDays','durMin',
                    'soldOut','variants','name_en','descr_en','category_en','fromTemplate','ogImage');
    if array_length(v_unknown, 1) > 0 then
      raise exception 'shop_save: unknown product keys: use the field names the editor sends (%)', v_unknown;
      
    end if;
  end if;

  update shops set
    name = coalesce(p_shop->>'name', name),
    tagline = coalesce(p_shop->>'tagline', tagline),
    phone = coalesce(p_shop->>'phone', phone),
    whatsapp = coalesce(p_shop->>'whatsapp', whatsapp),
    hours = coalesce(p_shop->>'hours', hours),
    address = coalesce(p_shop->>'address', address),
    currency = coalesce(p_shop->>'currency', currency),
    theme = coalesce(p_shop->'theme', theme),
    hero = coalesce(p_shop->>'hero', hero), lang = case when coalesce(p_shop->>'lang','') in ('ar','en') then p_shop->>'lang' else lang end, name_en = case when p_shop ? 'name_en' then nullif(p_shop->>'name_en','') else name_en end, tagline_en = case when p_shop ? 'tagline_en' then nullif(p_shop->>'tagline_en','') else tagline_en end, address_en = case when p_shop ? 'address_en' then nullif(p_shop->>'address_en','') else address_en end, hours_en = case when p_shop ? 'hours_en' then nullif(p_shop->>'hours_en','') else hours_en end,
    delivery_fee = case when coalesce(p_shop->>'delivery_fee','') ~ '^[0-9]+(\.[0-9]+)?$' then greatest((p_shop->>'delivery_fee')::numeric, 0) else delivery_fee end,
    min_order = case when coalesce(p_shop->>'min_order','') ~ '^[0-9]+(\.[0-9]+)?$' then greatest((p_shop->>'min_order')::numeric, 0) else min_order end,
    closed = case when coalesce(p_shop->>'closed','') in ('true','false') then (p_shop->>'closed')::boolean else closed end,
    delivery_areas = case when jsonb_typeof(p_shop->'delivery_areas') = 'array' then p_shop->'delivery_areas' else delivery_areas end, hours_struct = case when jsonb_typeof(p_shop->'hours_struct') = 'array' then p_shop->'hours_struct' else hours_struct end, og_image = case when jsonb_typeof(p_shop->'og_image') = 'string' then p_shop->>'og_image' else og_image end,
    schedule_on = case when coalesce(p_shop->>'schedule_on','') in ('true','false') then (p_shop->>'schedule_on')::boolean else schedule_on end,
    prep_minutes = case when coalesce(p_shop->>'prep_minutes','') ~ '^[0-9]+$' then greatest(least((p_shop->>'prep_minutes')::int, 240), 5) else prep_minutes end,
    social = case when jsonb_typeof(p_shop->'social') = 'object' then (
      select coalesce(jsonb_object_agg(e.k, e.v), '{}'::jsonb)
      from jsonb_each_text(p_shop->'social') as e(k, v)
      where e.k in ('facebook','instagram','tiktok','x','youtube')
        and e.v ~* '^https?://[^[:space:]]+$' and length(e.v) <= 300
    ) else social end,
    gallery = case when jsonb_typeof(p_shop->'gallery') = 'array' then (
      select coalesce(jsonb_agg(g.v), '[]'::jsonb) from (
        select e.v from jsonb_array_elements_text(p_shop->'gallery') as e(v)
        where e.v ~* '^https?://[^[:space:]]+$' and length(e.v) <= 500 limit 12
      ) g
    ) else gallery end,
    updated_at = now()
,
  menu_order = case when jsonb_typeof(p_shop->'menu_order') = 'array' then (
    select coalesce(jsonb_agg(x.v order by x.i), '[]'::jsonb) from (
      select e.v, e.i from jsonb_array_elements_text(p_shop->'menu_order') with ordinality as e(v, i)
      where length(e.v) <= 80 limit 60
    ) x
  ) else menu_order end
  where slug = p_slug;

  /* p_products = null معناها «مش مبعوت» فنسيب المنتجات زي ما هي.
     p_products = [] معناها «المحل ده مفيش فيه منتجات» فبنمسحهم كلهم.
     قبل كده الشرط كان بيقف عند المصفوفة الفاضية، فصاحب محل يمسح آخر صنف
     ويحفظ يلاقيه رجع تاني. */
  if p_products is not null and jsonb_typeof(p_products) = 'array' then
    /* keep the ids of products that already exist, so a customer's open cart keeps pointing at the same row */
    update products p set
 og_image = case when x ? 'ogImage' then nullif(x->>'ogImage','') else p.og_image end,
      name = coalesce(x->>'name',''),
      price = greatest(coalesce((x->>'price')::numeric,0),0),
      image = coalesce(x->>'image',''),
      category = coalesce(x->>'category',''),
      descr = coalesce(x->>'descr',''),
      sort = coalesce((x->>'sort')::int, p.sort),
      active = coalesce((x->>'active')::boolean, true),
      min_days = greatest(least(case when coalesce(x->>'minDays','') ~ '^[0-9]+$' then (x->>'minDays')::int else p.min_days end, 365), 1),
      dur_min = greatest(least(case when coalesce(x->>'durMin','') ~ '^[0-9]+$' then (x->>'durMin')::int else p.dur_min end, 600), 5),
      sold_out = (case when coalesce(x->>'soldOut','') in ('true','false') then (x->>'soldOut')::boolean else p.sold_out end), from_template = case when coalesce(x->>'fromTemplate','') in ('true','false') then (x->>'fromTemplate')::boolean when p.from_template and coalesce(x->>'image','') is distinct from coalesce(p.image,'') then false else p.from_template end, name_en = case when x ? 'name_en' then nullif(x->>'name_en','') else p.name_en end, descr_en = case when x ? 'descr_en' then nullif(x->>'descr_en','') else p.descr_en end, category_en = case when x ? 'category_en' then nullif(x->>'category_en','') else p.category_en end
    from jsonb_array_elements(p_products) with ordinality as t(x, ord)
    where coalesce(x->>'id','') ~ '^[0-9]+$' and p.id = (x->>'id')::bigint and p.slug = p_slug;

    insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants,name_en,descr_en,category_en,from_template,og_image)
    select p_slug, coalesce(x->>'name',''), greatest(coalesce((x->>'price')::numeric,0),0), coalesce(x->>'image',''), coalesce(x->>'category',''), coalesce(x->>'descr',''),
      coalesce((x->>'sort')::int, (ord-1)::int), coalesce((x->>'active')::boolean,true),
      greatest(least(case when coalesce(x->>'minDays','') ~ '^[0-9]+$' then (x->>'minDays')::int else 1 end, 365), 1),
      greatest(least(case when coalesce(x->>'durMin','') ~ '^[0-9]+$' then (x->>'durMin')::int else 30 end, 600), 5),
      (case when coalesce(x->>'soldOut','') in ('true','false') then (x->>'soldOut')::boolean else false end), nullif(x->>'variants','')::jsonb, nullif(x->>'name_en',''), nullif(x->>'descr_en',''), nullif(x->>'category_en',''), (case when coalesce(x->>'fromTemplate','') in ('true','false') then (x->>'fromTemplate')::boolean else false end), nullif(x->>'ogImage','') from jsonb_array_elements(p_products) with ordinality as t(x, ord)
    where not (coalesce(x->>'id','') ~ '^[0-9]+$' and exists (select 1 from products p2 where p2.id = (x->>'id')::bigint and p2.slug = p_slug));

    delete from products where slug = p_slug
      and id not in (select (x->>'id')::bigint from jsonb_array_elements(p_products) x where coalesce(x->>'id','') ~ '^[0-9]+$') and xmin::text <> pg_current_xact_id()::text;

    update products p set
 og_image = case when x ? 'ogImage' then nullif(x->>'ogImage','') else p.og_image end, variants = nullif(x->>'variants','')::jsonb
      from jsonb_array_elements(p_products) x
      where coalesce(x->>'id','') ~ '^[0-9]+$' and p.id = (x->>'id')::bigint and p.slug = p_slug;
  end if;

  return true;
end $function$
;

-- shop_ship_set(text,numeric)
CREATE OR REPLACE FUNCTION public.shop_ship_set(p_slug text, p_free_over numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops%rowtype;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if s.owner_user is null or s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set free_ship_over = least(greatest(coalesce(p_free_over,0),0),1000000) where slug = s.slug;
  return jsonb_build_object('ok',true,'free_ship_over',least(greatest(coalesce(p_free_over,0),0),1000000));
end $function$
;

-- shop_site_kind(text)
CREATE OR REPLACE FUNCTION public.shop_site_kind(p_slug text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select coalesce(site_type, 'shop') from shops where slug = p_slug or handle = p_slug limit 1 $function$
;

-- shop_site_type(text)
CREATE OR REPLACE FUNCTION public.shop_site_type(p_template text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$ select case when coalesce(p_template, '') in ('studio') then 'present' else 'shop' end $function$
;

-- shop_slugify(text)
CREATE OR REPLACE FUNCTION public.shop_slugify(t text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select trim(both '-' from regexp_replace(
    translate(lower(coalesce(t,'')),
      'أإآابتثجحخدذرزسشصضطظعغفقكلمنهويىةءئؤ ',
      'aeaabttjhkddrzsssdtzagfqklmnhwyaa----'),
    '[^a-z0-9]+','-','g'));
$function$
;

-- shops_delivery_clamp()
CREATE OR REPLACE FUNCTION public.shops_delivery_clamp()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare a jsonb; seen text[] := '{}'; out_a jsonb := '[]'::jsonb; nm text; fe numeric;
begin
  new.delivery_fee := least(greatest(coalesce(new.delivery_fee,0),0), 500);
  new.min_order    := least(greatest(coalesce(new.min_order,0),0), 5000);
  new.cod_fee      := least(greatest(coalesce(new.cod_fee,0),0), 200);
  if jsonb_typeof(coalesce(new.delivery_areas,'[]'::jsonb)) = 'array' then
    for a in select * from jsonb_array_elements(new.delivery_areas) loop
      nm := btrim(coalesce(a->>'name',''));
      continue when nm = '' or length(nm) > 60;
      continue when lower(nm) = any(seen);
      seen := seen || lower(nm);
      fe := least(greatest(coalesce(nullif(a->>'fee','')::numeric,0),0), 500);
      out_a := out_a || jsonb_build_object('name', nm, 'fee', fe);
      exit when jsonb_array_length(out_a) >= 20;
    end loop;
  end if;
  new.delivery_areas := out_a;
  return new;
end $function$
;

-- shops_delivery_seed()
CREATE OR REPLACE FUNCTION public.shops_delivery_seed()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare d jsonb;
begin
  if coalesce(new.delivery_set,false) then return new; end if;
  if coalesce(new.delivery_fee,0) = 0 and coalesce(new.min_order,0) = 0
     and jsonb_array_length(coalesce(new.delivery_areas,'[]'::jsonb)) = 0 then
    d := public.delivery_defaults(new.template);
    new.delivery_fee := coalesce((d->>'fee')::numeric, 0);
    new.min_order    := coalesce((d->>'min')::numeric, 0);
  end if;
  return new;
end $function$
;

-- shops_kind_sync()
CREATE OR REPLACE FUNCTION public.shops_kind_sync()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if tg_op = 'INSERT' or new.template is distinct from old.template then
    new.kind := public.shop_kind(new.template);
  end if;
  return new;
end $function$
;

-- shops_site_type_sync()
CREATE OR REPLACE FUNCTION public.shops_site_type_sync()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$ begin if tg_op = 'INSERT' or new.template is distinct from old.template then new.site_type := public.shop_site_type(new.template); end if; return new; end $function$
;

-- site_request_create(text,text,text,text,text,text,text,date,text,text)
CREATE OR REPLACE FUNCTION public.site_request_create(p_slug text, p_kind text DEFAULT 'enquiry'::text, p_name text DEFAULT NULL::text, p_phone text DEFAULT NULL::text, p_service text DEFAULT NULL::text, p_preferred text DEFAULT NULL::text, p_message text DEFAULT NULL::text, p_date date DEFAULT NULL::date, p_time text DEFAULT NULL::text, p_staff text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
end $function$
;

-- site_request_set(uuid,text)
CREATE OR REPLACE FUNCTION public.site_request_set(p_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_slug text;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  if p_status is null or p_status not in ('new','seen','done') then
    return jsonb_build_object('ok', false, 'error', 'status');
  end if;
  select slug into v_slug from shops where owner_user = auth.uid() order by created_at desc limit 1;
  if v_slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  update site_requests set status = p_status where id = p_id and shop_slug = v_slug;
  if not found then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  return jsonb_build_object('ok', true, 'status', p_status);
end $function$
;

-- site_requests_busy(text)
CREATE OR REPLACE FUNCTION public.site_requests_busy(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('d', r.b_date, 't', r.b_time, 's', coalesce(r.staff,'')) order by r.b_date, r.b_time), '[]'::jsonb)
  from site_requests r
  join shops s on s.slug = r.shop_slug
  where (s.slug = p_slug or s.handle = p_slug)
    and r.b_date is not null and r.b_time is not null
    and r.status in ('new','seen')
    and r.b_date >= (now() at time zone 'Africa/Cairo')::date
    and r.b_date <= (now() at time zone 'Africa/Cairo')::date + 60
$function$
;

-- site_requests_list()
CREATE OR REPLACE FUNCTION public.site_requests_list()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_slug text;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  select slug into v_slug from shops where owner_user = auth.uid() order by created_at desc limit 1;
  if v_slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  return jsonb_build_object('ok', true, 'requests', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', r.id, 'kind', r.kind, 'name', r.name, 'phone', r.phone,
      'service', r.service, 'preferred', r.preferred, 'message', r.message,
      'status', r.status, 'created_at', r.created_at,
      'b_date', r.b_date, 'b_time', r.b_time, 'staff', r.staff) order by r.created_at desc)
    from site_requests r where r.shop_slug = v_slug), '[]'::jsonb));
end $function$
;

-- status_counts()
CREATE OR REPLACE FUNCTION public.status_counts()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then return null; end if;
  if not exists (select 1 from shops where owner_user = auth.uid()) then return null; end if;
  return (
    select jsonb_build_object(
      'shops', (select count(*) from shops),
      'ownerless', (select count(*) from shops where owner_user is null),
      'demos', (select count(*) from shops where is_demo),
      'products', (select count(*) from products),
      'orders', (select count(*) from orders),
      'bookings', (select count(*) from bookings),
      'owners', (select count(distinct owner_user) from shops where owner_user is not null),
      'reachable', (select count(*) from shops where owner_user is not null and handle is not null and not is_demo
                    and coalesce(nullif(trim(phone),''),'') not in ('','01000000000')),
      'updated_at', now()
    ));
end $function$
;
