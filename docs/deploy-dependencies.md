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
| `platform_audit_recent(...)` | آخر الأحداث | `db/platform-subscribe.sql` | `platform_audit` |
| `platform_payment_review(...)` | قبول أو رفض طلب | `db/partner-money-path.sql` (بيعيد تعريفها) | `shop_payments` بحالة `pending`، `shops.sub_*`، `platform_audit` بعمود `display_name` |
| `platform_payment_detail(...)` | «تفاصيل التحويل» | `db/partner-money-path.sql` | `shop_payments.payment_ref`, `payer_phone`, `proof_sha256`, `proof_bytes` |
| `platform_audit_page(...)` | صفحة السجل | `db/partner-money-path.sql` | `platform_audit.display_name` |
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

1. `db/partner-money-path.sql`
2. `db/sitemap-paid-only.sql`
3. `select public.deploy_preflight();` — كل بند لازم يكون `ok` قبل النشر، إلا لو
   اخترت تشغيل الانتهاء من مجدول خارجي بدل `pg_cron`، وساعتها البند ده هو الوحيد
   المسموح يفشل، وبيقول كده في تفاصيله.
