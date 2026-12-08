-- حذف المحل كان بيسيب ملفاته في الـ buckets: صور المحل تحت shop-images/<slug>/
-- وإيصالات الدفع تحت receipts/<كود الطلب>/. سياسات الحذف موجودة وبتمنع أي حد غير
-- صاحب المحل، بس الصلاحية دي بتختفي مع صف المحل نفسه، فالمسح لازم يحصل قبل الحذف.
-- الدالة دي بترجّع أكواد طلبات المحل (الحالية والمؤرشفة) عشان الواجهة تعرف
-- تلاقي إيصالاتها وتمسحها قبل shop_delete. قراءة بس، ولصاحب المحل وحده.

create or replace function public.shop_files(p_slug text)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare v_ok boolean; v_codes text[];
begin
  if auth.uid() is null then return jsonb_build_object('codes', '[]'::jsonb); end if;
  select exists(select 1 from shops where slug = p_slug and owner_user = auth.uid()) into v_ok;
  if not v_ok then return jsonb_build_object('codes', '[]'::jsonb); end if;
  select coalesce(array_agg(distinct code), '{}') into v_codes from (
    select code from orders where slug = p_slug and code is not null
    union
    select code from orders_archive where (slug = p_slug or shop_slug = p_slug) and code is not null
  ) x;
  return jsonb_build_object('codes', to_jsonb(v_codes));
end $function$;
