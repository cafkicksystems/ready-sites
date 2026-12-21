/* Party pricing is the shop's own choice (main, 2026-12-21): Shehab decided on 20 Dec 21:25 that the
   booking settings carry one switch — price per person, or one price per booking — and that there is no
   niche or activity-type mapping. The switch, the shop page and the create path already followed it;
   two things did not:
     1. adding a person to a booking changed the party size and left the total alone, so a per-person
        shop undercharged every time it added someone (and a per-booking shop is unaffected, correctly).
     2. the defaults and the create function still described pricing as coming from the activity type.
   This file re-prices booking_party_add from the booking's own lines, under the shop's setting, and
   corrects the two comments. Behaviour for a per-booking shop is unchanged: the total stays put.
   Read live from the database on 2026-12-21; only the lines named above differ from the dump. */
begin;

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
     الافتراضي 'once' لكل الأنواع، والقرار بعد كده للمحل نفسه من إعدادات الحجز — مفيش ربط بنوع النشاط (قرار ٢٠ ديسمبر). */
  end) || jsonb_build_object('closed_days','[]'::jsonb,'breaks','[]'::jsonb,'horizon',21,'party_pricing','once')
$function$;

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
  /* سعر الحجز: إعداد المحل هو اللي بيقول هل السعر للفرد ولا للحجز كله — مفيش استنتاج من نوع النشاط */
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

CREATE OR REPLACE FUNCTION public.booking_party_add(p_slug text, p_id bigint, p_extra integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b bookings; s shops; v_set jsonb; v_cap int; v_heads int; v_add int; v_staffs int; v_pp text; v_unit numeric; v_new int; v_total numeric;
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
  /* إعداد المحل هو اللي بيقول هل الفرد الزيادة بيتحسب ولا لأ — نفس الإعداد اللي الحجز اتسعر بيه */
  v_pp := coalesce(v_set->>'party_pricing','once');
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
  /* سعر الفرد الواحد من سطور الحجز نفسه؛ الحجز القديم اللي مالهوش سطور بيقسم إجماليه على أفراده */
  v_new := b.party_size + v_add;
  if jsonb_array_length(coalesce(b.items,'[]'::jsonb)) > 0 then
    select coalesce(sum(coalesce((e->>'price')::numeric,0)),0) into v_unit from jsonb_array_elements(b.items) e;
  else
    v_unit := coalesce(b.total,0) / greatest(coalesce(b.party_size,1),1);
  end if;
  if v_pp = 'per_head' then v_total := v_unit * v_new; else v_total := coalesce(b.total,0); end if;
  update bookings set party_size = v_new, total = v_total where id = b.id;
  return jsonb_build_object('ok',true,'party',v_new,'total',v_total,'per_head',(v_pp = 'per_head'));
end $function$;

commit;
