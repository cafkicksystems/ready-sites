-- بيعيد بناء db/live-functions-snapshot.sql من قاعدة البيانات الحقيقية.
-- الطريقة: دالة مؤقتة ترجّع كل التعريفات كنص، تقراها من REST، وبعدها تتشال.
-- (الشبكة مش بتوصل لـ SQL من غير الدالة دي، والـ grid في SQL editor مش بيطلّع 75 كيلو نص.)

create or replace function public.tmp_fn_dump() returns text language sql security definer set search_path to 'public' as $fn$
  select string_agg(pg_get_functiondef(p.oid), chr(10)||chr(10) order by p.proname)
  from pg_proc p where p.pronamespace='public'::regnamespace and p.prokind='f'
$fn$;
grant execute on function public.tmp_fn_dump() to anon, authenticated;

-- بعدها من بره:
--   curl -s -X POST "$SUPABASE_URL/rest/v1/rpc/tmp_fn_dump" \
--     -H "apikey: $ANON_KEY" -H "Authorization: Bearer $ANON_KEY" \
--     -H "Content-Type: application/json" -d '{}' | python3 -c "import sys,json;print(json.load(sys.stdin))" \
--     > db/live-functions-snapshot.sql

-- وبعد ما تخلص، اقفلها:
--   drop function if exists public.tmp_fn_dump();
