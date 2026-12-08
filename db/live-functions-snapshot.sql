-- لمحة مرجعية عن الدوال الحقيقية في قاعدة البيانات، مش ملف تشغيل.
-- ده تفريغ آلي من pg_get_functiondef لكل دوال schema public (59 دالة) وقت أخده.
-- قاعدة البيانات هي المصدر، والملف ده للمراجعة بس: تعديله مش بينشر أي حاجة،
-- وأي دالة بتتغير لازم تتاخد من جديد بالسكربت اللي جنبه.
-- اتأخد بـ db/live-functions-dump.sql. اتفحص على مفاتيح أو توكنات أو أسرار: مفيش.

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


CREATE OR REPLACE FUNCTION public.booking_cancel(p_code text, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings%rowtype; v_phone text; v_start timestamp;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then
    return jsonb_build_object('ok', false, 'error', 'code');
  end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4)
   order by created_at desc limit 1;
  if b.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if b.status not in ('new','confirmed') then return jsonb_build_object('ok', false, 'error', 'status'); end if;
  v_start := (b.b_date::text || ' ' || coalesce(b.b_time,'00:00'))::timestamp;
  if v_start <= (now() at time zone 'Africa/Cairo') then return jsonb_build_object('ok', false, 'error', 'past'); end if;
  update bookings set status = 'cancelled' where id = b.id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$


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
  insert into bookings(slug,product_id,service_name,staff_id,staff_name,code,customer,phone,notes,b_date,b_time,dur_min,total,status)
  values (p_slug,p_service,left(v_name,120),v_staff,coalesce(v_staff_name,''),v_code,left(coalesce(p_customer,''),120),left(coalesce(trim(p_phone),''),30),left(coalesce(p_notes,''),1000),p_date,to_char(v_t,'HH24:MI'),v_dur,v_price,'new')
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id,'code',v_code,'total',v_price,'duration',v_dur,'date',p_date,'time',to_char(v_t,'HH24:MI'),'staff_id',v_staff,'staff_name',coalesce(v_staff_name,''),'status','new');
end $function$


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
  insert into bookings(slug,product_id,service_name,staff_id,staff_name,code,customer,phone,notes,b_date,b_time,dur_min,total,status,items)
  values (p_slug,v_first,left(v_names,200),v_staff,coalesce(v_staff_name,''),v_code,left(coalesce(p_customer,''),120),left(coalesce(trim(p_phone),''),30),left(coalesce(p_notes,''),1000),p_date,to_char(v_t,'HH24:MI'),v_dur,v_total,'new',v_items)
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id,'code',v_code,'total',v_total,'duration',v_dur,'date',p_date,'time',to_char(v_t,'HH24:MI'),'staff_id',v_staff,'staff_name',coalesce(v_staff_name,''),'status','new','items',v_items,'service_name',v_names);
end $function$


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
  end) || jsonb_build_object('closed_days','[]'::jsonb,'breaks','[]'::jsonb,'horizon',21)
$function$


CREATE OR REPLACE FUNCTION public.booking_delete(p_slug text, p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return jsonb_build_object('ok',false,'error','auth'); end if;
  delete from bookings where id = p_id and slug = p_slug;
  return jsonb_build_object('ok',true);
end $function$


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
  'busy', (select coalesce(jsonb_agg(jsonb_build_object('p',b.product_id,'s',b.staff_id,'d',b.b_date,'t',b.b_time,'m',b.dur_min) order by b.b_date,b.b_time),'[]'::jsonb) from bookings b where b.slug = p_slug and b.status in ('new','confirmed') and b.b_date >= (now() at time zone 'Africa/Cairo')::date and b.b_date <= (now() at time zone 'Africa/Cairo')::date + 60)
);
$function$


CREATE OR REPLACE FUNCTION public.booking_reschedule(p_slug text, p_id bigint, p_date date, p_time text, p_staff text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_dur int; v_set jsonb; v_cap int; v_step int; v_open time; v_close time; v_t time; v_end time;
  v_staff text := coalesce(nullif(trim(p_staff),''),''); v_staff_name text := ''; v_taken int; v_broke int;
  v_sfrom text; v_sto text; v_hor int;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select dur_min into v_dur from bookings where id = p_id and slug = p_slug;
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
  select count(*) into v_taken from bookings b
  where b.slug = p_slug and b.id <> p_id and b.b_date = p_date and b.status in ('new','confirmed')
    and (v_staff = '' or b.staff_id = v_staff)
    and (b.b_time::time) < v_end and (b.b_time::time + (b.dur_min||' minutes')::interval) > v_t;
  if (case when v_staff <> '' then v_taken >= 1 else v_taken >= v_cap end) then
    return jsonb_build_object('ok',false,'error','full');
  end if;
  update bookings set b_date = p_date, b_time = to_char(v_t,'HH24:MI'), staff_id = v_staff, staff_name = coalesce(v_staff_name,'') where id = p_id and slug = p_slug;
  return jsonb_build_object('ok',true,'id',p_id,'date',p_date,'time',to_char(v_t,'HH24:MI'),'staff_id',v_staff,'staff_name',coalesce(v_staff_name,''));
end $function$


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


CREATE OR REPLACE FUNCTION public.booking_status(p_slug text, p_id bigint, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return jsonb_build_object('ok',false,'error','auth'); end if;
  if p_status not in ('new','confirmed','done','cancelled','no_show') then return jsonb_build_object('ok',false,'error','status'); end if;
  update bookings set status = p_status where id = p_id and slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'status',p_status);
end $function$


CREATE OR REPLACE FUNCTION public.booking_track(p_code text, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings%rowtype; s shops%rowtype; v_phone text; v_start timestamp;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  select * into b from bookings
   where upper(code) = upper(trim(p_code))
     and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4)
   order by created_at desc limit 1;
  if b.id is null then return null; end if;
  select * into s from shops where slug = b.slug;
  v_start := (b.b_date::text || ' ' || coalesce(b.b_time,'00:00'))::timestamp;
  return jsonb_build_object(
    'code', b.code, 'status', b.status, 'created_at', b.created_at,
    'date', b.b_date, 'time', b.b_time, 'dur_min', b.dur_min,
    'service_name', b.service_name, 'items', coalesce(b.items, '[]'::jsonb),
    'staff_name', b.staff_name, 'total', b.total, 'notes', b.notes,
    'cancellable', (b.status in ('new','confirmed') and v_start > (now() at time zone 'Africa/Cairo')),
    'shop', jsonb_build_object('name', s.name, 'slug', s.slug, 'handle', s.handle,
                               'phone', s.phone, 'whatsapp', s.whatsapp,
                               'currency', s.currency, 'address', s.address)
  );
end $function$


CREATE OR REPLACE FUNCTION public.coupon_check(p_slug text, p_code text, p_sub numeric DEFAULT 0)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coupon_eval(p_slug, p_code, p_sub);
$function$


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


CREATE OR REPLACE FUNCTION public.coupon_eval(p_slug text, p_code text, p_sub numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c coupons; v_disc numeric; v_code text := upper(trim(coalesce(p_code,'')));
begin
  if v_code = '' then return jsonb_build_object('ok',false,'error','coupon'); end if;
  select * into c from coupons where slug = p_slug and upper(code) = v_code;
  if c.id is null or not c.active then return jsonb_build_object('ok',false,'error','coupon'); end if;
  if c.expires_at is not null and c.expires_at < current_date then return jsonb_build_object('ok',false,'error','coupon'); end if;
  if c.max_uses is not null and c.used >= c.max_uses then return jsonb_build_object('ok',false,'error','coupon'); end if;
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
  v_max := case when coalesce(p->>'max_uses','') = '' then null else greatest((p->>'max_uses')::int,1) end;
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


CREATE OR REPLACE FUNCTION public.lead_create(p jsonb)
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


CREATE OR REPLACE FUNCTION public.order_create(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_code text; v_id bigint; v_total numeric; v_items jsonb; v_want int; v_shop_hits int; v_phone_hits int; s shops; v_sold jsonb;
  v_fee numeric := 0; v_sub numeric; v_area text := nullif(trim(coalesce(p_area,'')),''); v_af numeric; v_when timestamptz := p_when;
  v_cj jsonb; v_disc numeric := 0; v_coupon text := ''; v_cod numeric := 0;
begin
  select * into s from shops where slug = p_slug;
  if s.slug is null then return null; end if;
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
  if not coalesce(p_pickup,false) then
    if v_area is not null then
      select (a->>'fee')::numeric into v_af from jsonb_array_elements(coalesce(s.delivery_areas,'[]'::jsonb)) a where a->>'name' = v_area limit 1;
      if v_af is null then return jsonb_build_object('ok',false,'error','area'); end if;
      v_fee := greatest(v_af, 0);
    else v_fee := coalesce(s.delivery_fee,0); end if;
  else v_area := null; end if;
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
  if v_fee > 0 and coalesce(s.free_ship_over,0) > 0 and (v_sub - v_disc) >= s.free_ship_over then v_fee := 0; end if; if not coalesce(p_pickup,false) and lower(coalesce(p_pay_method,'cash')) = 'cod' and coalesce(s.cod_fee,0) > 0 then v_cod := coalesce(s.cod_fee,0); end if; v_total := greatest(0, v_sub - v_disc) + v_fee + v_cod;
  v_code := upper(substr(md5(random()::text),1,6));
  insert into orders(slug, code, customer, phone, address, notes, items, total, fee, area, when_at, when_text, discount, coupon, cod_fee)
  values (p_slug, v_code, left(coalesce(p_customer,''),120), left(coalesce(trim(p_phone),''),30), left(coalesce(p_address,''),300), left(coalesce(p_notes,''),1000), v_items, v_total, v_fee, coalesce(v_area,''), v_when,
    case when v_when is null then '' else to_char(v_when at time zone 'Africa/Cairo', 'DD/MM · HH24:MI') end, v_disc, v_coupon, v_cod)
  returning id into v_id;
  if v_coupon <> '' then update coupons set used = used + 1 where slug = p_slug and upper(code) = v_coupon; end if;
  return jsonb_build_object('id', v_id, 'code', v_code, 'total', v_total, 'fee', v_fee, 'sub', v_sub, 'area', coalesce(v_area,''), 'when_at', v_when, 'discount', v_disc, 'coupon', v_coupon, 'cod_fee', v_cod);
end $function$


CREATE OR REPLACE FUNCTION public.order_delete(p_slug text, p_order bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  delete from orders where id = p_order and slug = p_slug;
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.order_open_for_proof(p_code text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from orders o where o.code = upper(trim(coalesce(p_code,''))) and o.status in ('new','confirmed'));
$function$


CREATE OR REPLACE FUNCTION public.order_pay_proof(p_code text, p_phone text, p_path text, p_method text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id bigint; v_slug text; v_state text;
begin
  if nullif(trim(p_code),'') is null or nullif(trim(p_phone),'') is null or nullif(trim(p_path),'') is null then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  select id, slug, pay_state into v_id, v_slug, v_state from orders
   where upper(code) = upper(trim(p_code)) and phone = left(trim(p_phone),30) limit 1;
  if v_id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  if split_part(p_path,'/',1) <> (select code from orders where id = v_id) then
    return jsonb_build_object('ok',false,'error','invalid');
  end if;
  update orders set pay_method = left(coalesce(p_method,''),20), pay_state = 'awaiting',
    proof_path = left(p_path, 300), status_at = now()
   where id = v_id;
  return jsonb_build_object('ok',true,'id',v_id,'pay_state','awaiting');
end $function$


CREATE OR REPLACE FUNCTION public.order_pay_verify(p_slug text, p_id bigint, p_ok boolean)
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
                    status = case when p_ok then 'confirmed' else status end,
                    status_at = now()
   where id = p_id and slug = p_slug and pay_state = 'awaiting';
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'pay_state',case when p_ok then 'confirmed' else 'rejected' end);
end $function$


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


CREATE OR REPLACE FUNCTION public.order_status(p_slug text, p_order bigint, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := lower(coalesce(p_status,'new'));
begin
  if auth.uid() is null or not exists (select 1 from shops where slug=p_slug and owner_user=auth.uid()) then return false; end if;
  if v not in ('new','preparing','ready','done','cancelled') then return false; end if;
  update orders set status=v, status_at=now() where id=p_order and slug=p_slug;
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.order_track(p_code text, p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare o orders%rowtype; s shops%rowtype; v_phone text;
begin
  v_phone := regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g');
  if length(trim(coalesce(p_code,''))) < 4 or length(v_phone) < 4 then return null; end if;
  select * into o from orders where upper(code) = upper(trim(p_code)) and right(regexp_replace(phone, '[^0-9]', '', 'g'), 4) = right(v_phone, 4) order by created_at desc limit 1;
  if o.id is null then return null; end if;
  select * into s from shops where slug = o.slug;
  return jsonb_build_object('code',o.code,'status',o.status,'status_at',o.status_at,'created_at',o.created_at,
    'total',o.total,'items',o.items,'address',o.address,'fee',o.fee,'area',o.area,'when_text',o.when_text,
    'pay_state',o.pay_state,'pay_method',o.pay_method,'cod_fee',coalesce(o.cod_fee,0),'pay_note',o.pay_note,'has_proof',(o.proof_path <> ''),
    'shop',jsonb_build_object('name',s.name,'slug',s.slug,'phone',s.phone,'whatsapp',s.whatsapp,'currency',s.currency,'handle',s.handle));
end $function$


CREATE OR REPLACE FUNCTION public.receipt_owned_by(p_code text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from orders o join shops s on s.slug = o.slug
                 where o.code = upper(trim(coalesce(p_code,''))) and s.owner_user = auth.uid());
$function$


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


CREATE OR REPLACE FUNCTION public.rental_book(p_slug text, p_unit bigint, p_from date, p_to date, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_price numeric; v_min int; v_nights int; v_total numeric; v_code text; v_id bigint; v_today date := (now() at time zone 'Africa/Cairo')::date; v_busy_from date; v_busy_to date; v_shop_hits int; v_phone_hits int;
begin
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


CREATE OR REPLACE FUNCTION public.rental_delete(p_slug text, p_id bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  delete from rental_bookings where id = p_id and slug = p_slug;
  return found;
end $function$


CREATE OR REPLACE FUNCTION public.rental_public(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select jsonb_build_object( 'shop', (select jsonb_build_object('slug',s.slug,'template',s.template,'name',s.name,'tagline',s.tagline, 'phone',s.phone,'whatsapp',s.whatsapp,'hours',s.hours,'address',s.address,'currency',s.currency, 'theme',s.theme,'hero',s.hero) from shops s where s.slug = p_slug), 'units', (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'price',p.price,'image',p.image, 'name_en',p.name_en,'category',p.category,'category_en',p.category_en,'descr',p.descr,'descr_en',p.descr_en,'sort',p.sort,'min_days',p.min_days) order by p.sort, p.id),'[]'::jsonb) from products p where p.slug = p_slug and p.active), 'busy', (select coalesce(jsonb_agg(jsonb_build_object('u',b.product_id,'a',b.d_from,'b',b.d_to,'k',b.status) order by b.d_from, b.id),'[]'::jsonb) from rental_bookings b where b.slug = p_slug and b.status in ('new','confirmed','blocked') and b.d_to >= (now() at time zone 'Africa/Cairo')::date) ); $function$


CREATE OR REPLACE FUNCTION public.rental_status(p_slug text, p_id bigint, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;
  if coalesce(p_status,'') not in ('new','confirmed','cancelled') then return false; end if;
  update rental_bookings set status = p_status where id = p_id and slug = p_slug and status <> 'blocked';
  return found;
end $function$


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


CREATE OR REPLACE FUNCTION public.review_create(p_slug text, p_code text, p_phone text, p_rating integer, p_text text DEFAULT ''::text, p_name text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare o orders; v_ph text := regexp_replace(coalesce(p_phone,''),'\D','','g');
begin
  if p_rating is null or p_rating < 1 or p_rating > 5 then return jsonb_build_object('ok',false,'error','rating'); end if;
  select * into o from orders where slug = p_slug and code = upper(trim(coalesce(p_code,''))) limit 1;
  if o.id is null then return jsonb_build_object('ok',false,'error','order'); end if;
  if right(regexp_replace(coalesce(o.phone,''),'\D','','g'), 4) <> right(v_ph, 4) then return jsonb_build_object('ok',false,'error','order'); end if;
  if coalesce(o.status,'new') <> 'done' then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if exists (select 1 from reviews where slug = p_slug and order_id = o.id) then return jsonb_build_object('ok',false,'error','exists'); end if;
  insert into reviews(slug, order_id, code, phone, name, rating, text)
  values (p_slug, o.id, o.code, left(v_ph, 20), left(coalesce(o.customer,''),120), p_rating, left(coalesce(p_text,''),600));
  return jsonb_build_object('ok',true,'rating',p_rating);
end $function$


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
    'shop', to_jsonb(s) - 'owner_key' - 'owner_user',
    'products', (select coalesce(jsonb_agg(to_jsonb(p) order by p.sort,p.id),'[]'::jsonb) from products p where p.slug = p_slug),
    'orders', (select coalesce(jsonb_agg(to_jsonb(o) order by o.id desc),'[]'::jsonb) from orders o where o.slug = p_slug)
  );
end $function$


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
  if s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  v := least(greatest(coalesce(p_fee,0),0),1000000);
  update shops set cod_fee = v where slug = s.slug;
  return jsonb_build_object('ok',true,'cod_fee',v);
end $function$


CREATE OR REPLACE FUNCTION public.shop_create(p_template text, p_name text, p_theme jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_slug text; v_base text; v_uid uuid := auth.uid(); v_h text; v_hb text;
begin
  if v_uid is null then raise exception 'login required' using errcode='28000'; end if;
  if (select count(*) from shops where owner_user = v_uid) >= 20 then raise exception 'shop limit' using errcode='54000'; end if;
  v_base := lower(regexp_replace(coalesce(nullif(trim(p_name),''),'shop'),'[^a-zA-Z0-9]+','-','g'));
  v_base := trim(both '-' from v_base);
  if v_base = '' then v_base := 'shop'; end if;
  v_base := left(v_base, 20);
  loop v_slug := v_base || '-' || substr(md5(random()::text),1,5); exit when not exists (select 1 from shops where slug = v_slug); end loop;
  v_hb := left(nullif(public.shop_slugify(p_name),''),32);
  if v_hb is null then v_hb := v_base; end if;
  v_h := v_hb;
  while exists (select 1 from shops where lower(handle) = v_h or lower(slug) = v_h) loop
    v_h := left(v_hb,28) || '-' || substr(md5(random()::text),1,4);
  end loop;
  insert into shops(slug, owner_key, template, name, theme, owner_user, handle)
  values (v_slug, substr(md5(random()::text || clock_timestamp()::text),1,20), coalesce(p_template,'shop'),
          left(coalesce(nullif(trim(p_name),''),'متجري'),80), coalesce(p_theme,'{}'::jsonb), v_uid, v_h);
  return jsonb_build_object('slug', v_slug, 'handle', v_h);
end $function$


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
                              shop_slug, shop_name, owner_user, archived_from_id)
    select id, slug, code, customer, phone, address, notes, items, total, status,
           created_at, status_at, fee, area, when_at, when_text, discount, coupon,
           p_slug, s.name, s.owner_user, id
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
end $function$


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
  v_h := left(public.shop_slugify(p_handle),40);
  if length(v_h) < 3 then return jsonb_build_object('ok',false,'error','format'); end if;
  if v_h in ('s','site','dashboard','index','api','admin','login','shop','shops','robots','sitemap','functions','assets','app','order','orders','booking','bookings','status') then
    return jsonb_build_object('ok',false,'error','reserved');
  end if;
  if exists (select 1 from shops where (lower(handle) = v_h or lower(slug) = v_h) and slug <> p_slug) then
    return jsonb_build_object('ok',false,'error','taken');
  end if;
  update shops set handle = v_h, updated_at = now() where slug = p_slug;
  return jsonb_build_object('ok',true,'handle',v_h);
end $function$


CREATE OR REPLACE FUNCTION public.shop_index()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('handle',handle,'name',name,'template',template,'updated_at',updated_at) order by handle),'[]'::jsonb)
  from shops where handle is not null and owner_user is not null;
$function$


CREATE OR REPLACE FUNCTION public.shop_menu_default()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if coalesce(new.menu_only,false) = false and new.template in ('cafe','bakery') then new.menu_only := true; end if;
  return new;
end $function$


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
  if s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set menu_only = coalesce(p_on,false) where slug = s.slug;
  return jsonb_build_object('ok',true,'menu_only',coalesce(p_on,false));
end $function$


CREATE OR REPLACE FUNCTION public.shop_mine()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('slug',slug,'name',name,'template',template) order by created_at desc),'[]'::jsonb)
  from shops where owner_user = auth.uid() and auth.uid() is not null;
$function$


CREATE OR REPLACE FUNCTION public.shop_orders_archive(p_limit integer DEFAULT 200)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(x order by x.deleted_at desc), '[]'::jsonb)
  from (
    select code, customer, phone, total, status, created_at, deleted_at,
           shop_name, shop_slug,
           coalesce(items, '[]'::jsonb) as items
      from orders_archive
     where owner_user = auth.uid()
     order by deleted_at desc
     limit greatest(1, least(coalesce(p_limit, 200), 500))
  ) x;
$function$


CREATE OR REPLACE FUNCTION public.shop_owns_folder(p_folder text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from shops where slug = p_folder and owner_user = auth.uid());
$function$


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
  if s.owner_user is distinct from auth.uid() then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'code',o.code,'total',o.total,'customer',o.customer,
      'created_at',o.created_at,'pay_state',o.pay_state,'pay_method',o.pay_method,
      'proof_path',o.proof_path,'has_proof',(o.proof_path <> '')) order by o.created_at desc),'[]'::jsonb)
    into out from orders o
    where o.slug = p_slug and coalesce(o.pay_method,'') <> ''
      and o.created_at > now() - interval '120 days';
  return out;
end $function$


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
  if s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set pay = jsonb_build_object(
      'methods', coalesce(to_jsonb(p_methods), '[]'::jsonb),
      'handle',  coalesce(btrim(p_handle), ''),
      'note',    coalesce(btrim(p_note), '')
    ) where slug = s.slug;
  return jsonb_build_object('ok', true);
end $function$


CREATE OR REPLACE FUNCTION public.shop_public(p_slug text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
with s as (select * from shops where slug = p_slug or lower(handle) = lower(p_slug) limit 1)
select jsonb_build_object(
  'shop', (select jsonb_build_object('slug',s.slug,'handle',s.handle,'template',s.template,'name',s.name,'name_en',s.name_en,'tagline',s.tagline,'tagline_en',s.tagline_en,
    'phone',s.phone,'whatsapp',s.whatsapp,'hours',s.hours,'hours_en',s.hours_en,'address',s.address,'address_en',s.address_en,'currency',s.currency,
    'theme',s.theme,'hero',s.hero,'claimed',(s.owner_user is not null),'demo',coalesce(s.is_demo,false),
    'delivery_fee',coalesce(s.delivery_fee,0),'min_order',coalesce(s.min_order,0),'free_ship_over',coalesce(s.free_ship_over,0),'lang',coalesce(s.lang,'ar'),'cod_fee',coalesce(s.cod_fee,0),'menu_only',coalesce(s.menu_only,false),'closed',coalesce(s.closed,false),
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
$function$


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
                    'delivery_areas','schedule_on','prep_minutes','social','gallery');
    if array_length(v_unknown, 1) > 0 then
      raise notice 'shop_save: unknown shop keys %', v_unknown;
      insert into shop_save_unknown_keys (slug, scope, key)
      select p_slug, 'shop', unnest(v_unknown)
      on conflict (slug, scope, key) do update set seen_at = now(), hits = shop_save_unknown_keys.hits + 1;
    end if;
  end if;

  if jsonb_typeof(p_products) = 'array' then
    select coalesce(array_agg(distinct k order by k), '{}') into v_unknown
    from jsonb_array_elements(p_products) as e, jsonb_object_keys(e) as k
    where k not in ('id','name','price','image','category','descr','sort','active','minDays','durMin',
                    'soldOut','variants','name_en','descr_en','category_en');
    if array_length(v_unknown, 1) > 0 then
      raise notice 'shop_save: unknown product keys %', v_unknown;
      insert into shop_save_unknown_keys (slug, scope, key)
      select p_slug, 'product', unnest(v_unknown)
      on conflict (slug, scope, key) do update set seen_at = now(), hits = shop_save_unknown_keys.hits + 1;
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
    delivery_areas = case when jsonb_typeof(p_shop->'delivery_areas') = 'array' then p_shop->'delivery_areas' else delivery_areas end,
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
  where slug = p_slug;

  if p_products is not null and jsonb_typeof(p_products) = 'array' and jsonb_array_length(p_products) > 0 then
    /* keep the ids of products that already exist, so a customer's open cart keeps pointing at the same row */
    update products p set
      name = coalesce(x->>'name',''),
      price = greatest(coalesce((x->>'price')::numeric,0),0),
      image = coalesce(x->>'image',''),
      category = coalesce(x->>'category',''),
      descr = coalesce(x->>'descr',''),
      sort = coalesce((x->>'sort')::int, p.sort),
      active = coalesce((x->>'active')::boolean, true),
      min_days = greatest(least(case when coalesce(x->>'minDays','') ~ '^[0-9]+$' then (x->>'minDays')::int else p.min_days end, 365), 1),
      dur_min = greatest(least(case when coalesce(x->>'durMin','') ~ '^[0-9]+$' then (x->>'durMin')::int else p.dur_min end, 600), 5),
      sold_out = (case when coalesce(x->>'soldOut','') in ('true','false') then (x->>'soldOut')::boolean else p.sold_out end), name_en = case when x ? 'name_en' then nullif(x->>'name_en','') else p.name_en end, descr_en = case when x ? 'descr_en' then nullif(x->>'descr_en','') else p.descr_en end, category_en = case when x ? 'category_en' then nullif(x->>'category_en','') else p.category_en end
    from jsonb_array_elements(p_products) with ordinality as t(x, ord)
    where coalesce(x->>'id','') ~ '^[0-9]+$' and p.id = (x->>'id')::bigint and p.slug = p_slug;

    insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants,name_en,descr_en,category_en)
    select p_slug, coalesce(x->>'name',''), greatest(coalesce((x->>'price')::numeric,0),0), coalesce(x->>'image',''), coalesce(x->>'category',''), coalesce(x->>'descr',''),
      coalesce((x->>'sort')::int, (ord-1)::int), coalesce((x->>'active')::boolean,true),
      greatest(least(case when coalesce(x->>'minDays','') ~ '^[0-9]+$' then (x->>'minDays')::int else 1 end, 365), 1),
      greatest(least(case when coalesce(x->>'durMin','') ~ '^[0-9]+$' then (x->>'durMin')::int else 30 end, 600), 5),
      (case when coalesce(x->>'soldOut','') in ('true','false') then (x->>'soldOut')::boolean else false end), nullif(x->>'variants','')::jsonb, nullif(x->>'name_en',''), nullif(x->>'descr_en',''), nullif(x->>'category_en','') from jsonb_array_elements(p_products) with ordinality as t(x, ord)
    where not (coalesce(x->>'id','') ~ '^[0-9]+$' and exists (select 1 from products p2 where p2.id = (x->>'id')::bigint and p2.slug = p_slug));

    delete from products where slug = p_slug
      and id not in (select (x->>'id')::bigint from jsonb_array_elements(p_products) x where coalesce(x->>'id','') ~ '^[0-9]+$') and xmin::text <> pg_current_xact_id()::text;

    update products p set variants = nullif(x->>'variants','')::jsonb
      from jsonb_array_elements(p_products) x
      where coalesce(x->>'id','') ~ '^[0-9]+$' and p.id = (x->>'id')::bigint and p.slug = p_slug;
  end if;

  return true;
end $function$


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
  if s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set free_ship_over = least(greatest(coalesce(p_free_over,0),0),1000000) where slug = s.slug;
  return jsonb_build_object('ok',true,'free_ship_over',least(greatest(coalesce(p_free_over,0),0),1000000));
end $function$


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


CREATE OR REPLACE FUNCTION public.status_counts()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  );
$function$
