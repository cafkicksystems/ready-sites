-- نوع الموقع للقراءة العامة (2026-12-12): shop_public بيرجّع بيانات المحل اللي بيبيع،
-- ومش بيحمل site_type. عشان /p/<handle> يعرف يفتح ولا 404 من غير ما نلمس shop_public،
-- دالة صغيرة additive بترجّع النوع لو المحل موجود.
create or replace function public.shop_site_kind(p_slug text)
returns text language sql stable security definer set search_path to 'public' as $f$
  select coalesce(site_type, 'shop') from shops where slug = p_slug or handle = p_slug limit 1
$f$;
grant execute on function public.shop_site_kind(text) to anon, authenticated;
