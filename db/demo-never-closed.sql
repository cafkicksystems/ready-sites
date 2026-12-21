CREATE OR REPLACE FUNCTION public.shop_hours_state(p_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s shops; v_now timestamp; v_d int; v_row jsonb; v_today jsonb; v_o time; v_c time; v_next text; v_struct jsonb;
begin
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if s.slug is null then return jsonb_build_object('open', false, 'reason', 'missing'); end if;
  if coalesce(s.closed, false) then return jsonb_build_object('open', false, 'reason', 'manual'); end if;
  /* الديمو مش محل حقيقي، ومفيش ساعات تفتح وتقفل: أول حاجة الزائر بيقراها في صفحة
     بتتباع مش ينفع تكون «المحل قفل دلوقتي». البوابة والطلب بيقروا من هنا، فالتعديل
     في مكان واحد. القفل اليدوي فوقه بيفضل شغال لو المنصة عايزة تقفل ديمو بنفسها. */
  if coalesce(s.is_demo, false) then return jsonb_build_object('open', true, 'reason', 'demo'); end if;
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
end $function$

