/* /p/<handle> — صفحة العرض العامة، وبتفتح لمحل واحد بس نوعه موقع عرض.
   أي محل بيبيع ملهوش دعوة هنا: صفحته هي /s/<handle>، ولو حد فتح /p/<handle> بتاعه
   بيدخل على 404 حقيقي، مش على نسخة عرض من متجره. */
import {closedShop,unknownShop} from '../closed-shop.js';
const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';
/* رقم واتساب الديمو، نفس اللي في app.js (RS_DEMO_WA) */
const DEMO_WA = '201501015999';
const SEC = {
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'strict-origin-when-cross-origin',
  'strict-transport-security': 'max-age=31536000; includeSubDomains',
  'permissions-policy': 'geolocation=(), microphone=(), camera=(), payment=()',
  'content-security-policy': "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; font-src 'self'; img-src 'self' data: blob: https:; connect-src 'self' https://*.supabase.co; frame-ancestors 'self'; base-uri 'self'; object-src 'none'; form-action 'self'"
};
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

export async function onRequest(context) {
  const { request, env } = context;
  const url = new URL(request.url);
  const handle = url.pathname.replace(/^\/p\/?/, '').split('/')[0].toLowerCase();
  if (!/^[a-z0-9-]{1,40}$/.test(handle)) return unknownShop(SEC);
  let shop;
  try {
    const r = await fetch(SB_URL + '/rest/v1/rpc/shop_public', {
      method: 'POST', headers: { apikey: SB_KEY, 'content-type': 'application/json' },
      body: JSON.stringify({ p_slug: handle })
    });
    if(!r.ok) throw new Error('Shop lookup unavailable');
    shop=(await r.json())?.shop;
  } catch(e){return new Response('الصفحة مش متاحة دلوقتي. جرّب تاني.',{status:503,headers:{...SEC,'content-type':'text/plain; charset=utf-8','cache-control':'no-store'}});}
  if(shop?.retired) return closedShop(shop,SEC);
  if(shop?.template!=='studio') return unknownShop(SEC);

  const assetUrl = new URL('/present.html', url);
  const res = await env.ASSETS.fetch(new Request(assetUrl.toString(), { method: 'GET' }));
  if (!res.ok) return new Response(null,{status:503});
  let html = await res.text();

  const name = String(shop.name || '').trim();
  const tag = String(shop.tagline || '').trim();
  const desc = tag || (name ? 'موقع ' + name : '');
  html = html.replace('<title>موقع</title>', '<title>' + esc(name || 'موقع') + '</title>');
  html = html.replace('<meta name="description" content="">',
    '<meta name="description" content="' + esc(desc) + '">' +
    '<meta property="og:type" content="website">' +
    '<meta property="og:title" content="' + esc(name) + '">' +
    '<meta property="og:site_name" content="' + esc(name) + '">' +
    '<meta property="og:description" content="' + esc(desc) + '">' +
    (shop.hero ? '<meta property="og:image" content="' + esc(shop.hero) + '">' : ''));

  /* الديمو لازم يقول إنه ديمو في كل صفحة، مش في صفحة site.html بس: ده الطريق الوحيد اللي
     بيخدم محلات الاستوديو، وكان بيطلّع صفحة من غير شريط الديمو خالص. */
  const en = shop.lang === 'en';
  if (shop.demo) {
    const strip = en ? 'This is a demo shop like yours \u2014 orders here reach no one'
                     : '\u062f\u0647 \u0646\u0645\u0648\u0630\u062c \u062a\u062c\u0631\u064a\u0628\u064a \u0644\u0645\u062d\u0644 \u0632\u064a\u0643 \u2014 \u0627\u0644\u0637\u0644\u0628\u0627\u062a \u0647\u0646\u0627 \u0645\u0634 \u0628\u062a\u0648\u0635\u0644 \u0644\u062d\u062f';
    const cta = en ? 'Make one for your shop on WhatsApp' : '\u0627\u0639\u0645\u0644 \u0648\u0627\u062d\u062f \u0644\u0645\u062d\u0644\u0643 \u0639\u0644\u0649 \u0648\u0627\u062a\u0633\u0627\u0628';
    const msg = en
      ? 'Hi \u2014 I just opened the ' + name + ' demo (photo studio) and I like this look. I want a site like it for my shop. What is the next step?'
      : '\u0627\u0644\u0633\u0644\u0627\u0645 \u0639\u0644\u064a\u0643\u0645\u060c \u0623\u0646\u0627 \u0641\u0627\u062a\u062d \u0646\u0645\u0648\u0630\u062c ' + name + ' \u2014 \u0627\u0633\u062a\u0648\u062f\u064a\u0648 \u062a\u0635\u0648\u064a\u0631\u060c \u0648\u0639\u062c\u0628\u0646\u064a \u0627\u0644\u0634\u0643\u0644 \u062f\u0647. \u0639\u0627\u064a\u0632 \u0645\u0648\u0642\u0639 \u0632\u064a \u0643\u062f\u0647 \u0644\u0645\u062d\u0644\u064a. \u0625\u064a\u0647 \u0627\u0644\u062e\u0637\u0648\u0629 \u0627\u0644\u0644\u064a \u0628\u0639\u062f\u0647\u0627\u061f';
    const bar = '<div dir="auto" style="background:#d9cbb3;color:#1a1410;font:600 13px/1.6 Cairo,system-ui,sans-serif;'
      + 'padding:.65rem 1rem;display:flex;gap:.8rem;align-items:center;justify-content:center;flex-wrap:wrap">'
      + '<span>' + strip + '</span>'
      + '<a href="https://wa.me/' + DEMO_WA + '?text=' + encodeURIComponent(msg) + '" target="_blank" rel="noopener" '
      + 'style="background:#1a1410;color:#f4efe7;border-radius:999px;padding:.35rem .9rem;text-decoration:none">' + cta + '</a>'
      + '<span id="demoQr" class="demo-qr"></span></div>';
    html = html.replace('<body>', '<body>' + bar);
  }

  return new Response(html, {
    status: 200,
    headers: Object.assign({ 'content-type': 'text/html; charset=utf-8', 'cache-control': 'public, max-age=0, must-revalidate' }, SEC)
  });
}
