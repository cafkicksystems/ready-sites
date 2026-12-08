/* /s/<handle> — the public shop page. Serves site.html with a real per-shop head
   (title, description, canonical, OG/Twitter, favicon, LocalBusiness schema) so
   crawlers and link previews see the shop, not a generic shell. */
const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';

const KIND = {
  barber: ['حلاق / صالون', 'HairSalon'], cafe: ['كافيه / مطعم', 'CafeOrCoffeeShop'],
  shop: ['سوبر ماركت', 'GroceryStore'], bakery: ['حلويات ومخبوزات', 'Bakery'],
  beauty: ['مركز تجميل', 'BeautySalon'], dental: ['عيادة أسنان', 'Dentist'],
  carwash: ['مغسلة سيارات', 'AutoWash'], elec: ['إلكترونيات', 'ElectronicsStore'],
  clothes: ['متجر ملابس', 'ClothingStore'], pharmacy: ['صيدلية', 'Pharmacy'],
  flowers: ['ورد وهدايا', 'Florist'], gym: ['جيم ولياقة', 'HealthClub'],
  rental: ['وحدات للإيجار', 'LodgingBusiness'], restaurant: ['مطعم', 'Restaurant']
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

function imageOf(s, products) {
  const ok = u => typeof u === 'string' && /^https:\/\//.test(u);
  if (ok(s.hero)) return s.hero;
  for (const p of products || []) if (ok(p.image)) return p.image;
  return '';
}

function head(data, handle, origin) {
  const s = data.shop, products = data.products || [];
  const kind = KIND[s.template] || ['متجر', 'Store'];
  const name = s.name || 'متجر';
  const url = origin + '/s/' + handle;
  const img = imageOf(s, products) || origin + '/og-default.png';
  const tag = (s.tagline || '').trim();
  const desc = tag ? name + ' — ' + tag
    : name + ': ' + kind[0] + '. اطلب أونلاين أو احجز موعد من ' + name + (s.address ? ' — ' + s.address : '') + '.';
  const title = name + ' | ' + kind[0];
  const color = (s.theme && s.theme.primary) || '#1f6f5c';
  const initial = (name.trim().charAt(0) || 'م');
  const fav = 'data:image/svg+xml,' + encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><rect width="64" height="64" rx="14" fill="' + color + '"/>' +
    '<text x="32" y="44" font-size="34" font-family="Cairo,Arial,sans-serif" font-weight="700" text-anchor="middle" fill="#fff">' + initial + '</text></svg>');
  const ld = { '@context': 'https://schema.org', '@type': kind[1], name, url, description: desc };
  if (img) ld.image = img;
  if (s.phone && !/0{6,}$/.test(String(s.phone).replace(/\D/g, ''))) ld.telephone = String(s.phone);
  if (s.address) ld.address = { '@type': 'PostalAddress', streetAddress: String(s.address), addressCountry: 'EG' };
  if (s.hours) ld.openingHours = String(s.hours);
  if (s.currency) ld.currenciesAccepted = String(s.currency);
  /* the products themselves, as an ItemList of offers: the shop page is the only URL a
     product has today, so this is what tells a crawler what is for sale and at what price */
  const live = (products || []).filter(p => p && p.name && !p.sold_out && Number(p.price) >= 0);
  const cur = String(s.currency || 'ج.م');
  const list = live.length ? {
    '@context': 'https://schema.org',
    '@type': 'ItemList',
    name: 'منتجات ' + name,
    numberOfItems: live.length,
    itemListElement: live.slice(0, 60).map((p, i) => ({
      '@type': 'ListItem',
      position: i + 1,
      item: Object.assign({
        '@type': 'Product',
        name: String(p.name),
        url: url,
        offers: {
          '@type': 'Offer',
          price: String(Number(p.price)),
          priceCurrency: cur,
          availability: 'https://schema.org/InStock',
          url: url
        }
      }, (typeof p.image === 'string' && /^https:\/\//.test(p.image)) ? { image: p.image } : {})
    }))
  } : null;
  return [
    '<title>' + esc(title) + '</title>',
    s.claimed ? '' : '<meta name="robots" content="noindex,follow">',
    '<meta name="description" content="' + esc(desc) + '">',
    '<link rel="canonical" href="' + esc(url) + '">',
    '<meta property="og:type" content="website">',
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
    '<meta name="theme-color" content="' + esc(color) + '">',
    '<link rel="icon" href="' + esc(fav) + '">',
    '<script type="application/ld+json">' + JSON.stringify(ld).replace(/</g, '\\u003c') + '</script>',
    list ? '<script type="application/ld+json">' + JSON.stringify(list).replace(/</g, '\\u003c') + '</script>' : ''
  ].filter(Boolean).join('\n');
}

export async function onRequestGet(ctx) {
  const { params, request, env } = ctx;
  const handle = String((params && params.handle) || '').toLowerCase();
  const origin = new URL(request.url).origin;
  const data = /^[a-z0-9-]{1,40}$/.test(handle) ? await shopData(handle) : null;
  const asset = await env.ASSETS.fetch(new URL('/site.html', request.url));
  let html = await asset.text();
  const injected = data ? head(data, handle, origin)
    : '<title>الصفحة مش موجودة | ريدِي سايتس</title>\n<meta name="robots" content="noindex">\n<meta name="description" content="اللينك ده مش موجود. اختار نشاطك واعمل موقعك من ريدِي سايتس.">';
  html = html.replace('<title>متجر</title>', injected);
  return new Response(html, {
    status: data ? 200 : 404,
    headers: Object.assign({
      'content-type': 'text/html; charset=utf-8',
      'cache-control': 'public, max-age=0, s-maxage=300',
      'x-robots-tag': data && data.shop.claimed ? 'all' : 'noindex'
    }, SEC)
  });
}
