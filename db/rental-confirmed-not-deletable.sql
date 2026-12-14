-- وحدة متأجرة (confirmed) مش بتتشال: مسح الصف بيمسح كود العميل في rental_track
-- وبيرجّع التواريخ متاحة من غير ما حد يعرف. الإلغاء بيفضل، والحذف للجديد والملغي.
-- الدالة كانت بترجع boolean؛ بترجع jsonb عشان الشاشة تعرف الفرق بين «اتحذف» و«مرفوض».
drop function if exists public.rental_delete(text, bigint);
create function public.rental_delete(p_slug text, p_id bigint)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_status text;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then
    return jsonb_build_object('ok',false,'error','auth');
  end if;
  select status into v_status from rental_bookings where id = p_id and slug = p_slug;
  if v_status = 'confirmed' then
    return jsonb_build_object('ok',false,'error','confirmed');
  end if;
  delete from rental_bookings where id = p_id and slug = p_slug;
  return jsonb_build_object('ok',true);
end $function$;
grant execute on function public.rental_delete(text, bigint) to authenticated;
