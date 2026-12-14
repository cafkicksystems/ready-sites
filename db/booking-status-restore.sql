-- booking_status: نفس منطق السعة اللي في booking_party_add (سقف = أقل من capacity وعدد الموظفين،
-- والرؤوس بتتحسب بالتداخل الزمني)، وزائد قاعدة الدفع: «تم» بيسجّل مدفوع لو محدش سجّل،
-- وبيسيب اللي صاحب المحل سجّله بنفسه زي ما هو.
create or replace function public.booking_status(p_slug text, p_id bigint, p_status text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare b bookings; s shops; v_set jsonb; v_cap int; v_heads int; v_staffs int;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  if p_status not in ('new','confirmed','done','cancelled','no_show') then
    return jsonb_build_object('ok',false,'error','status');
  end if;
  select * into b from bookings where id = p_id and slug = p_slug;
  if b.id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  /* رجوع حجز ملغي (أو لم يحضر) للسعة بياخد رؤوس تاني: لازم نتأكد إن المكان لسه فاضي،
     لأن حجز تاني ممكن يكون خد السعة في الوقت ده */
  if p_status in ('new','confirmed','done') and coalesce(b.status,'') in ('cancelled','no_show') then
    select * into s from shops where slug = p_slug;
    v_set := booking_defaults(s.template) || coalesce(s.booking,'{}'::jsonb);
    v_cap := greatest(coalesce((v_set->>'capacity')::int,1),1);
    v_staffs := jsonb_array_length(coalesce(v_set->'staff','[]'::jsonb));
    if v_staffs > 0 then v_cap := least(v_cap, v_staffs); end if;
    select coalesce(sum(coalesce(x.party_size,1)),0) into v_heads from bookings x
     where x.slug = p_slug and x.b_date = b.b_date and x.status in ('new','confirmed','done') and x.id <> b.id
       and (x.b_time::time) < (b.b_time::time + (b.dur_min||' minutes')::interval)
       and (x.b_time::time + (x.dur_min||' minutes')::interval) > b.b_time::time;
    if v_heads + coalesce(b.party_size,1) > v_cap then
      return jsonb_build_object('ok',false,'error','full');
    end if;
  end if;
  update bookings set status = p_status,
    paid = case when p_status = 'done' and coalesce(b.status,'') <> 'done' and b.paid is null then true else paid end
   where id = p_id and slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'status',p_status,
    'paid',(select paid from bookings where id = p_id));
end $function$;
grant execute on function public.booking_status(text, bigint, text) to authenticated;
