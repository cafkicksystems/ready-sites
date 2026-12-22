/* حارس هدف السموك: الفحص بيكتب طلب حقيقي، فلازم يقول هو بيكتب فين وبإذن مين.
   القاعدة: مفيش هدف افتراضي. الموقع الحقيقي مايتلمسش غير بإقرار صريح (--live)،
   وغير كده لازم يكون محل مؤقت اسمه zzqa-*. والمحلات اللي بنشتغل عليها بالاسم
   (الديمو، والـfixtures القديمة) ممنوعة على الموقع الحقيقي حتى بالإقرار. */

export const LIVE_HOST = /(^|\.)readysites-eg\.pages\.dev$|(^|\.)pages\.dev$/i;

/* محلات موجودة بالاسم وليها بيانات حقيقية أو تاريخ طويل: مفيش كتابة عليها من فحص */
export const PROTECTED_SHOPS = [
  'fixture-cafe',
  'fixture-salon-test-4725e',
  'fixture-rental-test-b561d',
  'shop-fixture-cafe',
];

const LOCAL = /^(localhost|127\.0\.0\.1|\[::1\]|0\.0\.0\.0)(:\d+)?$/i;
const THROWAWAY = /^zzqa-[a-z0-9][a-z0-9-]{2,}$/;

export function isLiveBase(base) {
  let u;
  try { u = new URL(base); } catch { return true; }   // مش فاهم العنوان = مش محلي
  return LIVE_HOST.test(u.hostname);
}

/* بيرجع {ok:true, live:bool} أو بيرمي خطأ بالسبب */
export function checkSmokeTarget({ base, shop, live = false } = {}) {
  if (!base || !String(base).trim()) {
    throw new Error('refused: no target was handed to this run; pass --base http://localhost:8788 (or --base <site> --live for a throwaway shop)');
  }
  if (!shop || !String(shop).trim()) {
    throw new Error('refused: no shop was named; pass --shop <handle>');
  }
  const b = String(base).trim();
  let host;
  try { host = new URL(b).host; } catch { throw new Error('refused: the base is not a URL: ' + b); }
  const local = LOCAL.test(host) || LOCAL.test(host.split(':')[0]);
  const isLive = !local && isLiveBase(b);
  if (isLive && !live) {
    throw new Error('refused: ' + b + ' is the live site and this run would write a real order; pass --live only with a throwaway zzqa-* shop');
  }
  if (isLive && PROTECTED_SHOPS.includes(shop)) {
    throw new Error('refused: ' + shop + ' is a shop we keep; the live smoke writes only to zzqa-* shops');
  }
  if (isLive && !THROWAWAY.test(shop)) {
    throw new Error('refused: on the live site the shop must be a throwaway zzqa-* shop, not ' + shop);
  }
  if (local && PROTECTED_SHOPS.includes(shop) && live) {
    throw new Error('refused: ' + shop + ' is a shop we keep, even locally');
  }
  return { ok: true, live: isLive, base: b, shop };
}
