/* فحص أخطاء الصفحات: بيفتح الصفحات الحقيقية في كروم حقيقي، بشبكة مستبدلة،
   وبيفشل لو أي صفحة رمت استثناء مش متلقط.
   السبب: خطأ زي isCollected مش بيبان في قراءة الكود ولا في اختبار القاعدة — بيبان
   لما الصفحة تفتح. الفحص ده بيمسك نفس النوع تاني.
   التشغيل: node scripts/page-errors.mjs [--chrome /path/to/chrome] */
import http from 'node:http';
import { readFileSync, existsSync } from 'node:fs';
import { extname } from 'node:path';

const REPO = new URL('..', import.meta.url).pathname;
const CHROME = process.argv.includes('--chrome') ? process.argv[process.argv.indexOf('--chrome') + 1] : '/usr/bin/google-chrome';
const MIME = { '.html':'text/html; charset=utf-8', '.js':'text/javascript; charset=utf-8', '.css':'text/css', '.json':'application/json', '.svg':'image/svg+xml', '.png':'image/png' };

const SHOP = { slug:'zzqa-smoke', handle:'zzqa-smoke', name:'محل الفحص', tagline:'وصف', kind:'shop', template:'shop',
  lang:'ar', currency:'ج.م', phone:'01012345678', address:'شارع الفحص', hero:'', theme:{}, products:[], reviews:[] };

const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://127.0.0.1');
  if (url.pathname.startsWith('/rest/v1/rpc/')) {
    const fn = url.pathname.split('/rpc/')[1];
    const body = fn === 'shop_public' ? { shop: SHOP, products: [] }
      : fn === 'shop_admin' ? { shop: SHOP, products: [], orders: [] }
      : fn === 'shop_paid_ok' ? true
      : fn === 'shop_preview_key' ? 'k'
      : fn === 'shop_site_kind' ? 'shop'
      : fn === 'shop_pay' ? {}
      : fn === 'shop_pay_queue' ? []
      : fn === 'delivery_defaults' ? {}
      : null;
    res.writeHead(200, {'content-type':'application/json','access-control-allow-origin':'*'});
    return res.end(JSON.stringify(body));
  }
  const p = url.pathname === '/' ? '/index.html' : url.pathname;
  try {
    let data = readFileSync(REPO + p.slice(1));
    if (p === '/app.js') data = Buffer.from(String(data).split('https://qsowtwpnpgbvfhdpeeox.supabase.co').join('http://127.0.0.1:' + port + '').split('sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P').join('dev-anon'));
    res.writeHead(200, {'content-type': MIME[extname(p)] || 'application/octet-stream'});
    res.end(data);
  } catch (e) { res.writeHead(404); res.end('not found'); }
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const port = server.address().port;

if (!existsSync(CHROME)) { console.log('page errors: skipped, no chrome at ' + CHROME); server.close(); process.exit(0); }
const { default: puppeteer } = await import('puppeteer-core');
const browser = await puppeteer.launch({ executablePath: CHROME, args: ['--no-sandbox', '--disable-gpu'], headless: 'new' });
/* الصفحات اللي بنفحصها. site.html بيتأكد إن اسم المحل ظهر فعلًا، مش بس إن الصفحة فتحت.
   Turnstile بيترمي في التشغيل المحلي (مفتاح مش مسجل للنطاق المحلي) فبيتستثنى كضجيج
   بيئة، وأي خطأ تاني بيفشل. */
const pages = [
  ['/site.html?site=zzqa-smoke', 'محل الفحص'],
  ['/track.html', null],
  ['/start.html', null],
  /* داشبورد المحل: بيدخل بجلسة مزروعة، وبيتأكد إن بطاقة التجهيز ظهرت — البطاقة دي
     بتترسم آخر السلسلة، فأي استثناء قبلها (زي isCollected) بيسيبها فاضية. */
  ['/dashboard.html?site=zzqa-smoke', 'جهّز محلك', true]
];
const NOISE = /Turnstile/i;
let failed = 0;
for (const [path, sel, session] of pages) {
  const page = await browser.newPage();
  if (session) await page.evaluateOnNewDocument(() => {
    localStorage.setItem('rs_session_v1', JSON.stringify({ access_token: 'devtoken:zzqa-smoke@example.invalid', refresh_token: 'x', expires_at: Math.floor(Date.now()/1000)+3600, email: 'zzqa-smoke@example.invalid' }));
  });
  const errs = [];
  page.on('pageerror', e => { const m = String(e.message || e).slice(0, 200); if (!NOISE.test(m)) errs.push(m); });
  try {
    await page.goto(`http://127.0.0.1:${port}${path}`, { waitUntil: 'networkidle2', timeout: 45000 });
    await new Promise(r => setTimeout(r, 2500));
    if (sel) {
      const txt = await page.evaluate(() => document.body.innerText || '');
      if (!txt.includes(sel)) errs.push('the page never showed «' + sel + '»');
    }
  } catch (e) { errs.push('navigation: ' + String(e.message).slice(0, 120)); }
  await page.close();
  if (errs.length) { failed++; console.log('FAIL ' + path + ' :: ' + errs.join(' | ')); }
  else console.log('ok   ' + path);
}
await browser.close();
server.close();
console.log(failed ? 'page errors: ' + failed + ' page(s) failed' : 'page errors: every page opened with no uncaught error');
process.exit(failed ? 1 : 0);
