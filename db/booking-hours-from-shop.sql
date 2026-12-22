/* F-11P: المواعيد المعروضة والسيرفر بيقروا ساعات المحل من مكان واحد.
   الملف ده بيضيف shop_hours_for وبيعيد تعريف المسارين اللي بيحكموا على الميعاد
   (إنشاء الحجز وإعادة جدولته) عشان يقرأوا منها. باقي الجسم زي ما هو بالحرف. */

/* F-11P — ساعات المحل ليوم معيّن من مصدر واحد.
   المشكلة: صفحة المحل بقت بتعرض المواعيد من ساعات صاحب المحل، والسيرفر لسه بيحكم
   بنافذة إعدادات الحجز (booking_defaults || shops.booking). محل ساعاته ٦ الصبح - ١١ بالليل
   وكان القالب ١٠ - ١٠ كان بيعرض للعميل ٦ الصبح والسيرفر يرفضه؛ ومحل مقفول الجمعة من
   ساعاته كان بيعرض مواعيد والسيرفر يقبلها. الاتنين بيقروا من مكانين، فلازم يتوحدوا.

   الدالة دي بترجّع لليوم المطلوب: مقفول؟ ولا فاتح من إمتى لإمتى؟ ولا مفيش ساعات
   متظبطة أصلاً (known=false) — وساعتها اللي بينادي هو اللي يقرر البديل.

   البنية (hours_struct) هي المرجع. لو فاضية، بنقرا النص اللي صاحبه كتبه بنفس
   الدالة اللي بيقراها المتجر (hours_from_text). */

create or replace function public.shop_hours_for(p_slug text, p_date date) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $fn$
declare s shops; v_struct jsonb; v_d int; v_row jsonb; v_o time; v_c time;
begin
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if s.slug is null then return jsonb_build_object('known',false,'closed',false); end if;
  v_d := extract(dow from p_date)::int;
  v_struct := s.hours_struct;
  if jsonb_typeof(coalesce(v_struct,'[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(v_struct,'[]'::jsonb)) = 0 then
    v_struct := public.hours_from_text(s.hours);
  end if;
  if v_struct is null or jsonb_typeof(v_struct) <> 'array' or jsonb_array_length(v_struct) = 0 then
    return jsonb_build_object('known',false,'closed',false);
  end if;
  select x into v_row from jsonb_array_elements(v_struct) x
    where coalesce((x->>'d')::int,-1) = v_d limit 1;
  if v_row is null then return jsonb_build_object('known',false,'closed',false); end if;
  if coalesce((v_row->>'x')::boolean,false) then return jsonb_build_object('known',true,'closed',true); end if;
  begin
    v_o := (v_row->>'o')::time; v_c := (v_row->>'c')::time;
  exception when others then return jsonb_build_object('known',false,'closed',false); end;
  if v_o is null or v_c is null or v_o = v_c then
    return jsonb_build_object('known',false,'closed',false);
  end if;
  return jsonb_build_object('known',true,'closed',false,'o',to_char(v_o,'HH24:MI'),'c',to_char(v_c,'HH24:MI'));
end $fn$;
revoke all on function public.shop_hours_for(text,date) from public;
grant execute on function public.shop_hours_for(text,date) to anon, authenticated;


CREATE OR REPLACE FUNCTION public.booking_create_multi_ungated(p_slug text, p_services jsonb, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text, p_party integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_set jsonb; v_cap int; v_step int; v_open time; v_close time; v_t time; v_end time;
  v_om int; v_cm int; v_tm int; v_endm int;
  v_today date; v_now time; v_dur int; v_total numeric; v_items jsonb; v_names text; v_first bigint;
  v_staff text := coalesce(nullif(trim(p_staff),''),''); v_staff_name text := ''; v_free text;
  v_taken int; v_code text; v_id bigint; v_shop_hits int; v_phone_hits int; v_n int; v_broke int;
  v_sfrom text; v_sto text; v_hor int; v_closed boolean; v_hours jsonb; v_party int; v_party_pricing text; v_heads int; v_books int; v_staffs int; v_heads_all int;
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
  /* F-11P: الساعات من المحل، مش من إعدادات الحجز — نفس اللي بيشوفه العميل على صفحة المحل.
     إعدادات الحجز ليها الخطوة والسعة والاستاف والاستراحات بس. لو المالك ماكتبش ساعات،
     مفيش ساعات = مفيش مواعيد، نفس اللي الصفحة بتعمله بالحرف. */
  v_hours := public.shop_hours_for(p_slug, p_date);
  if coalesce((v_hours->>'closed')::boolean,false) then return jsonb_build_object('ok',false,'error','closed'); end if;
  /* مفيش ساعات متظبطة = مفيش مواعيد، زي الصفحة بالحرف. محل من غير ساعات مش محل
     جاهز، فالسماح له بحجز هنا كان بيسيب باب مفتوح لحاجة الصفحة بترفضها. */
  if not coalesce((v_hours->>'known')::boolean,false) then
    return jsonb_build_object('ok',false,'error','nohours');
  end if;
  v_open := (v_hours->>'o')::time; v_close := (v_hours->>'c')::time;
  /* قفل بعد نص الليل: القفل 00:00، أو أي قفل قبل الفتح، معناه آخر اليوم مش أوله.
     نفس قاعدة الصفحة (closeRaw<=open → +1440) عشان السيرفر مايرفضش ميعاد الصفحة بتعرضه. */
  v_om := (extract(epoch from v_open)/60)::int;
  v_cm := (extract(epoch from v_close)/60)::int;
  if v_cm <= v_om then v_cm := v_cm + 1440; end if;
  v_step := greatest(coalesce((v_set->>'step')::int,30),5);
  v_cap := greatest(coalesce((v_set->>'capacity')::int,1),1);
  begin v_t := p_time::time; exception when others then return jsonb_build_object('ok',false,'error','invalid'); end;
  v_today := (now() at time zone 'Africa/Cairo')::date;
  v_now := (now() at time zone 'Africa/Cairo')::time;
  if p_date < v_today then return jsonb_build_object('ok',false,'error','past'); end if;
  if p_date = v_today and v_t < v_now then return jsonb_build_object('ok',false,'error','past'); end if;
  v_tm := (extract(epoch from v_t)/60)::int;
  if v_tm < v_om then v_tm := v_tm + 1440; end if;
  if v_tm < v_om or v_tm >= v_cm then return jsonb_build_object('ok',false,'error','hours'); end if;
  /* a weekday the shop never opens */
  if jsonb_typeof(coalesce(v_set->'closed_days','[]'::jsonb)) = 'array'
     and (v_set->'closed_days') @> to_jsonb(extract(dow from p_date)::int) then
    return jsonb_build_object('ok',false,'error','closed');
  end if;
  if ((v_tm - v_om) % v_step) <> 0 then
    return jsonb_build_object('ok',false,'error','slot');
  end if;
  v_end := v_t + (v_dur || ' minutes')::interval;
  v_endm := v_tm + v_dur;
  if v_endm > v_cm then return jsonb_build_object('ok',false,'error','hours'); end if;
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

CREATE OR REPLACE FUNCTION public.booking_reschedule(p_slug text, p_id bigint, p_date date, p_time text, p_staff text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_dur int; v_set jsonb; v_cap int; v_step int; v_open time; v_close time; v_t time; v_end time;
  v_om int; v_cm int; v_tm int; v_endm int;
  v_staff text := coalesce(nullif(trim(p_staff),''),''); v_staff_name text := ''; v_taken int; v_broke int; v_party int;
  v_sfrom text; v_sto text; v_hor int; v_staffs int; v_heads int; v_hours jsonb;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select dur_min, coalesce(party_size,1) into v_dur, v_party from bookings where id = p_id and slug = p_slug;
  if v_dur is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  select booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb) into v_set from shops s where s.slug = p_slug;
  /* F-11P: الساعات من المحل، مش من إعدادات الحجز — نفس اللي بيشوفه العميل على صفحة المحل.
     إعدادات الحجز ليها الخطوة والسعة والاستاف والاستراحات بس. لو المالك ماكتبش ساعات،
     مفيش ساعات = مفيش مواعيد، نفس اللي الصفحة بتعمله بالحرف. */
  v_hours := public.shop_hours_for(p_slug, p_date);
  if coalesce((v_hours->>'closed')::boolean,false) then return jsonb_build_object('ok',false,'error','closed'); end if;
  /* مفيش ساعات متظبطة = مفيش مواعيد، زي الصفحة بالحرف. محل من غير ساعات مش محل
     جاهز، فالسماح له بحجز هنا كان بيسيب باب مفتوح لحاجة الصفحة بترفضها. */
  if not coalesce((v_hours->>'known')::boolean,false) then
    return jsonb_build_object('ok',false,'error','nohours');
  end if;
  v_open := (v_hours->>'o')::time; v_close := (v_hours->>'c')::time;
  /* قفل بعد نص الليل: القفل 00:00، أو أي قفل قبل الفتح، معناه آخر اليوم مش أوله.
     نفس قاعدة الصفحة (closeRaw<=open → +1440) عشان السيرفر مايرفضش ميعاد الصفحة بتعرضه. */
  v_om := (extract(epoch from v_open)/60)::int;
  v_cm := (extract(epoch from v_close)/60)::int;
  if v_cm <= v_om then v_cm := v_cm + 1440; end if;
  v_step := greatest(coalesce((v_set->>'step')::int,30),5);
  v_cap := greatest(coalesce((v_set->>'capacity')::int,1),1);
  begin v_t := p_time::time; exception when others then return jsonb_build_object('ok',false,'error','invalid'); end;
  if p_date < (now() at time zone 'Africa/Cairo')::date then return jsonb_build_object('ok',false,'error','past'); end if;
  v_tm := (extract(epoch from v_t)/60)::int;
  if v_tm < v_om then v_tm := v_tm + 1440; end if;
  if v_tm < v_om or v_tm >= v_cm then return jsonb_build_object('ok',false,'error','hours'); end if;
  if jsonb_typeof(coalesce(v_set->'closed_days','[]'::jsonb)) = 'array'
     and (v_set->'closed_days') @> to_jsonb(extract(dow from p_date)::int) then
    return jsonb_build_object('ok',false,'error','closed');
  end if;
  if ((v_tm - v_om) % v_step) <> 0 then return jsonb_build_object('ok',false,'error','slot'); end if;
  v_end := v_t + (v_dur || ' minutes')::interval;
  v_endm := v_tm + v_dur;
  if v_endm > v_cm then return jsonb_build_object('ok',false,'error','hours'); end if;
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
