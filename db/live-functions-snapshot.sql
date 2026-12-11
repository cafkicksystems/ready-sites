-- لمحة مرجعية عن الدوال الحقيقية في قاعدة البيانات، مش ملف تشغيل.
-- ده تفريغ آلي من pg_get_functiondef لكل دوال schema public (98 دالة) وقت أخده.
-- قاعدة البيانات هي المصدر، والملف ده للمراجعة بس: تعديله مش بينشر أي حاجة،
-- وأي دالة بتتغير لازم تتاخد من جديد بالسكربت اللي جنبه.
-- اتأخد بـ db/live-functions-dump.sql. اتفحص على مفاتيح أو توكنات أو أسرار: مفيش.
-- آخر تحديث: 2026-12-11 (التفريغ اللي قبله كان ٥٩ دالة وكان لسه فيه مطابقة آخر ٤ أرقام).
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

CREATE OR REPLACE FUNCTION public.booking_cancel(p_code text, p_phone text, p_slug text DEFAULT NULL::text)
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
  update bookings set status = 'cancelled' where id = b.id;
  return jsonb_build_object('ok', true, 'status', 'cancelled');
end $function$

CREATE OR REPLACE FUNCTION public.booking_create(p_slug text, p_service bigint, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text, p_hp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('ok',false,'error','bot'); end if;
  begin
    return public.booking_create_core(p_slug,p_service,p_date,p_time,p_staff,p_customer,p_phone,p_notes);
  exception when others then
    if sqlerrm like 'rate_limited%' then
      return jsonb_build_object('ok',false,'error','rate','message',sqlerrm);
    end if;
    raise;
  end;
end $function$

CREATE OR REPLACE FUNCTION public.booking_create_core(p_slug text, p_service bigint, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.booking_create_ungated(p_slug, p_service, p_date, p_time, p_staff, p_customer, p_phone, p_notes);
end $function$

CREATE OR REPLACE FUNCTION public.booking_create_multi(p_slug text, p_services jsonb, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text, p_hp text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(p_hp,'') <> '' then return jsonb_build_object('ok',false,'error','bot'); end if;
  begin
    return public.booking_create_multi_core(p_slug,p_services,p_date,p_time,p_staff,p_customer,p_phone,p_notes);
  exception when others then
    if sqlerrm like 'rate_limited%' then
      return jsonb_build_object('ok',false,'error','rate','message',sqlerrm);
    end if;
    raise;
  end;
end $function$

CREATE OR REPLACE FUNCTION public.booking_create_multi_core(p_slug text, p_services jsonb, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.booking_create_multi_ungated(p_slug, p_services, p_date, p_time, p_staff, p_customer, p_phone, p_notes);
end $function$

CREATE OR REPLACE FUNCTION public.booking_create_multi_ungated(p_slug text, p_services jsonb, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text)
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
  v_sfrom text; v_sto text; v_hor int; v_closed boolean;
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
end $function$

CREATE OR REPLACE FUNCTION public.booking_create_ungated(p_slug text, p_service bigint, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  /* مسار واحد للقواعد: خدمة واحدة = قايمة فيها خدمة واحدة */
  select public.booking_create_multi(p_slug, jsonb_build_array(jsonb_build_object('id', p_service)), p_date, p_time, p_staff, p_customer, p_phone, p_notes);
$function$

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
   'service_name', b.service_name,
   'service_name_en', coalesce(nullif(b.service_name_en,''), (select p.name_en from products p where p.id = b.product_id), ''),
   'items', coalesce(b.items, '[]'::jsonb), 'staff_name', b.staff_name, 'total', b.total, 'notes', b.notes,
   'cancellable', (b.status in ('new','confirmed') and v_start > (now() at time zone 'Africa/Cairo')),
   'reviewed',exists(select 1 from reviews r where r.slug=b.slug and r.booking_id=b.id),'shop', jsonb_build_object('name', s.name, 'slug', s.slug, 'handle', s.handle, 'phone', s.phone, 'whatsapp', s.whatsapp, 'currency', s.currency, 'address', s.address)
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

CREATE OR REPLACE FUNCTION public.order_create_checked_core(p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb, p_pickup boolean DEFAULT false, p_area text DEFAULT NULL::text, p_when timestamp with time zone DEFAULT NULL::timestamp with time zone, p_coupon text DEFAULT NULL::text, p_pay_method text DEFAULT 'cash'::text, p_mode text DEFAULT NULL::text, p_table text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  /* البوابة قبل حدود المعدل، عشان محل مقفول مايتكتبلهش صفوف في order_blocked */
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.order_create_checked_ungated(p_slug, p_customer, p_phone, p_address, p_notes, p_items,
                                             p_pickup, p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $function$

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
  select jsonb_agg(jsonb_build_object('id',p.id,'name',case when v.vname is null then p.name else p.name || ' (' || v.vname || ')' end,'price',coalesce(v.vprice,p.price),'qty',q.qty,'variant',v.vname,'name_en',case when nullif(p.name_en,'') is null then null when v.vname is null then p.name_en else p.name_en || ' (' || coalesce(v.vname_en,v.vname) || ')' end,'variant_en',v.vname_en)), sum(coalesce(v.vprice,p.price)*q.qty) into v_items, v_sub
  from (select (x->>'id')::bigint as id, least(coalesce((x->>'qty')::int,0),99) as qty, nullif(trim(coalesce(x->>'variant','')),'') as vk from jsonb_array_elements(p_items) x) q
  join products p on p.id = q.id and p.slug = p_slug and p.active and not coalesce(p.sold_out,false) left join lateral (select e->>'name' as vname, nullif(e->>'name_en','') as vname_en, nullif(e->>'price','')::numeric as vprice from jsonb_array_elements(coalesce(p.variants,'[]'::jsonb)) e where q.vk is not null and (e->>'name' = q.vk or e->>'key' = q.vk) limit 1) v on true where q.qty > 0;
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

CREATE OR REPLACE FUNCTION public.order_gate_open(p_slug text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((
    select case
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
  update orders set status_times = case when coalesce(status_times,'{}'::jsonb) ? v then status_times else coalesce(status_times,'{}'::jsonb) || jsonb_build_object(v, to_jsonb(now())) end, status=v, status_at=now() where id=p_order and slug=p_slug;
  return true;
end $function$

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
    'total',o.total,'items',o.items,'address',o.address,'fee',o.fee,'area',o.area,'when_text',o.when_text,
    'pay_state',o.pay_state,'pay_method',o.pay_method,'svc_mode',o.svc_mode,'table',o.table_no,'cod_fee',coalesce(o.cod_fee,0),'pay_note',o.pay_note,'has_proof',(o.proof_path <> ''),
    'reviewed',exists(select 1 from reviews r where r.slug=o.slug and r.order_id=o.id),'shop',jsonb_build_object('name',s.name,'name_en',s.name_en,'address_en',s.address_en,'slug',s.slug,'phone',s.phone,'whatsapp',s.whatsapp,'currency',s.currency,'handle',s.handle,'lang',coalesce(s.lang,'ar')));
end $function$

CREATE OR REPLACE FUNCTION public.order_track(p_code text, p_phone text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.order_track(p_code, p_phone, null);
$function$

CREATE OR REPLACE FUNCTION public.push_mark(p_endpoint text, p_ok boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update push_subs set last_ok = case when p_ok then now() else last_ok end,
                       fails = case when p_ok then 0 else fails + 1 end
   where endpoint = left(p_endpoint,600);
  delete from push_subs where endpoint = left(p_endpoint,600) and fails >= 5;
  return jsonb_build_object('ok',true);
end $function$

CREATE OR REPLACE FUNCTION public.push_ready(p_slug text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists(select 1 from push_subs s where s.slug = p_slug and coalesce(s.fails,0) < 5)
$function$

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

CREATE OR REPLACE FUNCTION public.push_targets(p_code text, p_phone text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('endpoint',p.endpoint,'p256dh',p.p256dh,'auth',p.auth)),'[]'::jsonb)
  from push_subs p
  join orders o on o.slug = p.slug
  where upper(o.code) = upper(trim(coalesce(p_code,'')))
    and right(regexp_replace(coalesce(o.phone,''),'[^0-9]','','g'),4) = right(regexp_replace(coalesce(p_phone,''),'[^0-9]','','g'),4)
    and o.created_at > now() - interval '1 day';
$function$

CREATE OR REPLACE FUNCTION public.receipt_owned_by(p_code text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from orders o join shops s on s.slug = o.slug
                 where o.code = upper(trim(coalesce(p_code,''))) and s.owner_user = auth.uid());
$function$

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
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;
  return public.rental_book_ungated(p_slug, p_unit, p_from, p_to, p_customer, p_phone, p_notes);
end $function$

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
   'date_from', b.d_from, 'date_to', b.d_to, 'nights', b.nights, 'total', b.total, 'notes', b.notes,
   'unit_name', coalesce((select p.name from products p where p.id = b.product_id), ''),
   'unit_name_en', coalesce((select p.name_en from products p where p.id = b.product_id), ''),
   'reviewed',exists(select 1 from reviews r where r.slug=b.slug and r.rental_id=b.id),'shop', jsonb_build_object('name', s.name, 'name_en', s.name_en, 'slug', s.slug, 'handle', s.handle, 'template', s.template, 'phone', s.phone, 'whatsapp', s.whatsapp, 'currency', s.currency, 'address', s.address)
  );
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
  if right(regexp_replace(coalesce(b.phone,''),'\D','','g'),4) <> right(v_ph,4) then return jsonb_build_object('ok',false,'error','order'); end if;
  if coalesce(b.status,'new') = 'cancelled' then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if (b.b_date + coalesce(nullif(b.b_time,'')::time,'00:00'::time)) > (now() at time zone 'Africa/Cairo')
     then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if exists (select 1 from reviews where slug = p_slug and booking_id = b.id) then return jsonb_build_object('ok',false,'error','exists'); end if;
  insert into reviews(slug, booking_id, code, phone, name, rating, text)
  values (p_slug, b.id, b.code, left(v_ph,20), left(coalesce(b.customer,''),120), p_rating, left(coalesce(p_text,''),600));
  return jsonb_build_object('ok',true,'rating',p_rating);
end $function$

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
  if right(regexp_replace(coalesce(r.phone,''),'\D','','g'),4) <> right(v_ph,4) then return jsonb_build_object('ok',false,'error','order'); end if;
  if coalesce(r.status,'new') = 'cancelled' then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if coalesce(r.d_to, r.d_from) >= (now() at time zone 'Africa/Cairo')::date
     then return jsonb_build_object('ok',false,'error','not_done'); end if;
  if exists (select 1 from reviews where slug = p_slug and rental_id = r.id) then return jsonb_build_object('ok',false,'error','exists'); end if;
  insert into reviews(slug, rental_id, code, phone, name, rating, text)
  values (p_slug, r.id, r.code, left(v_ph,20), left(coalesce(r.customer,''),120), p_rating, left(coalesce(p_text,''),600));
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
    w := public.rl_gate('phone', phone, 3, 600);
    if w > 0 then raise exception 'rate_limited: جرب تاني بعد % ثانية', w using errcode = 'P0001'; end if;
  end if;
  if slug is not null and length(slug) > 0 then
    w := public.rl_gate('shop', slug, 20, 600);
    if w > 0 then raise exception 'rate_limited: المحل ده استقبل طلبات كتير دلوقتي، جرب تاني بعد % ثانية', w using errcode = 'P0001'; end if;
  end if;
  return new;
end $function$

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
    'products', (select coalesce(jsonb_agg((to_jsonb(p) - 'from_template') || jsonb_build_object('fromTemplate', coalesce(p.from_template,false)) order by p.sort,p.id),'[]'::jsonb) from products p where p.slug = p_slug),
    'orders', (select coalesce(jsonb_agg(to_jsonb(o) order by o.id desc),'[]'::jsonb) from orders o where o.slug = p_slug)
  );
end $function$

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
  if s.owner_user is null or s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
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
  update shops set structure = coalesce((select structure from leads where user_id = v_uid), structure) where slug = v_slug;
  return jsonb_build_object('slug', v_slug, 'handle', v_h);
end $function$

CREATE OR REPLACE FUNCTION public.shop_delete(p_slug text, p_confirm text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops; ids text[];
begin
  if auth.uid() is null then return false; end if;
  /* أي واحد من التلاتة يقبل: السلَج بتاع الصف، أو الهاندل، أو الآي دي اللي الداشبورد بيمشي بيه */
  select * into s from shops where (slug = p_slug or handle = p_slug) and owner_user = auth.uid();
  if s is null then return false; end if;
  if trim(coalesce(p_confirm,'')) <> trim(coalesce(s.name,'')) then return false; end if;
  ids := array(select distinct x from unnest(array[p_slug, s.slug, s.handle]) x
               where x is not null and btrim(x) <> '');
  /* صفوف أرشيف قديمة سايبة من حذف سابق ناقص: بتتمسح ب أي واحد من التلاتة */
  delete from orders_archive where slug = any(ids) or shop_slug = any(ids);
  insert into orders_archive (id, slug, code, customer, phone, address, notes, items, total, status,
                              created_at, status_at, fee, area, when_at, when_text, discount, coupon,
                              shop_slug, shop_name, owner_user, archived_from_id, svc_mode, table_no, status_times)
    select id, slug, code, customer, phone, address, notes, items, total, status,
           created_at, status_at, fee, area, when_at, when_text, discount, coupon,
           s.slug, s.name, s.owner_user, id, svc_mode, table_no, status_times
      from orders where slug = any(ids);
  delete from orders where slug = any(ids);
  delete from bookings where slug = any(ids);
  delete from rental_bookings where slug = any(ids);
  delete from coupons where slug = any(ids);
  delete from reviews where slug = any(ids);
  update leads set shop_slug = null where shop_slug = any(ids);
  delete from products where slug = any(ids);
  delete from push_subs where slug = any(ids);
  delete from order_blocked where slug = any(ids);
  delete from booking_lookup_hits where slug = any(ids);
  delete from shop_save_unknown_keys where slug = any(ids);
  delete from shops where slug = s.slug;
  return true;
end $function$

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

CREATE OR REPLACE FUNCTION public.shop_kind(p_template text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case
    when coalesce(p_template,'') in ('barber','beauty','gym','dental','carwash') then 'booking'
    when coalesce(p_template,'') in ('apt','car') then 'rental'
    else 'order' end
$function$

CREATE OR REPLACE FUNCTION public.shop_kind_set(p_slug text, p_template text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  s shops;
  v_tpl text := nullif(trim(coalesce(p_template,'')), '');
  v_sam int; v_own int; v_ord int; v_bk int; v_rn int; v_menu_cleared boolean := false; v_menu_set boolean := false;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  select * into s from shops where slug = p_slug and owner_user = auth.uid();
  if s.slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;

/* the same list app.js ships as window.TEMPLATES; scripts/ci.mjs compares the two on every push */
  if v_tpl is null or v_tpl not in ('barber','cafe','shop','clothes','elec','bakery','flowers','pharmacy','beauty','gym','dental','carwash','apt','car') then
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

/* the one rule (public.shop_menu_forced): a switched shop ends up in exactly the state a shop of
     that kind would have been created in, and no other state. CONFIRMED 2026-12-09: a value the old
     template forced does not travel (it was never the owner's choice), a value the owner set does. */
  v_menu_set := public.shop_menu_forced(v_tpl) and not coalesce(s.menu_only, false);
  v_menu_cleared := not public.shop_menu_forced(v_tpl) and coalesce(s.menu_only, false)
                    and (public.shop_kind(v_tpl) <> 'order' or public.shop_menu_forced(s.template));
  update shops set template = v_tpl,
                    menu_only = case
                                  when public.shop_menu_forced(v_tpl) then true
                                  when public.shop_menu_forced(s.template) then false
                                  when public.shop_kind(v_tpl) <> 'order' then false
                                  else menu_only end,
                    /* الأصناف المزروعة اللي فضلت من النوع القديم: علامة بقالبها القديم */
                    samples_from_template = case when v_sam > 0 then coalesce(s.samples_from_template, s.template) else null end,
                    updated_at = now()
   where slug = p_slug;
  select * into s from shops where slug = p_slug;
  return jsonb_build_object('ok', true, 'template', s.template, 'kind', s.kind, 'sample_products', v_sam,
                            'menu_only', s.menu_only, 'menu_cleared', v_menu_cleared, 'menu_forced_on', v_menu_set,
                            'samples_from_template', s.samples_from_template);
end $function$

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

CREATE OR REPLACE FUNCTION public.shop_menu_forced(p_template text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$ select false $function$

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

CREATE OR REPLACE FUNCTION public.shop_mine()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('slug',slug,'name',name,'template',template) order by created_at desc),'[]'::jsonb)
  from shops where owner_user = auth.uid() and auth.uid() is not null;
$function$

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
  if s.owner_user is null or s.owner_user is distinct from auth.uid() then return '[]'::jsonb; end if;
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
  if s.owner_user is null or s.owner_user is distinct from auth.uid() then return jsonb_build_object('ok',false,'error','auth'); end if;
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
);
$function$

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
