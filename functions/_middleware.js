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
  /^\/(\.git|\.github|\.dev\.vars)/i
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
