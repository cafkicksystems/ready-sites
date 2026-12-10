-- طلب فيه صنف مش بتاع المحل، أو كمية مش صالحة: بدل ما الدالة ترجع null من غير سبب،
-- بترجع خطأ واضح ومكتوب فيه رقم الصنف. الأصناف والكميات السليمة زي ما هي بالظبط.

create or replace function public.order_create(
  p_slug text, p_customer text, p_phone text, p_address text, p_notes text, p_items jsonb,
  p_pickup boolean, p_area text, p_when timestamptz, p_coupon text, p_pay_method text, p_mode text, p_table text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare v_slug text; v_bad text;
begin
  if not public.order_gate_open(p_slug) then
    return jsonb_build_object('ok', false, 'error', 'gate');
  end if;

  select s.slug into v_slug from shops s where s.slug = p_slug or s.handle = p_slug limit 1;

  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) = 0 then
    return jsonb_build_object('ok', false, 'error', 'empty');
  end if;

  if jsonb_typeof(p_items) = 'array' then
    /* أي صنف في الطلب لازم يكون من أصناف المحل نفسه */
    select coalesce(i.value->>'id', '') into v_bad
    from jsonb_array_elements(p_items) as i(value)
    where coalesce(i.value->>'id', '') !~ '^[0-9]+$'
       or not exists (
            select 1 from products p
            where p.slug = v_slug and p.id = (i.value->>'id')::bigint)
    limit 1;
    if v_bad is not null then
      return jsonb_build_object('ok', false, 'error', 'item', 'item', v_bad);
    end if;

    /* والكمية لازم تكون عدد صحيح واحد أو أكتر: صفر أو سالب أو ناقصة = طلب مالوش معنى */
    select coalesce(i.value->>'id', '') into v_bad
    from jsonb_array_elements(p_items) as i(value)
    where coalesce(i.value->>'qty', '') !~ '^[0-9]+$'
       or (i.value->>'qty')::bigint < 1
    limit 1;
    if v_bad is not null then
      return jsonb_build_object('ok', false, 'error', 'qty', 'item', v_bad);
    end if;

    /* سقف ثابت 99 للصنف الواحد: طلب فيه 9,999 ساندوتش مش طلب، ده إصبع زلّ */
    select coalesce(i.value->>'id', '') into v_bad
    from jsonb_array_elements(p_items) as i(value)
    where (i.value->>'qty')::bigint > 99
    limit 1;
    if v_bad is not null then
      return jsonb_build_object('ok', false, 'error', 'qty_max', 'item', v_bad, 'max', 99);
    end if;
  end if;

  return public.order_create_ungated(p_slug, p_customer, p_phone, p_address, p_notes, p_items,
                                     p_pickup, p_area, p_when, p_coupon, p_pay_method, p_mode, p_table);
end $$;
