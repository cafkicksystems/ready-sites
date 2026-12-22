/* جدولة فحص الانتهاء — ملف لوحده لأنها الاعتماد الوحيد اللي مش من عندنا.
   الترحيل الأساسي (partner-money-path.sql) ما بيعتمدهاش، فبيقدر يتطبّق ويتجرّب
   من غير pg_cron. لو النشر محتاج الجدولة، الملف ده بيتطبّق بعده، ولو pg_cron مش
   موجود بيفشل باسمه في نفس اللحظة بدل ما يتكتشف بعد أسبوع. */
begin;

do $preflight$
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise exception 'preflight failed: pg_cron is not installed in this database, so the expiry job cannot be scheduled. Install the extension, or run public.platform_apply_expiry() from an external scheduler and skip this file.'
      using errcode = 'feature_not_supported';
  end if;
  perform cron.schedule('plan-expiry-15m', '*/15 * * * *', $$select public.platform_apply_expiry()$$);
end $preflight$;

commit;
