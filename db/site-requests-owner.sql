-- طلبات مواقع العرض لصاحب المحل (2026-12-12): قراءة وتغيير حالة، ومفيش وصول لغير صاحبه.
create or replace function public.site_requests_list()
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_slug text;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  select slug into v_slug from shops where owner_user = auth.uid() order by created_at desc limit 1;
  if v_slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  return jsonb_build_object('ok', true, 'requests', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', r.id, 'kind', r.kind, 'name', r.name, 'phone', r.phone,
      'service', r.service, 'preferred', r.preferred, 'message', r.message,
      'status', r.status, 'created_at', r.created_at) order by r.created_at desc)
    from site_requests r where r.shop_slug = v_slug), '[]'::jsonb));
end $f$;
grant execute on function public.site_requests_list() to authenticated;

create or replace function public.site_request_set(p_id uuid, p_status text)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_slug text;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  if p_status is null or p_status not in ('new','seen','done') then
    return jsonb_build_object('ok', false, 'error', 'status');
  end if;
  select slug into v_slug from shops where owner_user = auth.uid() order by created_at desc limit 1;
  if v_slug is null then return jsonb_build_object('ok', false, 'error', 'auth'); end if;
  update site_requests set status = p_status where id = p_id and shop_slug = v_slug;
  if not found then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  return jsonb_build_object('ok', true, 'status', p_status);
end $f$;
grant execute on function public.site_request_set(uuid, text) to authenticated;
