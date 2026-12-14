-- حالة المحل حسب ساعاته: مقفول ولا فاتح، وإمتى بيفتح تاني — بتوقيت القاهرة.
-- مفيش ساعات متظبطة = مفيش قيد (زي النهاردة بالظبط)، والمفتاح اليدوي بيفضل هو الحاكم.
create or replace function public.shop_hours_state(p_slug text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare s shops; v_now timestamp; v_d int; v_row jsonb; v_o time; v_c time;
begin
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if s.slug is null then return jsonb_build_object('open', false, 'reason', 'missing'); end if;
  if coalesce(s.closed, false) then return jsonb_build_object('open', false, 'reason', 'manual'); end if;
  if not jsonb_typeof(coalesce(s.hours_struct, '[]'::jsonb)) = 'array' then return jsonb_build_object('open', true, 'reason', ''); end if;
  if jsonb_array_length(coalesce(s.hours_struct, '[]'::jsonb)) = 0 then return jsonb_build_object('open', true, 'reason', ''); end if;

  v_now := (now() at time zone 'Africa/Cairo');
  v_d := extract(dow from v_now)::int;
  select x into v_row from jsonb_array_elements(s.hours_struct) x where coalesce((x->>'d')::int, -1) = v_d limit 1;
  if v_row is null then return jsonb_build_object('open', true, 'reason', ''); end if;
  if coalesce((v_row->>'x')::boolean, false) then
    return jsonb_build_object('open', false, 'reason', 'day_off');
  end if;
  begin
    v_o := (v_row->>'o')::time; v_c := (v_row->>'c')::time;
  exception when others then
    return jsonb_build_object('open', true, 'reason', '');
  end;
  if v_o = v_c then return jsonb_build_object('open', true, 'reason', ''); end if;
  if v_c > v_o then
    if v_now::time >= v_o and v_now::time < v_c then return jsonb_build_object('open', true, 'reason', ''); end if;
    return jsonb_build_object('open', false, 'reason', 'hours', 'next_open', to_char(v_now::date + v_o, 'YYYY-MM-DD"T"HH24:MI'));
  end if;
  -- ساعات بتعدي نص الليل: من o لحد c تاني يوم
  if v_now::time >= v_o then return jsonb_build_object('open', true, 'reason', ''); end if;
  if v_now::time < v_c then return jsonb_build_object('open', true, 'reason', ''); end if;
  return jsonb_build_object('open', false, 'reason', 'hours', 'next_open', to_char(v_now::date + v_o, 'YYYY-MM-DD"T"HH24:MI'));
end $$;
revoke all on function public.shop_hours_state(text) from public;
grant execute on function public.shop_hours_state(text) to anon, authenticated;
