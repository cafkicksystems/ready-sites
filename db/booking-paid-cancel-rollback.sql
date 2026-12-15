/* Rollback for db/booking-paid-cancel.sql. */
begin;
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
    paid = case when p_status = 'done' and coalesce(b.status,'') <> 'done' and b.paid is null then true else paid end
   where id = p_id and slug = p_slug;
  if not found then return jsonb_build_object('ok',false,'error','not_found'); end if;
  return jsonb_build_object('ok',true,'id',p_id,'status',p_status);
end $function$
;
drop function if exists public.booking_paid_cancels(text);
drop function if exists public.booking_paid_cancel_done(text, bigint);
alter table public.bookings drop column if exists paid_cancel_done_at;
alter table public.bookings drop column if exists paid_cancel_at;
alter table public.bookings drop column if exists paid_cancel;

commit;
