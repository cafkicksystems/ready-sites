/* الموقع بيقدّم جذر الريبو كله، فملفات المشروع الداخلية كانت مفتوحة لأي حد:
   /db/*.sql (السكيما والدوال وسياسات الوصول) و/scripts/*.mjs (أدوات البناء والفحص)
   و/package.json و/README.md و/lab/*. دي مش أسرار دخول، لكنها بنية المشروع الداخلية
   ومش جزء من الموقع اللي بيشوفه العميل. الميدلوير بيمنعها بمسار سريع (regex) ويسيب
   كل حاجة تانية تعدي زي ما هي.

   مش بنستخدم _redirects لأن Pages بيدعم فيها 200/3xx بس، ومفيش طريقة تمنع ملف بـ 404 منها. */
const BLOCKED = [
  /^\/db\//i,
  /^\/scripts\//i,
  /^\/lab\//i,
  /^\/package(-lock)?\.json$/i,
  /^\/README\.md$/i,
  /^\/(\.git|\.github|\.dev\.vars)/i,
  /* اللي كان مفتوح فعلاً: المستندات والتجارب والـCI وأدوات مؤقتة وخطة المنتج.
     /lab/ كان مقفول و/labs/ مفتوح — ومن هنا جت دالة قاعدة اتقدمت. أي مجلد جديد
     بيفضل مفتوح لحد ما يتضاف هنا، عشان كده القايمة البيضاء هي التصليح الحقيقي. */
  /^\/docs\//i,
  /^\/labs\//i,
  /^\/ci\//i,
  /^\/file-dashboard\//i,
  /^\/PLAN\.md$/i,
  /^\/\.tmp_[^/]*$/i,
  /* مقصود إنه مش هنا: صفحة الحالة في /st-…/ رابط خاص اتبعت لمازن في الشات،
     وصفحة شغالة بيستخدمها. متضفهاش للمنع من غير ما تتأكد إنها بقت ملك حد تاني. */
];

export async function onRequest(context) {
  const { request, next } = context;
  const path = new URL(request.url).pathname;
  for (const re of BLOCKED) {
    if (re.test(path)) {
      return new Response('Not found', {
        status: 404,
        headers: { 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' }
      });
    }
  }
  return next();
}
