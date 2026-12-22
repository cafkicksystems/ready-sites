# ما تحتاجه شاشات الكونسول في القاعدة

الشاشات في `platform.html` بتنادي إحدى عشرة دالة. الجدول ده بيقول كل واحدة فين
متعرفة، وإيه اللي لازم يكون موجود قبلها في القاعدة اللي هتستقبل الترحيل — عشان
المراجع يشوف الاعتماديات بدل ما يفترضها.

| الدالة | الشاشة اللي بتناديها | الملف اللي بيعرّفها | لازم يكون موجود قبلها |
|---|---|---|---|
| `platform_whoami()` | تسجيل دخول الكونسول | `db/platform-billing.sql` | `platform_admins` (بالبريد)، `auth.jwt()` |
| `platform_shops()` | قايمة المحلات | `db/platform-billing.sql` | `shops` بأعمدة `sub_*`، `platform_admins` |
| `platform_payments(...)` | طلبات الدفع | `db/platform-billing.sql` | `shop_payments`، `platform_admins` |
| `platform_billing_get(...)` | إعدادات الفوترة للمحل | `db/platform-billing.sql` | `shops`، `shop_payments` |
| `billing_set(...)` | تغيير السعر والمدة | `db/platform-billing.sql` | `shops.sub_price`, `sub_period_days`، `platform_audit` |
| `platform_audit_recent(...)` | آخر الأحداث | `db/audit-history.sql` (بيعيد تعريفها) | `platform_audit`, `platform_team` |
| `platform_payment_review(...)` | قبول أو رفض طلب | `db/partner-money-path.sql` (بيعيد تعريفها) | `shop_payments` بحالة `pending`، `shops.sub_*`، `platform_audit` بعمود `display_name` |
| `platform_payment_detail(...)` | «تفاصيل التحويل» | `db/partner-money-path.sql` | `shop_payments.payment_ref`, `payer_phone`, `proof_sha256`, `proof_bytes` |
| `platform_audit_page(...)` | صفحة السجل | `db/audit-history.sql` (بيعيد تعريفها) | `platform_audit.display_name`, `platform_team` |
| `platform_shop_suspend(...)` | وقف محل | `db/partner-money-path.sql` (بيعيد تعريفها) | `shops.sub_suspended_at`, `sub_suspended_note` |
| `platform_shop_restore(...)` | فك الوقف بنوعه | `db/partner-money-path.sql` | `shops.sub_suspended_at`, `sub_expired_at` |

## الاعتماديات اللي الترحيل بيعملها بنفسه

`db/partner-money-path.sql` بيضيف الأعمدة والفهارس والدوال اللي فوق، وكمان:

- `private.secrets` و`private.proof_sig` — مفتاح التوقيع بيتولد جوه القاعدة.
- `shop_paid_ok` — بتقراها صفحة المتجر وخريطة الموقع والداشبورد.
- `payment_upload_gate` و`payment_upload_log` — حد الرفع على السيرفر.
- `deploy_preflight()` — فحص قبل النشر بيسمّي كل بند ناقص.
- `drop function ... shop_payment_create(8 args)` — بتشيل النسخة القديمة بدون توقيع
  لو كانت موجودة في قاعدة قايمة.

## الاعتماديات اللي مش من عندنا

- `pg_cron` — الجدولة `plan-expiry-15m`. الترحيل بيفشل باسم واضح
  (`preflight failed: pg_cron is not installed`) لو مش موجود، مش بيسيبها تتكتشف بعدين.
- `pgcrypto` — `gen_random_bytes` و`hmac`. موجود في Supabase افتراضياً.
- `auth.uid()` و`auth.jwt()` — من Supabase.
- Bucket التخزين `billing` — للصور، وسياساته لازم تسمح للمالك بالرفع والحذف.

## الترتيب

1. `db/partner-money-path.sql` — معاملة واحدة (`begin` … `commit`)، فلو فشل في أي
   نقطة القاعدة تفضل زي ما كانت. متجرّب: نسخة بتفشل قبل الآخر ما بتسيّبش أي أثر.
2. `db/sitemap-paid-only.sql`
3. `db/partner-money-cron.sql` — الجدولة بس. لو `pg_cron` مش موجود بيفشل باسمه.
   لو الانتهاء هيشتغل من مجدول خارجي، الملف ده مايتطبّقش.
4. `db/audit-history.sql` — فريق الشراكة، وأحداث التمديد وتعديل الخطة، وقراءة السجل
   للفريق. بيترحّل بعد partner-money-path.sql لأنه بيعيد تعريف صفحة السجل.
5. `select public.deploy_preflight();` — كل بند لازم يكون `ok` قبل النشر، إلا بند
   `pg_cron` لو اخترت مجدول خارجي.

## الأسرار: فين بيتكتب إيه

- `private.secrets.proof_hmac` — بيتولد جوه القاعدة وقت تطبيق الترحيل، ومحدش بيقراه
  غير دالة التوقيع. مفيش سر بيتكتب في الريبو ولا في ملف.
- `PROOF_SECRET` في بيئة Pages — بيتقرا من القاعدة مرة واحدة وقت النشر ويتحط هناك،
  وهو السر الوحيد اللي بيخرج من القاعدة.
- مفيش أي سر تاني بيحتاجه النشر ده: Turnstile و VAPID و PUSH_SECRET موجودين من قبل
  ومش بيتغيّروا.
