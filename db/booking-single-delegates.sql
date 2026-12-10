-- الحجز بخدمة واحدة بقى يمشي على نفس قواعد الحجز بأكتر من خدمة، والمحل المقفول ما يستقبلش حجوزات
-- additive: مفيش صفوف بتتغير. الدالة الواحدة بتتكتب من جديد عشان تنادي التانية،
-- والتانية بتاخد سطر واحد بس: لو المحل مقفول، ترفض بـ 'closed'.
do $do$
declare d text;
begin
  select pg_get_functiondef(p.oid) into d
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'booking_create_multi' and n.nspname = 'public';
  if d is null then raise exception 'booking_create_multi not found'; end if;
  if d not like '%v_closed%' then
    if d not like '%v_sfrom text; v_sto text; v_hor int;%' then
      raise exception 'booking_create_multi declare pattern not found';
    end if;
    d := replace(d, 'v_sfrom text; v_sto text; v_hor int;', 'v_sfrom text; v_sto text; v_hor int; v_closed boolean;');
    if d not like '%select booking_defaults(s.template) || coalesce(s.booking,''{}''::jsonb) into v_set from shops s where s.slug = p_slug;%' then
      raise exception 'booking_create_multi settings select not found';
    end if;
    d := replace(d,
      'select booking_defaults(s.template) || coalesce(s.booking,''{}''::jsonb) into v_set from shops s where s.slug = p_slug;',
      'select booking_defaults(s.template) || coalesce(s.booking,''{}''::jsonb), coalesce(s.closed,false) into v_set, v_closed from shops s where s.slug = p_slug;' || chr(10) ||
      '  if coalesce(v_closed,false) then return jsonb_build_object(''ok'',false,''error'',''closed''); end if;');
    if d not like '%if coalesce(v_closed,false)%' then raise exception 'closed patch failed'; end if;
    execute d;
  end if;
end $do$;

create or replace function public.booking_create(p_slug text, p_service bigint, p_date date, p_time text, p_staff text, p_customer text, p_phone text, p_notes text)
returns jsonb language sql security definer set search_path to 'public' as $function$
  /* مسار واحد للقواعد: خدمة واحدة = قايمة فيها خدمة واحدة */
  select public.booking_create_multi(p_slug, jsonb_build_array(jsonb_build_object('id', p_service)), p_date, p_time, p_staff, p_customer, p_phone, p_notes);
$function$;
