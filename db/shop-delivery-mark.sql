-- صاحب المحل بس هو اللي بيقفل الملء التلقائي لأرقام التوصيل
create or replace function public.shop_delivery_mark(p_slug text) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  update shops set delivery_set = true
   where slug = p_slug and owner_user = v_uid;
  if not found then return jsonb_build_object('ok',false,'error','owner'); end if;
  return jsonb_build_object('ok',true);
end $$;
revoke all on function public.shop_delivery_mark(text) from public;
grant execute on function public.shop_delivery_mark(text) to authenticated;
