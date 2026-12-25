/* نوع المحل في شاشة السجل: التغيير اللي بيحصل جوه نفس السلوك (كافيه ← مخبز، الاتنين
   بيع بطلبات) كان بيتسجل في shops.template، والحقل ده مكانش في قايمة الحقول المعروضة،
   فالصف كان بيتقري «التغيير اتسجل — التفاصيل مش متاحة هنا» ومحدش يعرف إيه اللي اتغيّر.
   الفيكستشر ده بيشغّل hRow نفسه اللي في dashboard.html على صف حقيقي الشكل، وبيوري
   الشاشة قبل وبعد، وبيثبّت تلات قواعد: السطر بيظهر لما السلوك يفضل زي ما هو، ومايتكررش
   لما النوع نفسه يتغيّر معاه، والقيمة الخام عمرها ما بتوصل الشاشة.

   قبل = نفس الريندرر بقايمة الحقول من غير سطر template — يعني بالظبط اللي الشاشة كانت
   بتعمله قبل التغيير. مش نسخة مكتوبة بالإيد. */
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const root = new URL('..', import.meta.url).pathname;
const html = readFileSync(new URL('../dashboard.html', import.meta.url), 'utf8');

/* دالة من dashboard.html نفسها، بالاسم، مع أقواسها المتوازنة (نفس طريقة scripts/test-money.mjs) */
const grabFn = (src, name) => {
  const i = src.indexOf('function ' + name + '(');
  assert.ok(i > 0, name + ' not found in dashboard.html');
  let d = 0;
  const j = src.indexOf('{', i);
  for (let k = j; k < src.length; k++) {
    if (src[k] === '{') d++;
    else if (src[k] === '}') { d--; if (d === 0) return src.slice(i, k + 1); }
  }
  throw new Error('unbalanced ' + name);
};
/* كائن ثابت من نوع const NAME={...}; أو const NAME=[...]; */
const grabConst = (src, name) => {
  const i = src.indexOf('const ' + name + '=');
  assert.ok(i > 0, name + ' not found in dashboard.html');
  const open = i + src.slice(i).search(/[{[]/);
  let d = 0;
  for (let k = open; k < src.length; k++) {
    const c = src[k];
    if (c === '{' || c === '[') d++;
    else if (c === '}' || c === ']') { d--; if (d === 0) return src.slice(i, k + 1) + ';'; }
  }
  throw new Error('unbalanced ' + name);
};

/* القاموس: نفس طريقة scripts/check-i18n-keys.mjs — بلوك ar وبلوك en من i18n.js */
const dict = (() => {
  const lines = readFileSync(new URL('../i18n.js', import.meta.url), 'utf8').split('\n');
  const startAr = lines.findIndex(l => /^\s*ar:\s*\{/.test(l));
  const startEn = lines.findIndex(l => /^\s*en:\s*\{/.test(l));
  const endEn = lines.findIndex((l, i) => i > startEn && /^\s*\}\s*;?\s*$/.test(l));
  const grab = (from, to) => {
    const out = {};
    for (let i = from; i <= to; i++) {
      for (const m of lines[i].matchAll(/['"]([A-Za-z0-9_.]+)['"]\s*:\s*"([^"]*)"/g)) out[m[1]] = m[2];
    }
    return out;
  };
  assert.ok(startAr >= 0 && startEn > startAr, 'i18n.js: ar/en blocks not found');
  return { ar: grab(startAr, startEn - 1), en: grab(startEn, endEn < 0 ? lines.length - 1 : endEn) };
})();

/* الريندرر: الحاجات اللي hRow بيستخدمها من القسم، على نفس الحقول اللي الشاشة بتقراها.
   الدوال اللي بتخص أنواع حقول تانية (فلوس، تواريخ) بتتقري من الصفحة كمان أو بتتقفل هنا. */
const PARTS = [
  'H_ENT', 'H_ACT', 'H_FIELDS', 'H_STRIPPED', 'H_ENUM', 'H_TPL', 'H_WORDS'
];
const FNS = ['hOwn', 'hT', 'hTplLabel', 'hIsEmpty', 'hClip', 'hImg', 'hCount', 'hLines', 'hObj', 'hVal', 'hLine', 'hWho', 'hSig', 'hProductName', 'hRow'];

function build(fieldsText) {
  const consts = PARTS.map(n => (n === 'H_FIELDS' ? fieldsText : grabConst(html, n))).join('\n');
  const fns = FNS.map(n => grabFn(html, n)).join('\n');
  const body = `
    const esc = s => String(s == null ? '' : s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
    const money = (n) => 'MONEY(' + n + ')';
    const grp = (n) => String(n);
    const fmtTime = (s) => 'TIME(' + s + ')';
    const curLabel = (v) => String(v);
    const hWhen = (v) => 'WHEN(' + v + ')';
    const hDay = (v) => 'DAY(' + v + ')';
    const hWhenSec = (v) => 'WHENSEC(' + v + ')';
    ${consts}
    ${fns}
    return { hRow, H_FIELDS, H_TPL, hTplLabel };
  `;
  /* window.RS_T بيلف على نفس القاموس، واللغة بتتغيّر من RS_LANG */
  const sandbox = { lang: 'ar', SB: { auth: { uid: () => 'u1' } } };
  sandbox.RS_T = (k) => dict[sandbox.lang][k];
  const make = new Function('window', 'SHOP', 'RS_LANG', body);
  const api = make(sandbox, { currency: 'ج.م' }, () => sandbox.lang);
  api.setLang = (l) => { sandbox.lang = l; };
  return api;
}

const fieldsAfter = grabConst(html, 'H_FIELDS');
const fieldsBefore = fieldsAfter.replace(/\n\s*template:\[[^\]]*\],/, '');
assert.notEqual(fieldsBefore, fieldsAfter, 'the baseline must be the field map with the template line removed');
assert.ok(!/template:/.test(fieldsBefore), 'the baseline map still lists template');

const after = build(fieldsAfter);
const before = build(fieldsBefore);

/* صف حقيقي الشكل: تعديل على المحل، الحقل الوحيد اللي اتغيّر هو نوع المحل، والسلوك زي ما هو
   (كافيه ومخبز الاتنين «بيع بطلبات»)، فـ kind مش في changed. */
const sameGroup = {
  at: '2026-12-24T18:30:00+02:00', actor: 'user', actor_email: 'owner@example.com',
  entity: 'shops', action: 'update', changed: ['template'],
  before: { template: 'cafe' }, after: { template: 'bakery' }
};

const lines = (h) => (h.match(/class="hist-f"/g) || []).length;
const has = (h, s) => h.includes(s);
/* النصوص اللي الشاشة بترسمها بتيجي من القاموس، مش المفاتيح — فالمقارنة بالنص اللي بيتعرض */
const NOTHING_AR = dict.ar['dh.hist.nothing'];
const NOTHING_EN = dict.en['dh.hist.nothing'];
assert.ok(NOTHING_AR && NOTHING_EN, 'i18n.js: the generic message key is missing');

/* ---------- قبل ---------- */
const beforeHtml = before.hRow(sameGroup);
assert.equal(lines(beforeHtml), 1, 'before: one quiet line');
assert.ok(has(beforeHtml, NOTHING_AR), 'before: the row falls back to the generic message');
assert.ok(!has(beforeHtml, 'كافيه / مطعم') && !has(beforeHtml, 'مخبز وحلويات'), 'before: neither type is named');
assert.ok(!has(beforeHtml, 'cafe') && !has(beforeHtml, 'bakery'), 'before: no raw value on screen either');

/* ---------- بعد ---------- */
const afterHtml = after.hRow(sameGroup);
assert.equal(lines(afterHtml), 1, 'after: still one line, not two');
assert.ok(!has(afterHtml, NOTHING_AR), 'after: the generic message is gone');
assert.ok(has(afterHtml, 'كافيه / مطعم'), 'after: the old type is named');
assert.ok(has(afterHtml, 'مخبز وحلويات'), 'after: the new type is named');
assert.ok(has(afterHtml, 'نشاط المحل'), 'after: the field has its own label');
assert.ok(has(afterHtml, '←'), 'after: old ← new');
assert.ok(!has(afterHtml, 'cafe') && !has(afterHtml, 'bakery'), 'after: no raw template id anywhere');
assert.ok(!has(afterHtml, 'lp.c0') && !has(afterHtml, 'lp.c5'), 'after: no dictionary key leaks either');

/* ---------- نفس الحركة والنوع نفسه بيتغيّر معاها: سطر واحد، مش اتنين ---------- */
const crossGroup = {
  at: '2026-12-24T19:00:00+02:00', actor: 'user', actor_email: 'owner@example.com',
  entity: 'shops', action: 'update', changed: ['template', 'kind'],
  before: { template: 'cafe', kind: 'order' }, after: { template: 'barber', kind: 'booking' }
};
const crossHtml = after.hRow(crossGroup);
assert.equal(lines(crossHtml), 1, 'cross-group: exactly one field line');
assert.ok(has(crossHtml, 'بيع بطلبات') && has(crossHtml, 'حجز مواعيد'), 'cross-group: the behaviour line says the change');
assert.ok(!has(crossHtml, 'كافيه / مطعم') && !has(crossHtml, 'حلاق / صالون'), 'cross-group: no second row repeating it');
/* الترتيب جاي من السيرفر: أي ترتيب لنفس الحقلين لازم يطلع نفس السطر الواحد */
const crossReversed = after.hRow({ ...crossGroup, changed: ['kind', 'template'] });
assert.equal(lines(crossReversed), 1, 'cross-group, server order reversed: still one line');
assert.equal(crossReversed, crossHtml, 'cross-group: the order of changed does not change the row');

/* ---------- معرّف مش في الخريطة: مفيش سطر ومفيش قيمة خام ---------- */
const unknown = after.hRow({
  at: '2026-12-24T19:30:00+02:00', actor: 'user', actor_email: 'owner@example.com',
  entity: 'shops', action: 'update', changed: ['template'],
  before: { template: 'cafe' }, after: { template: 'ghost-type' }
});
assert.equal(lines(unknown), 1, 'unknown type: the quiet line stays');
assert.ok(has(unknown, NOTHING_AR), 'unknown type: the generic message stays as it was');
assert.ok(!has(unknown, 'ghost-type'), 'unknown type: the raw id is never printed');
assert.ok(!has(unknown, 'كافيه / مطعم'), 'unknown type: a half-mapped change is not shown as a change');

/* ---------- الإضافة والحذف مش باب لتوسيع الشاشة ---------- */
const inserted = after.hRow({
  at: '2026-12-24T20:00:00+02:00', actor: 'user', actor_email: 'owner@example.com',
  entity: 'shops', action: 'insert', changed: [], before: null, after: { name: 'محل', template: 'cafe' }
});
assert.ok(!has(inserted, 'كافيه / مطعم'), 'insert: the type line is not added to a created-shop row');
assert.ok(has(inserted, 'محل'), 'insert: the rest of the row is unchanged');

/* ---------- الإنجليزي ---------- */
after.setLang('en');
const enHtml = after.hRow(sameGroup);
assert.ok(has(enHtml, 'Cafe / restaurant') && has(enHtml, 'Bakery and sweets'), 'en: the same two labels');
assert.ok(has(enHtml, 'Shop business type'), 'en: the field label is translated');
assert.ok(!has(enHtml, NOTHING_EN), 'en: no generic message left');
assert.ok(!has(enHtml, 'كافيه'), 'en: no Arabic left on the line');
after.setLang('ar');

/* ---------- الخريطة بتغطي قايمة الأنواع اللي app.js بيشحنها ---------- */
const appText = readFileSync(new URL('../app.js', import.meta.url), 'utf8');
const appTypes = [...new Set([
  ...[...appText.matchAll(/\badd\("([a-z]+)"/g)].map(m => m[1]),
  ...[...appText.matchAll(/^ {4}([a-z]+): \{$/gm)].map(m => m[1])
])].sort();
const mapTypes = Object.keys(after.H_TPL).sort();
assert.equal(mapTypes.join(','), appTypes.join(','), 'H_TPL must cover exactly the types app.js ships');
/* وكل مفتاح في الخريطة بيتحل فعلاً من القاموس، بلغتين — مفتاح ناقص = سطر بيختفي بصمت */
for (const k of mapTypes) {
  assert.ok(dict.ar[after.H_TPL[k]], 'i18n.js: ' + after.H_TPL[k] + ' has no Arabic label (type ' + k + ')');
  assert.ok(dict.en[after.H_TPL[k]], 'i18n.js: ' + after.H_TPL[k] + ' has no English label (type ' + k + ')');
}
assert.ok(dict.ar['dh.hist.f.shops.template'], 'i18n.js: the field label key is missing');
assert.ok(dict.en['dh.hist.f.shops.template'], 'i18n.js: the field label has no English entry');

/* ---------- اللي الشاشة بتقراه، قبل وبعد ---------- */
const show = (h) => h.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
console.log('Same-behaviour business-type change (cafe → bakery, kind stays "order"):');
console.log('  before: ' + show(beforeHtml));
console.log('  after:  ' + show(afterHtml));
console.log('Cross-group change in one entry (cafe/order → barber/booking):');
console.log('  ' + show(crossHtml));
console.log('Unmapped stored value (ghost-type):');
console.log('  ' + show(unknown));
console.log('History template field: ' + mapTypes.length + ' types, labels from the approved set (lp.c…), no raw ids on screen.');
