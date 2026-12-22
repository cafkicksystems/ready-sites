# اختبارات القاعدة

كل اختبار هنا بيشتغل على قاعدة مؤقتة محلية (PGlite) ببيانات صناعية، وبيتقفل وبيتمسح في الآخر.
مفيش أي بيانات اعتماد في البيئة، ومفيش مسار تاني للإنتاج.

    node db/tests/partner-money.test.mjs --db pglite:mem:zzqa-run-1
    node db/tests/proof-signature.test.mjs --db pglite:mem:zzqa-run-1
    node db/tests/money-unique.test.mjs --db pglite:mem:zzqa-run-1
    node db/tests/sitemap-paid.test.mjs --db pglite:mem:zzqa-run-1
    node db/tests/payment-guards.test.mjs --db pglite:mem:zzqa-run-1
    node db/tests/proof-handler.test.mjs
    node db/tests/audit-history.test.mjs --db pglite:mem:zzqa-run-1
    node db/tests/money-concurrent.test.mjs --pg pg:local:55440
    node db/tests/target-guard.test.mjs
    node db/tests/env-report.mjs
    node scripts/test-customers.mjs

القاعدة على القرص في مجلد مؤقت بيتطبع سطره «target created» في الأول و«target removed» في الآخر،
في النجاح وفي الفشل، ولو المجلد فضل موجود بعد الشيل العدّاء بيرجع بكود فشل.

الحارس `_target.mjs` بيرفض التشغيل قبل أي اتصال لو مفيش `--db`، أو لو الهدف شكله عنوان حقيقي،
أو لو مش `pglite:mem:<name>`. أي عدّاء جديد لازم يعدي من الحارس ده الأول.

## التزامن الحقيقي

PGlite اتصال واحد، فمش ممكن عليه مطالبين في نفس اللحظة. الاختبار اللي محتاج تزامن
(`money-concurrent.test.mjs`) بيقوم كلاستر PostgreSQL محلي مؤقت على منفذ محلي،
بيدخله من جلسات منفصلة، وبينزّله ويمسح مجلده في الآخر — ونفس سطر «created/removed»
بيتطبع. الحارس `requireLocalPg` بيرفض أي هدف مش `pg:local:<port>` أو شكله عنوان حقيقي.

## البيئة

`env-report.mjs` بيطبع عدد المتغيرات اللي العملية بتورثها وأطوال قيمها بس (مفيش قيمة
بتتطبع)، وبيتأكد إن مفيش قيمة بتشبه نقطة إنتاج أو مفتاح أو سلسلة اتصال، وإن `_target.mjs`
ما بيقراش أي متغير بيئة وما بيستوردش أي عميل قاعدة. الهدف بييجي من `--db` أو `--pg` بس.
