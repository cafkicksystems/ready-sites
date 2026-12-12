/* /p/<handle> — صفحة العرض العامة، وبتفتح لمحل واحد بس نوعه موقع عرض.
   أي محل بيبيع ملهوش دعوة هنا: صفحته هي /s/<handle>، ولو حد فتح /p/<handle> بتاعه
   بيدخل على 404 حقيقي، مش على نسخة عرض من متجره. */
import {closedShop,unknownShop} from '../closed-shop.js';
const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';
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
    '<meta property="og:description" content="' + esc(desc) + '">' +
    (shop.hero ? '<meta property="og:image" content="' + esc(shop.hero) + '">' : ''));

  return new Response(html, {
    status: 200,
    headers: Object.assign({ 'content-type': 'text/html; charset=utf-8', 'cache-control': 'public, max-age=0, must-revalidate' }, SEC)
  });
}
