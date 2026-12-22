/* مسار /s/<handle> نفسه، مش الدالة بس: اللي بيوصل للزائر وللمحرك.
   الاختبار بيشغّل ملف المسار الحقيقي (functions/s/[[path]].js) بنداء شبكة مستبدل،
   وبيتأكد إن المحل اللي البوابة بترفضه بيرجع نفس الرفض لأي حد بيسأل:
   404، نفس الكلام، ومن غير اسم ولا وصف ولا صورة مشاركة. والمحل اللي مسموح
   بيرجع صفحة كاملة بعنوانه — للزائر وللمحرك نفس المستند، مش راس HTML لوحده. */
import assert from 'node:assert/strict';

/* site.html الحقيقي فيه <title></title> فاضي، والمسار بيحط الهيد مكانه بالظبط.
   النسخة اللي هنا بنفس الشكل، عشان الاختبار يقيس الاستبدال مش يستبدل حاجة تانية. */
const SITE_HTML = '<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><title></title></head><body><div id="site-shell">SITE</div></body></html>';
const route = (await import(new URL('../../functions/s/[[path]].js', import.meta.url))).onRequestGet;

const SHOP = (o = {}) => Object.assign({
  slug: 'zzqa-route', handle: 'zzqa-route', name: 'محل الاختبار', tagline: 'وصف', kind: 'shop',
  template: 'shop', lang: 'ar', currency: 'ج.م', phone: '01012345678', address: 'شارع الاختبار',
  hero: 'https://example.invalid/hero.jpg', retired: false, claimed: true, demo: false, menu_only: false
}, o);

/* استبدال الشبكة: shop_public بيرجّع المحل، وshop_paid_ok بيرجّع حكم البوابة */
function wire(shop, paidOk) {
  globalThis.fetch = async (url) => {
    const u = String(url);
    const body = u.includes('shop_public') ? { shop, products: [] }
      : u.includes('shop_paid_ok') ? paidOk
      : u.includes('shop_preview_ok') ? false
      : null;
    return new Response(JSON.stringify(body), { status: 200, headers: { 'content-type': 'application/json' } });
  };
}
const call = (handle, ua = 'Mozilla/5.0 (iPhone)') => route({
  params: { path: [handle] },
  request: new Request('https://readysites-eg.pages.dev/s/' + handle, { headers: { 'user-agent': ua } }),
  env: { ASSETS: { fetch: async () => new Response(SITE_HTML, { status: 200, headers: { 'content-type': 'text/html' } }) } }
});

/* (١) محل مش مدفوع: نفس رفض الغريب، ومن غير أي حاجة عنه */
for (const [label, shop] of [
  ['unpaid', SHOP()],
  ['suspended', SHOP({ sub_suspended: true })],
  ['expired', SHOP({ sub_expired: true })]
]) {
  wire(shop, false);
  for (const ua of ['Mozilla/5.0 (iPhone)', 'WhatsApp/2.23', 'facebookexternalhit/1.1']) {
    const r = await call(shop.handle, ua);
    const body = await r.text();
    assert.equal(r.status, 404, label + ' is refused for ' + ua.split('/')[0]);
    assert.ok(!body.includes(shop.name), label + ': the shop name must not appear for ' + ua.split('/')[0]);
    assert.ok(!body.includes('og:title'), label + ': no share card for ' + ua.split('/')[0]);
    assert.ok(!body.includes(shop.tagline), label + ': no description for ' + ua.split('/')[0]);
    assert.equal(r.headers.get('x-robots-tag'), 'noindex', label + ': noindex');
  }
}
console.log('unpaid, suspended and expired: 404 with no name, no description and no share card, for a browser and for three crawlers');

/* (٢) محل مدفوع في مدته: صفحة كاملة بعنوانه للزائر وللمحرك */
wire(SHOP(), true);
const human = await call('zzqa-route', 'Mozilla/5.0 (iPhone)');
const humanBody = await human.text();
assert.equal(human.status, 200, 'a paid shop is served');
assert.ok(humanBody.includes(SITE_HTML.includes('site-shell') ? 'site-shell' : 'SITE'), 'the real page body is there, not just a head');
assert.ok(humanBody.includes('محل الاختبار'), 'the shop name is in the head');
assert.ok(humanBody.includes('og:title'), 'the share card is there');
const bot = await call('zzqa-route', 'WhatsApp/2.23');
const botBody = await bot.text();
assert.equal(bot.status, 200, 'the crawler gets the same page');
assert.equal(botBody.length, humanBody.length, 'browser and crawler get the same document');
console.log('a paid shop: 200, full page with its title and share card, identical document for browser and crawler');

/* (٣) الديمو: إعفاءه زي ما هو */
wire(SHOP({ handle: 'demo-x', demo: true }), true);
const demo = await call('demo-x');
assert.equal(demo.status, 200, 'a demo is still served');

/* (٤) محل متقفل نهائي: صفحة «اللينك مش موجود» زي قبل كده */
wire(SHOP({ retired: true }), true);
const gone = await call('zzqa-route');
assert.equal(gone.status, 404, 'a retired shop is a 404');

console.log('Shop route: publishing is decided by shop_paid_ok, and the refusal carries nothing about the shop.');
