/* /p/<handle> — صفحة العرض العامة، وبتفتح لمحل واحد بس نوعه موقع عرض.
   أي محل بيبيع ملهوش دعوة هنا: صفحته هي /s/<handle>، ولو حد فتح /p/<handle> بتاعه
   بيدخل على 404 حقيقي، مش على نسخة عرض من متجره. */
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

function notFound() {
  const html = `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>الصفحة مش موجودة — ريدي سايتس</title>
<link rel="stylesheet" href="/fonts.css?v=3">
<style>body{margin:0;background:#12100e;color:#f4efe7;font-family:'Cairo',system-ui,sans-serif;
display:grid;place-items:center;min-height:100vh;text-align:center;padding:2rem}
h1{font-weight:400;font-size:1.6rem;margin:0 0 .6rem}p{color:#a89f92;margin:0 0 1.4rem}
a{color:#d9cbb3}</style></head><body><div><h1>الصفحة مش موجودة</h1>
<p>الرابط ده مش بتاع موقع عرض شغّال.</p><a href="/">ريدي سايتس</a></div></body></html>`;
  return new Response(html, { status: 404, headers: Object.assign({ 'content-type': 'text/html; charset=utf-8' }, SEC) });
}

export async function onRequest(context) {
  const { request, env } = context;
  const url = new URL(request.url);
  const handle = decodeURIComponent(url.pathname.replace(/^\/p\/?/, '').split('/')[0] || '').trim();
  if (!handle) return notFound();

  /* النوع من دالة صغيرة مستقلة: shop_public بترجّع بيانات المحل اللي بيبيع ومش بتحمل site_type */
  let kind = null, shop = null;
  try {
    const r = await fetch(SB_URL + '/rest/v1/rpc/shop_site_kind', {
      method: 'POST',
      headers: { apikey: SB_KEY, 'content-type': 'application/json' },
      body: JSON.stringify({ p_slug: handle })
    });
    if (r.ok) kind = await r.json();
  } catch (e) { kind = null; }
  if (String(kind || '') !== 'present') return notFound();

  try {
    const r2 = await fetch(SB_URL + '/rest/v1/rpc/shop_public', {
      method: 'POST',
      headers: { apikey: SB_KEY, 'content-type': 'application/json' },
      body: JSON.stringify({ p_slug: handle })
    });
    if (r2.ok) { const d = await r2.json(); shop = (d && d.shop) || null; }
  } catch (e) { shop = null; }
  if (!shop) return notFound();

  const assetUrl = new URL('/present.html', url);
  const res = await env.ASSETS.fetch(new Request(assetUrl.toString(), { method: 'GET' }));
  if (!res.ok) return notFound();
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
