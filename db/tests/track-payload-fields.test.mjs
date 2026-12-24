/* كل حقل المحل اللي صفحة التتبع بتقراه لازم يكون جاي من الحمولة اللي الصفحة
   بتستلمها فعلًا.
   الحادثة: الصفحة في الإنجليزي كانت بتقرا s.tagline_en وs.address_en وs.address
   ومفيش حاجة بترجّعهم لدوال التتبع: order_track بيرجّع name_en وaddress_en وبس،
   وbooking_track بيرجّع العنوان العربي وبس، والوصف مش بيرجع من ولا واحدة فيهم.
   فالعميل الإنجليزي كان بيشوف الوصف والعنوان عربي والمحل عنده الاتنين بالإنجليزي.
   الفحص هنا ثابت (مش محتاج قاعدة ولا متصفح): بيقرا track.html، بيطلع الحقول اللي
   كل دالة رسم بتقراها من s، وبيطابقها مع مفاتيح 'shop' اللي دوال القاعدة بترجّعها
   زائد مفاتيح shop_public اللي الصفحة بتكمّل بيها. أي حقل مقروء ومش موجود = فشل. */
import { readFileSync, readdirSync } from 'node:fs';
import assert from 'node:assert/strict';

const here = new URL('./', import.meta.url);
const htmlPath = process.env.RS_TRACK_HTML || new URL('../../track.html', import.meta.url);
const html = readFileSync(htmlPath, 'utf8');
const dbDir = new URL('../', here);

/* مفاتيح كائن 'shop' اللي دالة معيّنة بترجّعها، من كل ملف بيعرّفها */
function shopKeysOf(fn) {
  const keys = new Set();
  for (const f of readdirSync(dbDir)) {
    if (!f.endsWith('.sql')) continue;
    const sql = readFileSync(new URL(f, dbDir), 'utf8');
    if (!sql.includes('function public.' + fn)) continue;
    for (const m of sql.matchAll(/'shop',\s*(?:\(select\s*)?jsonb_build_object\(([\s\S]*?)\)\s*(?:from s\))?/g)) {
      for (const k of m[1].matchAll(/'([a-z_][a-z0-9_]*)'\s*,/g)) keys.add(k[1]);
    }
  }
  return keys;
}

/* جسم دالة الرسم: من تعريفها لحد تعريف الدالة اللي بعدها */
function bodyOf(name) {
  const start = html.indexOf('  function ' + name + '(');
  assert.ok(start >= 0, 'render function not found: ' + name);
  const rest = html.slice(start + 1);
  const end = rest.search(/\n {2}function /);
  return end >= 0 ? rest.slice(0, end) : rest;
}

const PAINTS = [
  { fn: 'paint',        rpc: 'order_track'   },
  { fn: 'paintBooking', rpc: 'booking_track' },
  { fn: 'paintRental',  rpc: 'rental_track'  }
];

const publicKeys = shopKeysOf('shop_public');
assert.ok(publicKeys.size > 5, 'shop_public keys not parsed');

/* الحقول اللي بتتكمّل من المحل العام: نفس القايمة اللي shopWithPublic بيستخدمها.
   لو الدالة مش موجودة، القايمة فاضية — وساعتها الفحص بيكشف الحقول الناقصة نفسها،
   وهي دليل العيب، بدل ما يقع على «الدالة مش موجودة» ويسيب السبب مخفي. */
const merged = /const PUB_FILL=\[([^\]]*)\]/.exec(html);
const fillKeys = new Set(merged ? [...merged[1].matchAll(/'([a-z_][a-z0-9_]*)'/g)].map(m => m[1]) : []);
for (const k of fillKeys) assert.ok(publicKeys.has(k), 'PUB_FILL names a field shop_public does not return: ' + k);

let checked = 0;
const gaps = [];
for (const { fn, rpc } of PAINTS) {
  const body = bodyOf(fn);
  const rpcKeys = shopKeysOf(rpc);
  assert.ok(rpcKeys.size > 0, rpc + ': no shop keys found in db/*.sql');

  const allowed = new Set([...rpcKeys, ...fillKeys]);
  const reads = new Set([...body.matchAll(/\bs\.([a-z_][a-z0-9_]*)/g)].map(m => m[1]));
  const missing = [...reads].filter(k => !allowed.has(k)).sort();
  if (missing.length) gaps.push(fn + ' (' + rpc + '): ' + missing.join(', '));
  checked += reads.size;
  if (!missing.length) console.log('ok: ' + fn + ' — ' + reads.size + ' shop fields read, all provided by ' + rpc + ' + shop_public');
}
assert.deepEqual(gaps, [], 'the tracking page reads shop fields that no payload provides:\n  ' + gaps.join('\n  '));

/* بعد ما اتأكدنا إن مفيش حقل ناقص: الدوال لازم تكون بتاخد المحل المكمّل أصلًا */
for (const { fn } of PAINTS) {
  assert.ok(/const s=shopWithPublic\(/.test(bodyOf(fn)), fn + ' must render from shopWithPublic(), not the raw payload');
}

/* الوصف في الهيرو لازم يتبع لغة الصفحة، مش يفضل عربي */
const hero = bodyOf('paintHero');
assert.ok(/tagline_en/.test(hero), 'paintHero must print tagline_en when the page is English');

console.log('track payload fields: ' + PAINTS.length + ' render paths, ' + checked + ' field reads, none missing');
