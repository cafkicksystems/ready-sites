# منصة القوالب: الخطة
## الستاك (كله مجاني)
- الاستضافة: GitHub Pages او Cloudflare Pages (ملفات ثابتة HTML/JS، بدون سيرفر)
- الداتا: Supabase (باقة مجانية) او Firebase، جدول sites (id, template, ownerKey, data json) وجدول orders
- كل عميل = صف في جدول sites، مش مشروع جديد
- الدفع: يدوي في الاول (فودافون كاش/انستا باي)، بدون بوابة دفع
## الفكرة
- قالب واحد لكل مجال (حلاق، كافيه/مطعم، سوبر ماركت) = صفحة site.html بتقرا بيانات العميل من الداتا وتتلون وتتعرض
- الداشبورد (dashboard.html) نفس الصفحة لكل المجالات، بتعدل نفس الداتا، ولينكها فيه مفتاح سري للاونر
- لينك الموقع: site.html?site=ID  |  لينك الداشبورد: dashboard.html?site=ID&key=KEY
- الدومين الخاص بالعميل مدفوع، فاول مرحلة بنستخدم لينك فرعي مجاني
## النموذج الحالي
- 3 قوالب (حلاق، كافيه، سوبر ماركت) بنفس الكود، حجز/طلب، داشبورد تعديل بيانات وأصناف وعرض الطلبات
- الداتا على Supabase، وصاحب المحل بيدخل بحساب (ايميل وباسورد) مش بلينك
## الخطوات الجاية
1. تجربة النموذج (افتح index.html)
2. ربط Supabase (محتاج حساب مجاني، هنسألك قبل)
3. حماية المفتاح بشكل اقوى (تسجيل دخول) بدل المفتاح في اللينك
4. صور ولوجو، اعدادات اللغة، قوالب اكتر
5. نشر على GitHub Pages (بعد موافقتك)
6. صفحة اختيار القالب عامة وتسجيل العميل

## Growth tools — slice 1 (next): delivery fee, minimum order, open/closed
Decided shape (build on a branch, test on a preview, merge only after a real run):
- DB: `alter table shops add column delivery_fee numeric default 0, min_order numeric default 0, closed boolean default false;`
  - `shop_public` returns the three new fields (backward compatible: extra keys only).
  - `order_create`: reject when `closed` is true (return `{"ok":false,"error":"closed"}` style, or null + reason),
    reject when the priced subtotal is below `min_order`, and store `delivery_fee` + `total` = subtotal + fee when the order is delivery (pickup pays no fee).
  - Keep `orders.total` meaning "what the customer pays"; add `orders.fee numeric default 0` so reports stay honest.
- site.html: show the fee and the minimum in the cart, block checkout under the minimum with an Arabic line
  ("الحد الأدنى للطلب ٥٠ ج.م — ناقصك ٢٠"), add the fee row in the order summary, and show a closed banner
  with the hours when `closed` is true (ordering disabled).
- dashboard.html: in بيانات المحل add رسوم التوصيل + الحد الأدنى (numbers, saved with the rest), and a
  "مقفول مؤقتًا" switch in the header area so the owner can stop orders instantly; paint the state on the shop.
- Track page shows the fee line too.
- Test plan: order under the minimum (refused), order at/over with delivery (fee added), pickup (no fee),
  closed shop (refused), and the dashboard switch flipping live on the site.
