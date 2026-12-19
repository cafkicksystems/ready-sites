/* ساعات المحل من مصدر واحد.
   قبل كده: النص اللي بيتعرض، بنية اليوم اللي بتحكم القفل، وإعدادات الحجز اللي بتبني المواعيد —
   تلات قيم ممكن تتخالف، فالمحل بيبان فاتح ٦ الصبح لحد ١٢ بالليل ومواعيده بتوصل ١٠ بالليل.
   بعد كده: البنية هي المرجع. لو فاضية، بتتولّد من النص اللي صاحبه كتبه. لو النص مش مفهوم،
   الحالة بتبقى «مش معروف» — مش «فاتح ٢٤ ساعة» زي الأول. */

-- 1) قراءة النص اللي صاحبه كتبه: ٩ ص - ١٢ م / 6 AM - 12 PM / 10:00 - 23:00 / 24 ساعة
create or replace function public.hours_from_text(p_text text)
 returns jsonb language plpgsql immutable as $fn$
declare t text; m text[]; oh int; om int; ch int; cm int; osuf text; csuf text;
        o time; c time; dow int; out jsonb := '[]'::jsonb; closed int[] := '{}';
        day_pat text[]; i int; all_day boolean := false;
begin
  if p_text is null or btrim(p_text) = '' then return null; end if;
  t := translate(p_text, '٠١٢٣٤٥٦٧٨٩', '0123456789');

  /* الأيام المقفولة: «الجمعة مقفول»، «السبت والأحد مقفولين» */
  day_pat := array['الاحد','الأحد','الاثنين','الثلاثاء','الاربعاء','الأربعاء','الخميس','الجمعة','السبت'];
  for i in 1..array_length(day_pat,1) loop
    if t like '%' || day_pat[i] || '%' and (t like '%' || day_pat[i] || '%مقفول%' or t like '%' || day_pat[i] || '%مغلق%'
        or t ~ (day_pat[i] || '[^0-9]{0,20}(مقفول|مغلق)')) then
      closed := closed || case day_pat[i]
        when 'الاحد' then 0 when 'الأحد' then 0
        when 'الاثنين' then 1 when 'الثلاثاء' then 2
        when 'الاربعاء' then 3 when 'الأربعاء' then 3
        when 'الخميس' then 4 when 'الجمعة' then 5 else 6 end;
    end if;
  end loop;

  /* ٢٤ ساعة / مفتوح ٢٤ ساعة / 24 hours */
  if t ~ '24' and (t like '%ساعة%' or t ilike '%hour%' or t ilike '%open%' or t like '%مفتوح%') then
    all_day := true;
  end if;

  if all_day then
    for dow in 0..6 loop
      out := out || jsonb_build_object('d', dow, 'o', '00:00', 'c', '23:59', 'x', dow = any(closed));
    end loop;
    return out;
  end if;

  /* المدى: ٩ ص - ٥ م / من ٩ لـ ٥ / 9ص-5م / 10:00 - 23:00 / 9 to 5 */
  m := regexp_match(t, '([0-9]{1,2})(?::([0-9]{2}))?\s*(ص|م|AM|PM)?\s*(?:-|–|—|لـ|ل|إلى|الى|to|until)\s*([0-9]{1,2})(?::([0-9]{2}))?\s*(ص|م|AM|PM)?');
  /* سطر فيه أيام مقفولة بس («الجمعة مقفول»): بنسجّل اليوم المقفول، وباقي الأيام مش معروفة
     (من غير وقت) — مش بنخترعلها ساعات ولا بنقول إنها مقفولة */
  if m is null then
    if array_length(closed, 1) is null then return null; end if;
    for dow in 0..6 loop
      out := out || jsonb_build_object('d', dow, 'o', null, 'c', null, 'x', dow = any(closed));
    end loop;
    return out;
  end if;
  oh := m[1]::int; om := coalesce(nullif(m[2], '')::int, 0);
  ch := m[4]::int; cm := coalesce(nullif(m[5], '')::int, 0);
  osuf := lower(coalesce(m[3], '')); csuf := lower(coalesce(m[6], ''));
  if osuf = '' and csuf = '' then
    /* «من ٩ لـ ٥» من غير ص/م: النزول معناه الصبح للعصر */
    if oh > ch then csuf := 'pm'; end if;
  elsif osuf = '' then
    /* اللاحقة على الآخر بس: الأول صبح زي ما هو */
    null;
  elsif csuf = '' then
    csuf := osuf;
  end if;
  /* المصري بيكتب «١٢ م» يعني نص الليل، و«١٢ ص» يعني الضهر («١٢ الضهر»).
     العكس هو اللي كان بيقفل محل الساعة ١٢ الضهر ويضيّع لصاحبه ليلته كلها. */
  if osuf in ('م', 'pm') then
    if oh < 12 then oh := oh + 12; elsif oh = 12 then oh := 0; end if;
  end if;
  if csuf in ('م', 'pm') then
    if ch < 12 then ch := ch + 12; elsif ch = 12 then ch := 0; end if;
  end if;
  /* ١٢ ص = ١٢:٠٠ بالضهر، مفيش تحويل */
  if osuf in ('ص', 'am') and oh = 12 then oh := 12; end if;
  if csuf in ('ص', 'am') and ch = 12 then ch := 12; end if;
  if oh > 23 or ch > 24 or om > 59 or cm > 59 then return null; end if;
  o := make_time(oh, om, 0);
  c := case when ch = 24 then time '23:59' else make_time(ch, cm, 0) end;
  if o = c then return null; end if;
  for dow in 0..6 loop
    out := out || jsonb_build_object('d', dow, 'o', to_char(o, 'HH24:MI'), 'c', to_char(c, 'HH24:MI'), 'x', dow = any(closed));
  end loop;
  return out;
end $fn$;
revoke all on function public.hours_from_text(text) from public;
grant execute on function public.hours_from_text(text) to anon, authenticated;

-- 2) أي كتابة على المحل: البنية الفاضية بتتولّد من النص
create or replace function public.shop_hours_struct_fill()
 returns trigger language plpgsql as $fn$
begin
  if coalesce(jsonb_array_length(coalesce(new.hours_struct, '[]'::jsonb)), 0) = 0 then
    new.hours_struct := public.hours_from_text(new.hours);
  end if;
  return new;
end $fn$;
drop trigger if exists shop_hours_struct_fill on public.shops;
create trigger shop_hours_struct_fill before insert or update of hours on public.shops
  for each row execute function public.shop_hours_struct_fill();

-- 3) الحالة: بنية، وإلا نص، وإلا «مش معروف»
create or replace function public.shop_hours_state(p_slug text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare s shops; v_now timestamp; v_d int; v_row jsonb; v_today jsonb; v_o time; v_c time; v_next text; v_struct jsonb;
begin
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if s.slug is null then return jsonb_build_object('open', false, 'reason', 'missing'); end if;
  if coalesce(s.closed, false) then return jsonb_build_object('open', false, 'reason', 'manual'); end if;
  v_struct := coalesce(s.hours_struct, '[]'::jsonb);
  if jsonb_typeof(v_struct) <> 'array' or jsonb_array_length(v_struct) = 0 then
    v_struct := public.hours_from_text(s.hours);
  end if;
  /* مفيش ساعات مفهومة: مش بنقول فاتح ٢٤ ساعة، بنقول إننا مش عارفين */
  if v_struct is null or jsonb_array_length(v_struct) = 0 then
    return jsonb_build_object('open', true, 'reason', 'unknown');
  end if;

  v_now := (now() at time zone 'Africa/Cairo');
  v_d := extract(dow from v_now)::int;
  select x into v_row from jsonb_array_elements(v_struct) x where coalesce((x->>'d')::int, -1) = v_d limit 1;
  v_today := v_row;

  <<scan>> for i in 0..7 loop
    select x into v_row from jsonb_array_elements(v_struct) x
      where coalesce((x->>'d')::int, -1) = ((v_d + i) % 7) limit 1;
    continue when v_row is null;
    continue when coalesce((v_row->>'x')::boolean, false);
    begin
      v_o := (v_row->>'o')::time; v_c := (v_row->>'c')::time;
    exception when others then continue; end;
    continue when v_o is null or v_c is null or v_o = v_c;
    if i = 0 and v_now::time >= v_o then continue; end if;
    v_next := to_char(((v_now::date + i + v_o) at time zone 'Africa/Cairo'), 'YYYY-MM-DD"T"HH24:MI:SSOF');
    exit scan;
  end loop;

  v_row := v_today;
  if v_row is null then return jsonb_build_object('open', true, 'reason', 'unknown'); end if;
  if coalesce((v_row->>'x')::boolean, false) then
    return jsonb_build_object('open', false, 'reason', 'day_off', 'next_open', v_next);
  end if;
  begin
    v_o := (v_row->>'o')::time; v_c := (v_row->>'c')::time;
  exception when others then
    return jsonb_build_object('open', true, 'reason', 'unknown');
  end;
  if v_o is null or v_c is null or v_o = v_c then return jsonb_build_object('open', true, 'reason', 'unknown'); end if;
  if v_c > v_o then
    if v_now::time >= v_o and v_now::time < v_c then return jsonb_build_object('open', true, 'reason', ''); end if;
    return jsonb_build_object('open', false, 'reason', 'hours', 'next_open', v_next);
  end if;
  if v_now::time >= v_o or v_now::time < v_c then return jsonb_build_object('open', true, 'reason', ''); end if;
  return jsonb_build_object('open', false, 'reason', 'hours', 'next_open', v_next);
end $$;
revoke all on function public.shop_hours_state(text) from public;
grant execute on function public.shop_hours_state(text) to anon, authenticated;

-- 4) نفس المصدر لسؤال «فاتح وقت كذا؟» (الحجز بيستخدمه)
create or replace function public.shop_open_at(p_slug text, p_at timestamptz) returns boolean
language plpgsql security definer set search_path to 'public' as $$
declare s shops; v_loc timestamp; v_d int; v_row jsonb; v_o time; v_c time; v_struct jsonb;
begin
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if s.slug is null then return false; end if;
  if coalesce(s.closed, false) then return false; end if;
  v_struct := coalesce(s.hours_struct, '[]'::jsonb);
  if jsonb_typeof(v_struct) <> 'array' or jsonb_array_length(v_struct) = 0 then
    v_struct := public.hours_from_text(s.hours);
  end if;
  if v_struct is null or jsonb_array_length(v_struct) = 0 then return true; end if;
  v_loc := (p_at at time zone 'Africa/Cairo');
  v_d := extract(dow from v_loc)::int;
  select x into v_row from jsonb_array_elements(v_struct) x where coalesce((x->>'d')::int, -1) = v_d limit 1;
  if v_row is null then return true; end if;
  if coalesce((v_row->>'x')::boolean, false) then return false; end if;
  begin v_o := (v_row->>'o')::time; v_c := (v_row->>'c')::time; exception when others then return true; end;
  if v_o is null or v_c is null or v_o = v_c then return true; end if;
  if v_c > v_o then return v_loc::time >= v_o and v_loc::time < v_c; end if;
  return v_loc::time >= v_o or v_loc::time < v_c;
end $$;
revoke all on function public.shop_open_at(text,timestamptz) from public;
grant execute on function public.shop_open_at(text,timestamptz) to anon, authenticated;

-- 5) تعبئة البنية للمحلات اللي عندها نص مفهوم وبنية فاضية (الديمو وغيره)
update public.shops
   set hours_struct = public.hours_from_text(hours)
 where coalesce(jsonb_array_length(coalesce(hours_struct, '[]'::jsonb)), 0) = 0
   and public.hours_from_text(hours) is not null;

select slug, hours, jsonb_array_length(coalesce(hours_struct,'[]'::jsonb)) as days,
       public.shop_hours_state(slug)->>'reason' as state
from public.shops where template in ('gym','barber','cafe') order by slug limit 12;
