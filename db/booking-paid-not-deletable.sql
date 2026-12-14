-- حجز متدفوع مش بيتشال: الحجز ده سجل إن فلوس اتاخدت، فمسحه بيمسح معاه الدليل.
-- الحذف بيرجع error='paid'، والشاشة بتحوّله لإلغاء بيحفظ الصف والدفعة.
create or replace function public.booking_delete(p_slug text, p_id bigint)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_paid boolean;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select paid into v_paid from bookings where id = p_id and slug = p_slug;
  if v_paid is true then
    return jsonb_build_object('ok',false,'error','paid');
  end if;
  delete from bookings where id = p_id and slug = p_slug;
  return jsonb_build_object('ok',true);
end $function$;
