/* جدولة فحص الانتهاء — ملف لوحده لأنها الاعتماد الوحيد اللي مش من عندنا.
   الترحيل الأساسي (partner-money-path.sql) ما بيعتمدهاش، فبيقدر يتطبّق ويتجرّب
   من غير pg_cron. لو النشر محتاج الجدولة، الملف ده بيتطبّق بعده، ولو pg_cron مش
   موجود بيفشل باسمه في نفس اللحظة بدل ما يتكتشف بعد أسبوع.

   مكان الدالة مش ثابت: pg_cron في Supabase بيروح لـpg_catalog، وفي تنصيبات تانية
   بيروح لـschema اسمه cron. النداء غير المؤهّل بيفشل في واحدة منهم — نفس غلطة
   pgcrypto. فالسكيما بتتحدد وقت التشغيل والنداء دايمًا مؤهّل. */
begin;

create or replace function public.cron_schema()
returns text language sql stable as $fn$
  select coalesce((
    select n.nspname
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where p.proname = 'schedule'
       and p.pronargs = 3
       and p.proargtypes::text = '25 25 25'   /* (text, text, text) */
       and n.nspname not in ('information_schema')
     order by (n.nspname = 'cron') desc, (n.nspname = 'pg_catalog') desc
     limit 1), '');
$fn$;
revoke all on function public.cron_schema() from public, anon, authenticated;

create or replace function public.cron_schedule(p_name text, p_spec text, p_cmd text)
returns bigint language plpgsql as $fn$
declare v_schema text := public.cron_schema(); v_id bigint;
begin
  if v_schema = '' then
    raise exception 'preflight failed: pg_cron is not installed in this database, so the expiry job cannot be scheduled. Install the extension, or run public.platform_apply_expiry() from an external scheduler and skip this file.'
      using errcode = 'feature_not_supported';
  end if;
  execute format('select %I.schedule($1, $2, $3)', v_schema) using p_name, p_spec, p_cmd into v_id;
  return v_id;
end $fn$;
revoke all on function public.cron_schedule(text,text,text) from public, anon, authenticated;

select public.cron_schedule('plan-expiry-15m', '*/15 * * * *', 'select public.platform_apply_expiry()');

commit;
