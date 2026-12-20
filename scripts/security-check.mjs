/* فحص دفاعي للبوابات الحقيقية على الموقع المنشور. مش بيعمل أي كتابة ولا بيلمس حساب:
   كله طلبات HTTP بتتريق، وكل واحدة متوقع لها نتيجة واحدة بس.

   الاستخدام:
     node scripts/security-check.mjs                    # الوضع الحالي (captcha الـ auth مقفول)
     node scripts/security-check.mjs --expect-captcha   # بعد تفعيله: الدخول لازم يرفض من غير توكن

   السبب: الحماية كانت في الكود بس، ومحدش بيثبت إنها شغالة. الفحص ده بيثبتها أو يفشل. */
const BASE = process.env.RS_BASE || 'https://readysites-eg.pages.dev';
const SB = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';
const expectCaptcha = process.argv.includes('--expect-captcha');

let failed = 0;
const ok = (name, cond, detail) => {
  console.log((cond ? 'PASS ' : 'FAIL ') + name + (detail ? '  — ' + detail : ''));
  if (!cond) failed++;
};

const post = async (url, body, headers = {}) => {
  const r = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: JSON.stringify(body) });
  let j = null; try { j = await r.json(); } catch (e) {}
  return { status: r.status, body: j };
};

/* 1) إنشاء محل: لازم يكون واقف ورا تسجيل دخول، وبعد كده ورا Turnstile */
{
  const r = await post(BASE + '/api/create-shop', { token: '', template: 'shop', name: 'x' });
  ok('create-shop refuses an anonymous caller', r.status === 401 && r.body && r.body.error === 'auth_required', 'HTTP ' + r.status + ' ' + JSON.stringify(r.body));
}
{
  const r = await post(BASE + '/api/create-shop', { token: 'definitely-not-a-turnstile-token', template: 'shop', name: 'x' }, { Authorization: 'Bearer not-a-real-token' });
  ok('create-shop verifies the captcha on the server', r.status === 403 && r.body && r.body.error === 'captcha_failed', 'HTTP ' + r.status + ' ' + JSON.stringify(r.body));
}

/* 2) طبقة الدخول: قبل التفعيل Supabase بيرفض بالبيانات الغلط، وبعد التفعيل لازم يرفض قبلها
      ويقول إن فيه تحقق مطلوب. الاختبار بيتبدّل بالفلاج، فمش بيدّعي حاجة مش شغالة. */
{
  const r = await post(SB + '/auth/v1/token?grant_type=password', { email: 'security-check@example.invalid', password: 'not-a-real-password' }, { apikey: SB_KEY });
  const msg = JSON.stringify(r.body || {});
  if (expectCaptcha) {
    ok('auth sign-in requires a captcha token', /captcha/i.test(msg), 'HTTP ' + r.status + ' ' + msg.slice(0, 160));
  } else {
    ok('auth sign-in is reachable (captcha not enforced yet)', r.status >= 400, 'HTTP ' + r.status + ' ' + msg.slice(0, 120));
  }
}

/* 3) ملفات المشروع الداخلية مش بتتخدم */
for (const p of ['/db/shop-lifecycle.sql', '/scripts/ci.mjs', '/package.json', '/README.md', '/lab/a.html']) {
  const r = await fetch(BASE + p);
  ok('not served: ' + p, r.status === 404, 'HTTP ' + r.status);
}

/* 4) صفحات المحلات بتتخدم للزوار (GET) — ده مش فحص أمني، ده يثبت إن الحجب ما كسرش الموقع */
{
  const r = await fetch(BASE + '/s/demo-tailor');
  ok('a shop page still loads', r.status === 200, 'HTTP ' + r.status);
}

console.log(failed ? ('\n' + failed + ' check(s) failed') : '\nall security checks passed');
process.exit(failed ? 1 : 0);
