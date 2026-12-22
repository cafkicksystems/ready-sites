/* أرقام الفلوس في الداشبورد: بيتأكد إن اللوحة والتقارير بيحسبوا نفس الحاجة من نفس القواعد.
   بيقرا الدوال من dashboard.html نفسه، مش نسخة منها، عشان الاختبار ما يعديش لو الصفحة اتغيرت. */
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const html = readFileSync(new URL('../dashboard.html', import.meta.url), 'utf8');
const grab = (name) => {
  const i = html.indexOf('function ' + name + '(');
  assert.ok(i > 0, name + ' not found in dashboard.html');
  let d = 0, j = html.indexOf('{', i);
  for (let k = j; k < html.length; k++) {
    if (html[k] === '{') d++;
    else if (html[k] === '}') { d--; if (d === 0) return html.slice(i, k + 1); }
  }
  throw new Error('unbalanced ' + name);
};
const rsCollected = new Function(grab('rsCollected') + '; return rsCollected;')();
const rsMoney = new Function('rsCollected', grab('rsMoney') + '; return rsMoney;')(rsCollected);

/* الستاشر طلب بتوع demo-elite زي ما وصلوا من المكتب: ١٤ متأكدين بـ ١٧٨٠، واتنين مستنيين ١٠٠ و١٦٠ */
const o = (total, pay_method, pay_state, status, day) => ({
  total, pay_method, pay_state, status, created_at: `2026-12-${String(day).padStart(2,'0')}T12:00:00Z`
});
const all = [
  o(130, 'transfer', 'confirmed', 'done', 19), o(65, 'instapay', 'confirmed', 'done', 18),
  o(175, 'instapay', 'confirmed', 'done', 17), o(100, 'transfer', 'awaiting', 'new', 16),
  o(160, 'transfer', 'awaiting', 'new', 15),
  // الحداشر اللي بره الأسبوع
  o(120, 'transfer', 'confirmed', 'done', 10), o(140, 'cod', 'confirmed', 'done', '09'),
  o(90, 'instapay', 'confirmed', 'done', '08'), o(110, 'transfer', 'confirmed', 'done', '07'),
  o(150, 'cod', 'confirmed', 'done', '06'), o(130, 'instapay', 'confirmed', 'done', '05'),
  o(100, 'transfer', 'confirmed', 'done', '04'), o(160, 'cod', 'confirmed', 'done', '03'),
  o(105, 'instapay', 'confirmed', 'done', '02'), o(95, 'transfer', 'confirmed', 'done', '01'),
  o(210, 'instapay', 'confirmed', 'done', '01')
];
const sum = a => a.reduce((s, x) => s + Number(x.total || 0), 0);
const header = rsMoney(all);
assert.equal(all.length, 16);
assert.equal(sum(all), 2040, 'sixteen orders total 2040');
assert.equal(header.got, 1780, 'header collected is 1780');
assert.equal(header.pending, 260, 'header expected is 260');

/* نفس نافذة الأسبوع اللي التقرير بيستخدمها: آخر ٧ أيام من تاريخ ٢٢ ديسمبر */
const week = all.filter(x => Date.now() - new Date(x.created_at).getTime() <= 7 * 864e5);
const wk = rsMoney(week);
assert.equal(week.length, 5, 'the week window is the five most recent orders');
assert.equal(sum(week), 630, 'the week total is 630');
assert.equal(wk.got, 370, 'week collected is 370 (130 + 65 + 175)');
assert.equal(wk.pending, 260, 'week expected is 260 (100 + 160)');
assert.equal(sum(week) - wk.got, 260, 'the report line sum minus collected agrees with the rule');
/* القاعدة القديمة، عشان يبان إنها هي اللي كانت بتطلع 130 و500 */
const oldCollected = o => (o.pay_method === 'cod' && o.status === 'done') || (o.pay_method === 'transfer' && o.pay_state === 'confirmed');
const oldGot = sum(week.filter(oldCollected));
assert.equal(oldGot, 130, 'the old rule counted only the one transfer order as collected');
assert.equal(sum(week) - oldGot, 500, 'and dumped the other four into expected, which is the 500 that was reported');

console.log('Money rule (read from dashboard.html): 16 orders → collected 1780, expected 260; week of 5 → 630 total, 126 average, collected 370, expected 260.');
console.log('The old report rule counted only a transfer with a confirmed payment, so a confirmed payment by any other method fell into expected; the header counted it as collected.');
