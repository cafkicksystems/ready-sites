/* /s/<handle> and /s/<handle>/p/<id> — the public shop page and one product inside it.
   Both serve site.html with a real head of their own (title, description, canonical,
   OG/Twitter, favicon, LocalBusiness / Product schema) so crawlers and link previews
   see the shop or the product, not a generic shell. One catch-all route owns both
   paths because Cloudflare Pages builds its router from the file path, and two dynamic
   segments in a row do not reach a nested file here. */
import {unknownShop} from '../closed-shop.js';
const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';

/* English labels for the template kinds and ISO codes for the currency, used only where an
   English shop needs them: the page head, the product head and the feed. Nothing here touches
   the Arabic page, which keeps KIND and the shop's own currency label. */
const KIND_EN = {
  barber: 'Barber / Salon', cafe: 'Cafe / Restaurant', shop: 'Grocery Store', bakery: 'Bakery & Sweets',
  beauty: 'Beauty Center', dental: 'Dental Clinic', carwash: 'Car Wash', elec: 'Electronics',
  clothes: 'Clothing Store', pharmacy: 'Pharmacy', flowers: 'Flowers & Gifts', gym: 'Gym & Fitness',
  rental: 'Places for rent', restaurant: 'Restaurant',
  apt: 'Apartments & villas for rent', car: 'Cars for rent', studio: 'Photo studio',
  /* كانوا ناقصين: المحل الإنجليزي بتاع مغسلة أو خياط كان عنوانه بيقول "Store" */
  laundry: 'Laundry & Dry Cleaning', tailor: 'Tailoring & Alterations'
};
const ISO_CUR = { 'ج.م': 'EGP', 'ج.م.': 'EGP', 'ر.س': 'SAR', 'د.إ': 'AED', 'د.ك': 'KWD', '$': 'USD' };
function isoCur(c) { const r = String(c || 'EGP').trim(); return ISO_CUR[r] || r; }
const KIND = {
  barber: ['حلاق / صالون', 'HairSalon'], cafe: ['كافيه / مطعم', 'CafeOrCoffeeShop'],
  shop: ['سوبر ماركت', 'GroceryStore'], bakery: ['حلويات ومخبوزات', 'Bakery'],
  beauty: ['مركز تجميل', 'BeautySalon'], dental: ['عيادة أسنان', 'Dentist'],
  carwash: ['مغسلة سيارات', 'AutoWash'], elec: ['إلكترونيات', 'ElectronicsStore'],
  clothes: ['متجر ملابس', 'ClothingStore'], pharmacy: ['صيدلية', 'Pharmacy'],
  flowers: ['ورد وهدايا', 'Florist'], gym: ['جيم ولياقة', 'HealthClub'],
  laundry: ['مغسلة ودراي كلين', 'DryCleaningOrLaundry'], tailor: ['خياط وتفصيل', 'ClothingStore'],
  rental: ['وحدات للإيجار', 'LodgingBusiness'], restaurant: ['مطعم', 'Restaurant'],
  /* التلاتة دول كانوا بيقعوا على Store، وده كان بيقول لمحرك البحث إن استوديو تصوير
     أو معرض عربيات للإيجار «متجر» — النوع الصح لكل واحد بيوصف نشاطه فعلاً */
  apt: ['شقق وفيلات للإيجار', 'LodgingBusiness'], car: ['عربيات للإيجار', 'AutoRental'],
  studio: ['استوديو تصوير', 'ProfessionalService']
};
const SEC = {
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'strict-origin-when-cross-origin',
  'strict-transport-security': 'max-age=31536000; includeSubDomains',
  'permissions-policy': 'geolocation=(), microphone=(), camera=(), payment=()',
  'content-security-policy': "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; font-src 'self'; img-src 'self' data: blob: https:; connect-src 'self' https://*.supabase.co; frame-ancestors 'self'; base-uri 'self'; object-src 'none'; form-action 'self'"
};
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

/* محلات الاختبار بتاعتي: هاندل بيبدأ بـfixture-، ومش للفهرسة زي الديمو */
const isTestHandle = (h) => /^fixture-/i.test(String(h || ''));

/* /s/<handle>/feed.xml — the shop's products as an RSS 2.0 product feed with the Google
   namespace, so an owner can hand the URL to a catalogue. Public data only: what the shop
   page already shows. A menu-only shop's items are listed as products to read, with no cart
   or ordering claim.
   Two rules Google enforces and we were breaking: a sold-out item stays in the feed marked
   out_of_stock, because an item that disappears and comes back loses its listing; and an item
   with no photo is left out, because an entry without an image_link is rejected every time it
   is read. A listing that never validates is not a listing.
   Leaving it out is the decision (main, 2026-12-21), not an oversight: a shop photo repeated on
   every product reads worse to a buyer than the item not being there, and the dashboard already
   tells the owner the photo is missing. Do not add a hero-image fallback here. */
export function feedXml(data, handle, origin) {
  const s = (data && data.shop) || {};
  const en = String(s.lang || 'ar').toLowerCase() === 'en';
  const shopName = (en && s.name_en) ? s.name_en : (s.name || '');
  const tagline = (en && s.tagline_en) ? s.tagline_en : (s.tagline || '');
  const raw = String(s.currency || 'EGP').trim();
  const cur = ({ 'ج.م': 'EGP', 'ج.م.': 'EGP', 'ر.س': 'SAR', 'د.إ': 'AED', 'د.ك': 'KWD', '$': 'USD' })[raw] || raw;
  const money = n => (Number(n) || 0).toFixed(2) + ' ' + cur;
  const base = origin + '/s/' + encodeURIComponent(handle);
  const items = ((data && data.products) || [])
    .filter(p => p && p.name && p.active !== false)
    .map(p => {
      const nm = (en && p.name_en) ? p.name_en : p.name;
      const ds = (en && p.descr_en) ? p.descr_en : (p.descr || '');
      const cat = (en && p.category_en) ? p.category_en : (p.category || '');
      const link = base + '/p/' + encodeURIComponent(String(p.id));
      const img = (typeof p.image === 'string' && /^https:\/\//.test(p.image)) ? p.image : '';
      /* بند من غير صورة بيترفض عند جوجل في كل قراءة — فمش بنبعته أصلاً */
      if (!img) return '';
      /* المنتج اللي كل مقاساته خلصت برضه مش متاح، زي المنتج اللي اتعلّم خلص */
      const fp = fromPriceOf(p);
      const soldOut = !!p.sold_out || !!fp.allSold;
      return '    <item>\n' +
        '      <g:id>' + esc(String(p.id)) + '</g:id>\n' +
        '      <title>' + esc(nm) + '</title>\n' +
        (ds ? '      <description>' + esc(ds) + '</description>\n' : '') +
        '      <link>' + esc(link) + '</link>\n' +
        '      <g:image_link>' + esc(img) + '</g:image_link>\n' +
        '      <g:price>' + esc(money(fp.price)) + '</g:price>\n' +
        '      <g:availability>' + (soldOut ? 'out_of_stock' : 'in_stock') + '</g:availability>\n' +
        '      <g:condition>new</g:condition>\n' +
        (cat ? '      <g:product_type>' + esc(cat) + '</g:product_type>\n' : '') +
        '    </item>';
    }).filter(Boolean).join('\n');
  return '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<rss version="2.0" xmlns:g="http://base.google.com/ns/1.0">\n  <channel>\n' +
    '    <title>' + esc(shopName) + '</title>\n' +
    '    <link>' + esc(base) + '</link>\n' +
    '    <description>' + esc(tagline || shopName) + '</description>\n' +
    '    <language>' + (en ? 'en' : 'ar') + '</language>\n' +
    (items ? items + '\n' : '') +
    '  </channel>\n</rss>\n';
}


/* المتجر اللي لسه مش منشور: مستني مراجعة الدفع أو مرفوض. القرار من القاعدة،
   وصاحب المحل بيشوفه بمفتاح المعاينة اللي في الداشبورد، والغريب ما بيشوفهوش. */
async function shopPublished(handle, previewKey) {
  try {
    const rpc = (fn, body) => fetch(SB_URL + '/rest/v1/rpc/' + fn, {
      method: 'POST',
      headers: { apikey: SB_KEY, Authorization: 'Bearer ' + SB_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify(body)
    }).then(r => r.ok ? r.json() : null);
    const paid = await rpc('shop_paid_ok', { p_slug: handle });
    if (paid === true) return true;
    if (!previewKey) return false;
    const ok = await rpc('shop_preview_ok', { p_slug: handle, p_key: String(previewKey) });
    return ok === true;
  } catch (e) { return false; }
}

function notPublished(SEC) {
  const html = '<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">' +
    '<meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex">' +
    '<title>المحل لسه مش منشور</title>' +
    '<style>body{margin:0;min-height:100svh;display:grid;place-items:center;background:#faf7f0;color:#211c16;font:16px Cairo,sans-serif;padding:24px}' +
    'main{max-width:34rem}h1{font-size:1.6rem;margin:0 0 .6rem}p{line-height:1.9;margin:0 0 .8rem}a{color:#1f5d4c}</style></head><body><main>' +
    '<h1>المحل لسه مش منشور</h1>' +
    '<p>اللينك ده متسجل، بس المتجر لسه مش فاتح للعملاء. لو ده متجرك، افتحه من الداشبورد.</p>' +
    '<p><a href="/start">اعمل متجرك انت كمان</a></p></main></body></html>';
  return new Response(html, { status: 404, headers: Object.assign({ 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'x-robots-tag': 'noindex' }, SEC) });
}
async function shopData(handle) {
  try {
    const r = await fetch(SB_URL + '/rest/v1/rpc/shop_public', {
      method: 'POST',
      headers: { apikey: SB_KEY, Authorization: 'Bearer ' + SB_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_slug: handle })
    });
    if (!r.ok) throw new Error('Shop lookup unavailable');
    const j = await r.json();
    return j && j.shop ? j : null;
  } catch (e) { throw new Error('Shop lookup unavailable'); }
}

function imageOf(s, products) {
  const ok = u => typeof u === 'string' && /^https:\/\//.test(u);
  if (ok(s.hero)) return s.hero;
  for (const p of products || []) if (ok(p.image)) return p.image;
  return '';
}

/* a link pasted into WhatsApp is the first thing a customer sees: hand out a wide crop,
   not the square thumbnail the page uses. Pexels resizes on its own, so the wide image is
   the same photo with a 1200x630 crop; anything else keeps its own URL and no dimensions. */
function wideOg(u) {
  if (typeof u !== 'string' || !/^https:\/\//.test(u)) return { url: '', w: 0, h: 0 };
  try {
    const p = new URL(u);
    if (/(^|\.)pexels\.com$/.test(p.hostname)) {
      p.searchParams.set('auto', 'compress');
      p.searchParams.set('cs', 'tinysrgb');
      p.searchParams.set('fit', 'crop');
      p.searchParams.set('w', '1200');
      p.searchParams.set('h', '630');
      return { url: p.toString(), w: 1200, h: 630 };
    }
  } catch (e) { /* fall through to the original URL */ }
  return { url: u, w: 0, h: 0 };
}

/* ساعات العمل المكتوبة بالعربي على المحلات القديمة: بنحوّلها لوقت مفهوم للماكينة
   وقت العرض بس، من غير أي كتابة في صفوف المحل. الحالة الواضحة بس، ولو فيها لبس منسيبها فاضية. */
const AR_DIGITS = '٠١٢٣٤٥٦٧٨٩';
const arPad = n => String(n).padStart(2, '0');
function arHours(raw) {
  const t = String(raw || '')
    .replace(/[٠-٩]/g, d => String(AR_DIGITS.indexOf(d)))
    .replace(/[۰-۹]/g, d => String(d.charCodeAt(0) - 0x06f0))
    .replace(/[–—−]/g, '-').replace(/\s+/g, ' ').trim();
  if (!t) return '';
  if (/^24\s*(ساعة|ساعات|hour|hours)/i.test(t) || /^24\s*\/\s*7$/.test(t)) return 'Su-Sa 00:00-23:59';
  const MER = '(صباح|الصبح|بعد الظهر|بعد الضهر|بالليل|مساء|الليل|صبح|ص|م)(?=\\s|-|$)';
  const NUMM = '(\\d{1,2})(?::(\\d{2}))?\\s*(?:' + MER + ')?';
  const SEP = '\\s*(?:-|لـ|ل|الى|إلى|حتى|to)\\s*';
  const m = t.match(new RegExp('^(?:من\\s*)?' + NUMM + SEP + NUMM + '$'));
  if (!m) return '';
  const a = { h: Number(m[1]), mm: m[2] || '00', mer: m[3] || '' };
  const b = { h: Number(m[4]), mm: m[5] || '00', mer: m[6] || '' };
  for (const x of [a, b]) if (x.h > 24 || Number(x.mm) > 59) return '';
  const isAM = v => /^(ص|صباح|الصبح|صبح)$/.test(v);
  if (!a.mer && !b.mer) {
    if (a.h <= 12 && b.h <= 12) return '';
    if (a.h > 23 || b.h > 23 || b.h <= a.h) return '';
    return 'Su-Sa ' + arPad(a.h) + ':' + a.mm + '-' + arPad(b.h) + ':' + b.mm;
  }
  if (!a.mer || !b.mer) return '';
  const conv = x => (isAM(x.mer) ? (x.h === 12 ? 0 : x.h) : (x.h === 12 ? 24 : (x.h < 12 ? x.h + 12 : x.h)));
  const o = conv(a), c = conv(b);
  if (c <= o) return '';
  return 'Su-Sa ' + arPad(o) + ':' + a.mm + '-' + (c === 24 ? '23:59' : arPad(c) + ':' + b.mm);
}

function head(data, handle, origin) {
  const s = data.shop, products = data.products || [];
  const kind = KIND[s.template] || ['متجر', 'Store'];
  const en = String(s.lang || 'ar').toLowerCase() === 'en';
  const kindLabel = en ? (KIND_EN[s.template] || 'Store') : kind[0];
  const name = en ? (s.name_en || s.name || 'Store') : (s.name || 'متجر');
  const url = origin + '/s/' + handle;
  /* كارت المحل: القص العريض اللي بيتعمل عند رفع الغلاف هو الأدق، وبعده صورة المحل */
  const ownOg = (typeof s.og_image === 'string' && /^https:\/\//.test(s.og_image)) ? s.og_image : '';
  const wide = wideOg(imageOf(s, products));
  const img = ownOg || wide.url || origin + '/og-default.png';
  const dims = ownOg ? [1200, 630] : (wide.url ? (wide.w ? [wide.w, wide.h] : null) : [1200, 630]);
  const tag = (en ? (s.tagline_en || s.tagline || '') : (s.tagline || '')).trim();
  const desc = tag ? name + ' — ' + tag
    : (en
      ? name + ': ' + kindLabel + '. Order online or book an appointment from ' + name + (s.address ? ' — ' + s.address : '') + '.'
      : name + ': ' + kind[0] + '. اطلب أونلاين أو احجز موعد من ' + name + (s.address ? ' — ' + s.address : '') + '.');
  const title = name + ' | ' + kindLabel;
  const feedTitle = en ? (name + ' product feed') : (name + ' — قائمة المنتجات');
  const color = (s.theme && s.theme.primary) || '#1f6f5c';
  const initial = (name.trim().charAt(0) || 'م');
  const fav = 'data:image/svg+xml,' + encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><rect width="64" height="64" rx="14" fill="' + color + '"/>' +
    '<text x="32" y="44" font-size="34" font-family="Cairo,Arial,sans-serif" font-weight="700" text-anchor="middle" fill="#fff">' + initial + '</text></svg>');
  const ld = { '@context': 'https://schema.org', '@type': kind[1], name, url, description: desc };
  if (img) ld.image = img;
  if (s.phone && !/0{6,}$/.test(String(s.phone).replace(/\D/g, ''))) ld.telephone = String(s.phone);
  if (s.address) ld.address = { '@type': 'PostalAddress', streetAddress: String(s.address), addressCountry: 'EG' };
  /* ساعات العمل في البيانات المنظمة لازم تكون وقت مفهوم للماكينة (Su 11:00-23:00)،
     مش النص العربي اللي على الصفحة — النص ده بيفضل زي ما صاحبه كتبه للزائر بس */
  const DAY_CODE = ['Su','Mo','Tu','We','Th','Fr','Sa'];
  const hsRows = Array.isArray(s.hours_struct) ? s.hours_struct : [];
  const oh = hsRows
    .filter(r => r && !r.x && /^\d{2}:\d{2}$/.test(String(r.o || '')) && /^\d{2}:\d{2}$/.test(String(r.c || '')))
    .map(r => DAY_CODE[Number(r.d)] + ' ' + String(r.o) + '-' + String(r.c))
    .filter(x => /^(Su|Mo|Tu|We|Th|Fr|Sa) /.test(x));
  /* لو مفيش ساعات لكل يوم، بنقرا السطر العربي اللي صاحب المحل كتبه بنفسه */
  if (!oh.length) {
    const fromAr = arHours(s.hours);
    if (fromAr) oh.push(fromAr);
  }
  if (oh.length) ld.openingHours = oh;
  if (s.currency) ld.currenciesAccepted = isoCur(s.currency);
  /* the products themselves, as an ItemList of offers: the shop page is the only URL a
     product has today, so this is what tells a crawler what is for sale and at what price */
  /* المنتج اللي خلص فضل في القايمة ومتعلّم OutOfStock، زي الفيد بالظبط: اللي بيختفي من
     السكيما بيفقد مكانه عند محرك البحث، واللي بيفضل معلّم «مش متاح» بيرجع زي ما كان.
     الفيد بقى بيعمل كده من زمان، وصفحة الصنف نفسها بتعلّم OutOfStock — الصفحة كانت
     الوحيدة اللي بتشيله، فالصفحة والفيد كانوا بيقولوا رقمين مختلفين لنفس المحل. */
  const listed = (products || []).filter(p => p && p.name && Number(p.price) >= 0);
  const cur = isoCur(s.currency);
  const list = listed.length ? {
    '@context': 'https://schema.org',
    '@type': 'ItemList',
    name: (en ? 'Products from ' : 'منتجات ') + name,
    numberOfItems: listed.length,
    itemListElement: listed.slice(0, 60).map((p, i) => ({
      '@type': 'ListItem',
      position: i + 1,
      item: Object.assign({
        '@type': 'Product',
        name: String(en ? (p.name_en || p.name) : p.name),
        /* لكل صنف عنوانه هو، زي الفيد — مش عنوان المحل ثمان مرات */
        url: url + '/p/' + encodeURIComponent(String(p.id)),
        offers: {
          '@type': 'Offer',
          price: String(fromPriceOf(p).price),
          priceCurrency: cur,
          /* نفس قاعدة الفيد وصفحة الصنف: خلص، أو كل مقاساته خلصت */
          availability: (p.sold_out || fromPriceOf(p).allSold) ? 'https://schema.org/OutOfStock' : 'https://schema.org/InStock',
          url: url + '/p/' + encodeURIComponent(String(p.id))
        }
      }, (typeof p.image === 'string' && /^https:\/\//.test(p.image)) ? { image: p.image } : {})
    }))
  } : null;
  return [
    '<title>' + esc(title) + '</title>',
    /* المحل الديمو ومحلات الاختبار (fixture-*) مش للفهرسة: نسخ عرض ومحلات بتتختبر،
       مش محلات بيدور عليها حد. قاعدة _headers لوحدها مش كفاية لأن الدالة بتحط الهيدر
       بتاعها وبتمسح اللي جاي من الملف. */
    (s.claimed && !s.demo && !isTestHandle(handle)) ? '' : '<meta name="robots" content="noindex,follow">',
    '<meta name="description" content="' + esc(desc) + '">',
    '<link rel="canonical" href="' + esc(url) + '">',
    '<meta property="og:type" content="website">',
    '<meta property="og:site_name" content="' + esc(name) + '">',
    '<meta property="og:title" content="' + esc(title) + '">',
    '<meta property="og:description" content="' + esc(desc) + '">',
    '<meta property="og:url" content="' + esc(url) + '">',
    '<meta property="og:image" content="' + esc(img) + '">',
    dims ? '<meta property="og:image:width" content="' + dims[0] + '">' : '',
    dims ? '<meta property="og:image:height" content="' + dims[1] + '">' : '',
    '<meta property="og:image:alt" content="' + esc(name) + '">',
    '<meta property="og:locale" content="' + (en ? 'en_US' : 'ar_EG') + '">',
    '<meta name="twitter:card" content="summary_large_image">',
    '<meta name="twitter:title" content="' + esc(title) + '">',
    '<meta name="twitter:description" content="' + esc(desc) + '">',
    '<meta name="twitter:image" content="' + esc(img) + '">',
    '<meta name="twitter:image:alt" content="' + esc(name) + '">',
    '<link rel="alternate" type="application/rss+xml" title="' + esc(feedTitle) + '" href="' + esc(url) + '/feed.xml">',
    '<meta name="theme-color" content="' + esc(color) + '">',
    '<link rel="icon" href="' + esc(fav) + '">',
    '<script type="application/ld+json">' + JSON.stringify(ld).replace(/</g, '\\u003c') + '</script>',
    list ? '<script type="application/ld+json">' + JSON.stringify(list).replace(/</g, '\\u003c') + '</script>' : ''
  ].filter(Boolean).join('\n');
}

/* سعر البداية اللي بيتعرض في العنوان والوصف والفيد: أقل سعر بين الخيارات المتاحة،
   ونفس قاعدة الواجهة — «من» بتظهر بس لما أسعار الخيارات تختلف فعلاً. */
function fromPriceOf(p){
  const vs = (Array.isArray(p.variants) ? p.variants : []).filter(v => v && v.name);
  const live = vs.filter(v => !v.sold);
  const list = live.length ? live : vs;
  const prices = list.map(v => Number(v.price) || 0).filter(n => n > 0);
  const from = prices.length ? Math.min.apply(null, prices) : (Number(p.price) || 0);
  const livePrices = live.map(v => Number(v.price) || 0);
  const multi = live.length > 1 && new Set(livePrices).size > 1;
  return { price: from, multi: multi, allSold: vs.length > 0 && live.length === 0 };
}
function productHead(data, handle, pid, origin) {
  const s = data.shop;
  const p = (data.products || []).find(x => x && String(x.id) === pid);
  if (!p) return null;
  const en = String(s.lang || 'ar').toLowerCase() === 'en';
  const cur = String(s.currency || 'ج.م');
  const curIso = isoCur(s.currency);
  const shopUrl = origin + '/s/' + handle;
  const url = shopUrl + '/p/' + encodeURIComponent(pid);
  const fp = fromPriceOf(p);
  const price = fp.price;
  const fromWord = fp.multi ? (en ? 'from ' : '\u0645\u0646 ') : '';
  const kindLabel = en ? (KIND_EN[s.template] || 'Store') : (KIND[s.template] || ['متجر', 'Store'])[0];
  const shopName = en ? (s.name_en || s.name || '') : (s.name || '');
  const name = String((en ? (p.name_en || p.name) : p.name) || (en ? 'Product' : 'منتج'));
  const pdesc = String((en ? (p.descr_en || p.descr) : p.descr) || '').trim();
  const money = price.toLocaleString(en ? 'en-US' : 'ar-EG') + ' ' + (en ? curIso : cur);
  const desc = (pdesc || (en ? (name + ' from ' + shopName + ' — ' + kindLabel) : (name + ' من ' + (s.name || '') + ' — ' + kindLabel))) +
    ' — ' + fromWord + money + (s.address ? ' — ' + s.address : '');
  const title = name + ' — ' + shopName + ' | ' + fromWord + money;
  const ownPog = (typeof p.og_image === 'string' && /^https:\/\//.test(p.og_image)) ? p.og_image : '';
  const pwide = ownPog ? { url: ownPog, w: 1200, h: 630 } : wideOg((typeof p.image === 'string' && /^https:\/\//.test(p.image)) ? p.image : imageOf(s, data.products));
  const img = pwide.url || origin + '/og-default.png';
  const dims = pwide.url ? (pwide.w ? [pwide.w, pwide.h] : null) : [1200, 630];
  const ld = {
    '@context': 'https://schema.org', '@type': 'Product',
    name: name, description: desc, image: [img], url: url,
    brand: { '@type': 'Brand', name: String(shopName) },
    offers: {
      '@type': 'Offer', price: String(price), priceCurrency: curIso,
      availability: (p.sold_out || fp.allSold) ? 'https://schema.org/OutOfStock' : 'https://schema.org/InStock',
      url: url, seller: { '@type': 'Organization', name: String(shopName) }
    }
  };
  return [
    '<title>' + esc(title) + '</title>',
    /* المحل الديمو ومحلات الاختبار (fixture-*) مش للفهرسة: نسخ عرض ومحلات بتتختبر،
       مش محلات بيدور عليها حد. قاعدة _headers لوحدها مش كفاية لأن الدالة بتحط الهيدر
       بتاعها وبتمسح اللي جاي من الملف. */
    (s.claimed && !s.demo && !isTestHandle(handle)) ? '' : '<meta name="robots" content="noindex,follow">',
    '<meta name="description" content="' + esc(desc) + '">',
    '<link rel="canonical" href="' + esc(url) + '">',
    '<meta property="og:type" content="product">',
    '<meta property="og:site_name" content="' + esc(shopName) + '">',
    '<meta property="og:title" content="' + esc(title) + '">',
    '<meta property="og:description" content="' + esc(desc) + '">',
    '<meta property="og:url" content="' + esc(url) + '">',
    '<meta property="og:image" content="' + esc(img) + '">',
    dims ? '<meta property="og:image:width" content="' + dims[0] + '">' : '',
    dims ? '<meta property="og:image:height" content="' + dims[1] + '">' : '',
    '<meta property="og:image:alt" content="' + esc(name) + '">',
    '<meta property="og:locale" content="' + (en ? 'en_US' : 'ar_EG') + '">',
    '<meta name="twitter:card" content="summary_large_image">',
    '<meta name="twitter:title" content="' + esc(title) + '">',
    '<meta name="twitter:description" content="' + esc(desc) + '">',
    '<meta name="twitter:image" content="' + esc(img) + '">',
    '<meta name="twitter:image:alt" content="' + esc(name) + '">',
    '<script type="application/ld+json">' + JSON.stringify(ld).replace(/</g, '\\u003c') + '</script>'
  ].filter(Boolean).join('\n');
}

const NF = {
  shop: '<title>الصفحة مش موجودة | ريدِي سايتس</title>\n<meta name="robots" content="noindex">\n<meta name="description" content="اللينك ده مش موجود. اختار نشاطك واعمل موقعك من ريدِي سايتس.">',
  product: '<title>المنتج مش موجود | ريدِي سايتس</title>\n<meta name="robots" content="noindex">\n<meta name="description" content="المنتج ده مش موجود. شوف باقي منتجات المحل.">'
};

export async function onRequestGet(ctx) {
  const { params, request, env } = ctx;
  const origin = new URL(request.url).origin;
  const raw = params && params.path;
  const seg = (Array.isArray(raw) ? raw : String(raw || '').split('/')).map(String).filter(Boolean);
  const handle = String(seg[0] || '').toLowerCase();
  const isProduct = seg.length === 3 && seg[1].toLowerCase() === 'p';
  const isFeed = seg.length === 2 && seg[1].toLowerCase() === 'feed.xml';
  const badTail = seg.length > 1 && !isProduct && !isFeed;
  const pid = isProduct ? String(seg[2]) : '';
  let data;
  try { data=(!badTail && /^[a-z0-9-]{1,40}$/.test(handle)) ? await shopData(handle) : null; }
  catch(e){return new Response('الصفحة مش متاحة دلوقتي. جرّب تاني.',{status:503,headers:{...SEC,'content-type':'text/plain; charset=utf-8','cache-control':'no-store'}});}
  /* القفل الدائم بيبقى زي عنوان مش موجود: نفس 404 ونفس صفحة «لينك المحل مش موجود».
     قبل كده كان بيرجّع 200 وصفحة قفل باسم المحل، وده اللي اتغير بقرار المنتج. */
  if(data?.shop?.retired && !isFeed) return unknownShop(SEC);
  if(!data && !isFeed) return unknownShop(SEC);
  /* غير المنشور: ٤٠٤ بصفحة تقول الحقيقة، ولو صاحب المحل معاه مفتاح المعاينة بيفتح */
  if (data?.shop) {
    const key = new URL(request.url).searchParams.get('preview') || '';
    const ok = await shopPublished(data.shop.handle || handle, key);
    if (!ok) return isFeed
      ? new Response('Not found', { status: 404, headers: Object.assign({ 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' }, SEC) })
      : notPublished(SEC);
  }
  if (data?.shop?.template === 'studio' && seg.length === 1) {
    return new Response(null,{status:302,headers:Object.assign({'location':origin+'/p/'+encodeURIComponent(data.shop.handle || handle),'cache-control':'no-store'},SEC)});
  }
  if (isFeed) {
    if (!data || !data.shop || data.shop.retired) return new Response('Not found', { status: 404, headers: Object.assign({ 'content-type': 'text/plain; charset=utf-8', 'cache-control': 'no-store' }, SEC) });
    return new Response(feedXml(data, handle, origin), {
      status: 200,
      headers: Object.assign({
        'content-type': 'application/xml; charset=utf-8',
        'cache-control': 'no-store',
        'x-robots-tag': 'noindex'
      }, SEC)
    });
  }
  const asset = await env.ASSETS.fetch(new URL('/site.html', request.url));
  let html = await asset.text();

  let injected, status;
  if (!data) { injected = NF.shop; status = 404; }
  else if (isProduct) {
    injected = productHead(data, handle, pid, origin);
    status = injected ? 200 : 404;
    if (!injected) injected = NF.product;
    else html = html.replace('</body>', '<script>window.__RS_P=' + JSON.stringify(pid) + ';</script></body>');
  } else { injected = head(data, handle, origin); status = 200; }

  html = html.replace('<title></title>', injected);
  if (data && data.shop && String(data.shop.lang || 'ar').toLowerCase() === 'en') {
    html = html.replace('<html lang="ar" dir="rtl">', '<html lang="en" dir="ltr">');
  }
  const claimed = !!(data && data.shop && data.shop.claimed);
  /* الاشتراك: المتجر اللي لسه مدفعش بيفضل موجود وصفحته بتتفتح، بس ماياخدش طلبات
     ومايتفهرسش. السؤال بيتسأل لـpublic.shop_paid_ok مرة واحدة، ونفس الإجابة هي اللي
     بتحكم الفهرسة وبوابة الصفحة — مفيش تعريف تاني لـ«متجر شغال» هنا. */
  let billingLive = true;
  try {
    const br = await fetch(SB_URL + '/rest/v1/rpc/shop_paid_ok', {
      method: 'POST',
      headers: { apikey: SB_KEY, Authorization: 'Bearer ' + SB_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_slug: handle })
    });
    if (br.ok) billingLive = (await br.json()) !== false;
  } catch (e) { billingLive = true; }
  /* الديمو بياخد نفس معاملة المحل اللي لسه مش متسجل: noindex، حتى لو عليه صاحب */
  const indexable = claimed && !(data && data.shop && data.shop.demo) && !isTestHandle(handle) && billingLive;
  /* نفس الإجابة بتروح للصفحة نفسها: بوابة الطلب بتقفل، والكلام للعميل مختلف عن «رقم مش حقيقي» */
  if (!billingLive) {
    html = html.replace('</body>', '<script>window.__RS_BILLING=' + JSON.stringify({ live: false }).replace(/</g, '\\u003c') + ';</script></body>');
  }
  /* مفيش كاش على الصفحة دي عند الحافة، والهيدر القديم كان بيقول ٣٠٠ ثانية.
     ده كان كلام مش حقيقي: أي حد يقراه بعد كده يفتكره وعد بكاش مش موجود.
     المقاسات (اتقاست ١١ ديسمبر ٢٠٢٦ على معاينة tpl، مش من توثيق المنصة):
     - تغيير اسم محل ظهر على الصفحة العامة بعد ٨ ثواني من الحفظ.
     - تغيير سعر خدمة من ١٢٠ لـ ١٤٥ ظهر في أول طلب بعد ثانيتين.
     - سلَج مش موجود رجّع ٤٠٤، وبعد ما اتعمل محل بنفس السلَج رجّع ٢٠٠ بعد ١٦ ثانية.
     - زمن أول بايت لنفس اللينك خمس مرات ورا بعض: ٠٫٦٣ و ٠٫٥٩ و ٠٫٦١ و ٠٫٦١ و ٠٫٢٦ ثانية،
       مفيش هبوط زي اللي بيحصل لما الطلب يتخدم من كاش.
     اللي ده بيقوله: ردود Pages Functions مش بتعدي على كاش الحافة غير لو الدالة عملت كاش لنفسها.
     عشان كده الهيدر هنا no-store: بيوصف اللي بيحصل فعلًا، ومش بيدّعي كاش. */
  return new Response(html, {
    status: status,
    headers: Object.assign({
      'content-type': 'text/html; charset=utf-8',
      'cache-control': 'no-store',
      'x-robots-tag': (status === 200 && indexable) ? 'all' : 'noindex'
    }, SEC)
  });
}
