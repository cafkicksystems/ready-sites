-- حالة المحل حسب ساعاته: مقفول ولا فاتح، وإمتى بيفتح تاني — بتوقيت القاهرة.
-- مفيش ساعات متظبطة = مفيش قيد، والمفتاح اليدوي بيفضل هو الحاكم.
create or replace function public.shop_hours_state(p_slug text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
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
end $$;
revoke all on function public.shop_hours_state(text) from public;
grant execute on function public.shop_hours_state(text) to anon, authenticated;

-- هل الوقت ده جوه ساعات المحل؟ (بيتحسب على يومه هو، بتوقيت القاهرة)
create or replace function public.shop_open_at(p_slug text, p_at timestamptz) returns boolean
language plpgsql security definer set search_path to 'public' as $$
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
end $$;
revoke all on function public.shop_open_at(text,timestamptz) from public;
grant execute on function public.shop_open_at(text,timestamptz) to anon, authenticated;
