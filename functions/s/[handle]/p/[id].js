/* /s/<handle>/p/<id> — one product, with its own head so a long-tail search or a shared
   link lands on the product itself instead of the shop front. The shop page underneath
   is the same SPA; it opens this product when it sees window.__RS_P. */
const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';

const KIND = {
  barber: 'حلاق / صالون', cafe: 'كافيه / مطعم', shop: 'سوبر ماركت', bakery: 'حلويات ومخبوزات',
  beauty: 'مركز تجميل', dental: 'عيادة أسنان', carwash: 'مغسلة سيارات', elec: 'إلكترونيات',
  clothes: 'متجر ملابس', pharmacy: 'صيدلية', flowers: 'ورد وهدايا', gym: 'جيم ولياقة',
  rental: 'وحدات للإيجار', restaurant: 'مطعم'
};
const SEC = {
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'strict-origin-when-cross-origin',
  'strict-transport-security': 'max-age=31536000; includeSubDomains',
  'permissions-policy': 'geolocation=(), microphone=(), camera=(), payment=()',
  'content-security-policy': "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; font-src 'self'; img-src 'self' data: blob: https:; connect-src 'self' https://*.supabase.co; frame-ancestors 'self'; base-uri 'self'; object-src 'none'; form-action 'self'"
};
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

async function shopData(handle) {
  try {
    const r = await fetch(SB_URL + '/rest/v1/rpc/shop_public', {
      method: 'POST',
      headers: { apikey: SB_KEY, Authorization: 'Bearer ' + SB_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_slug: handle })
    });
    if (!r.ok) return null;
    const j = await r.json();
    return j && j.shop ? j : null;
  } catch (e) { return null; }
}

const notFound = () => '<title>المنتج مش موجود | ريدِي سايتس</title>\n' +
  '<meta name="robots" content="noindex">\n' +
  '<meta name="description" content="المنتج ده مش موجود. شوف باقي منتجات المحل.">';

export async function onRequestGet(ctx) {
  const { params, request, env } = ctx;
  const handle = String((params && params.handle) || '').toLowerCase();
  const pid = String((params && params.id) || '');
  const origin = new URL(request.url).origin;
  const data = /^[a-z0-9-]{1,40}$/.test(handle) ? await shopData(handle) : null;
  const products = (data && data.products) || [];
  const p = data ? products.find(x => x && String(x.id) === pid) : null;
  const asset = await env.ASSETS.fetch(new URL('/site.html', request.url));
  let html = await asset.text();

  if (!p) {
    html = html.replace('<title>متجر</title>', notFound());
    return new Response(html, {
      status: 404,
      headers: Object.assign({ 'content-type': 'text/html; charset=utf-8', 'cache-control': 'public, max-age=0, s-maxage=60', 'x-robots-tag': 'noindex' }, SEC)
    });
  }

  const s = data.shop, cur = String(s.currency || 'ج.م');
  const shopUrl = origin + '/s/' + handle;
  const url = shopUrl + '/p/' + encodeURIComponent(pid);
  const price = Number(p.price) || 0;
  const kind = KIND[s.template] || 'متجر';
  const name = String(p.name || 'منتج');
  const desc = (String(p.descr || '').trim() || name) + ' — ' + price.toLocaleString('ar-EG') + ' ' + cur +
    ' من ' + (s.name || 'المحل') + (s.address ? ' — ' + s.address : '');
  const title = name + ' — ' + (s.name || '') + ' | ' + price.toLocaleString('ar-EG') + ' ' + cur;
  const img = (typeof p.image === 'string' && /^https:\/\//.test(p.image)) ? p.image
    : ((typeof s.hero === 'string' && /^https:\/\//.test(s.hero)) ? s.hero : origin + '/og-default.png');
  const ld = {
    '@context': 'https://schema.org', '@type': 'Product',
    name, description: desc, image: [img], url,
    brand: { '@type': 'Brand', name: String(s.name || '') },
    offers: {
      '@type': 'Offer', price: String(price), priceCurrency: cur,
      availability: p.sold_out ? 'https://schema.org/OutOfStock' : 'https://schema.org/InStock',
      url, seller: { '@type': 'Organization', name: String(s.name || '') }
    }
  };
  const head = [
    '<title>' + esc(title) + '</title>',
    s.claimed ? '' : '<meta name="robots" content="noindex,follow">',
    '<meta name="description" content="' + esc(desc) + '">',
    '<link rel="canonical" href="' + esc(url) + '">',
    '<meta property="og:type" content="product">',
    '<meta property="og:site_name" content="ريدِي سايتس">',
    '<meta property="og:title" content="' + esc(title) + '">',
    '<meta property="og:description" content="' + esc(desc) + '">',
    '<meta property="og:url" content="' + esc(url) + '">',
    '<meta property="og:image" content="' + esc(img) + '">',
    '<meta property="og:locale" content="ar_EG">',
    '<meta name="twitter:card" content="summary_large_image">',
    '<meta name="twitter:title" content="' + esc(title) + '">',
    '<meta name="twitter:description" content="' + esc(desc) + '">',
    '<meta name="twitter:image" content="' + esc(img) + '">',
    '<script type="application/ld+json">' + JSON.stringify(ld).replace(/</g, '\\u003c') + '</script>'
  ].filter(Boolean).join('\n');
  html = html.replace('<title>متجر</title>', head);
  /* tell the client which product to open, before app.js runs */
  html = html.replace('</body>', '<script>window.__RS_P=' + JSON.stringify(pid) + ';</script></body>');
  return new Response(html, {
    status: 200,
    headers: Object.assign({
      'content-type': 'text/html; charset=utf-8',
      'cache-control': 'public, max-age=0, s-maxage=300',
      'x-robots-tag': s.claimed ? 'all' : 'noindex'
    }, SEC)
  });
}
