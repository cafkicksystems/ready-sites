/* تبويب العملاء مقابل اللوحة: بيقرا القاعدة من الداشبورد نفسه، مش نسخة منها.
   كل عميل لازم رقمه = نفس القاعدة على طلباته، والمجموع = اللي اللوحة بتقوله.
   الستاشر طلب بتوع demo-elite، والاتنين اللي لسه ما اتحصّلوش ١٦٠ و١٠٠.
   اللي مش مثبت هنا: مين صاحب أي طلب في الحقيقة — التوزيع في الملف ده مبني،
   والمثبت إن الأربع شاشات بقوا بيقروا قاعدة واحدة. */
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const PATH = process.env.DASH || new URL('../dashboard.html', import.meta.url).pathname;
const html = readFileSync(PATH, 'utf8');
const grab = (name) => {
  const i = html.indexOf('function ' + name + '(');
  assert.ok(i > 0, name + ' not found');
  let d = 0, j = html.indexOf('{', i);
  for (let k = j; k < html.length; k++) {
    if (html[k] === '{') d++; else if (html[k] === '}') { d--; if (d === 0) return html.slice(i, k + 1); }
  }
  throw new Error('unbalanced ' + name);
};
const rsCollected = new Function(grab('rsCollected') + '; return rsCollected;')();
const rsMoney = new Function('rsCollected', grab('rsMoney') + '; return rsMoney;')(rsCollected);
const window = { phoneDigits: (p) => String(p || '').replace(/\D/g, '') };
let custRows = null;

const o = (total, pay_method, pay_state, status, day, customer, phone) => ({
  id: total + '-' + day, total, pay_method, pay_state, status, customer, phone,
  created_at: `2026-12-${String(day).padStart(2, '0')}T12:00:00Z`, items: []
});
/* the sixteen demo-elite rows; the two uncollected ones belong to ياسمين and نور */
const ORDERS = [
  o(130, 'transfer', 'confirmed', 'done', 19, 'أحمد سيد', '01000000001'),
  o(65,  'instapay', 'confirmed', 'done', 18, 'منى عبد الله', '01000000002'),
  o(175, 'instapay', 'confirmed', 'done', 17, 'سارة حسن', '01000000003'),
  o(100, 'transfer', 'awaiting',  'new',  16, 'نور الشربيني', '01000000006'),
  o(160, 'transfer', 'awaiting',  'new',  15, 'ياسمين خالد', '01000000005'),
  o(120, 'transfer', 'confirmed', 'done', 10, 'كريم فتحي', '01000000004'),
  o(140, 'cod',      'confirmed', 'done', '09', 'أحمد سيد', '01000000001'),
  o(90,  'instapay', 'confirmed', 'done', '08', 'منى عبد الله', '01000000002'),
  o(110, 'transfer', 'confirmed', 'done', '07', 'سارة حسن', '01000000003'),
  o(150, 'cod',      'confirmed', 'done', '06', 'كريم فتحي', '01000000004'),
  o(130, 'instapay', 'confirmed', 'done', '05', 'محمود علي', '01000000007'),
  o(100, 'transfer', 'confirmed', 'done', '04', 'محمود علي', '01000000007'),
  o(160, 'cod',      'confirmed', 'done', '03', 'عمر صلاح', '01000000008'),
  o(105, 'instapay', 'confirmed', 'done', '02', 'عمر صلاح', '01000000008'),
  o(95,  'transfer', 'confirmed', 'done', '01', 'أحمد سيد', '01000000001'),
  o(210, 'instapay', 'confirmed', 'done', '01', 'كريم فتحي', '01000000004')
];
custRows = new Function('rsCollected', 'ORDERS', 'window', grab('custRows') + '; return custRows;')(rsCollected, ORDERS, window);
const sum = a => a.reduce((s, x) => s + Number(x.total || 0), 0);
const header = rsMoney(ORDERS);
assert.equal(header.got, 1780); assert.equal(header.pending, 260);

const rows = custRows() || [];
const tab = Object.fromEntries(rows.map(c => [c.name, (c.pending || 0)]));
const EXPECT = { 'أحمد سيد': 0, 'منى عبد الله': 0, 'سارة حسن': 0, 'كريم فتحي': 0, 'ياسمين خالد': 160, 'نور الشربيني': 100, 'محمود علي': 0, 'عمر صلاح': 0 };
console.log('customers tab, per customer (rule read from dashboard.html):');
for (const [n, v] of Object.entries(EXPECT)) console.log('  ' + n + ': ' + (tab[n] === undefined ? 'MISSING' : tab[n]));
const total = Object.values(tab).reduce((a, b) => a + b, 0);
console.log('  total uncollected: ' + total + '   header says: ' + header.pending);
assert.deepEqual(tab, EXPECT, 'the tab agrees with the expected per-customer figures');
assert.equal(total, header.pending, 'the tab adds up to the header');

/* every customer figure must be the same rule applied to that customer's own orders */
for (const c of rows) {
  const mine = ORDERS.filter(x => (window.phoneDigits(x.phone)) === c.phone);
  assert.equal(c.pending || 0, rsMoney(mine).pending, c.name + ' differs from the header rule');
}
/* and the tab must not carry its own copy: exactly one definition in the file */
assert.equal((html.match(/pay_method==='cod'&&o\.status==='done'\)\|\|\(o\.pay_method==='transfer'/g) || []).length, 0,
  'a second copy of the old money rule is still in the file');

/* for the record: the rule the deployed page ran (8ff7b72^) on the same eight customers */
const oldRule = o => (o.pay_method === 'cod' && o.status === 'done') || (o.pay_method === 'transfer' && o.pay_state === 'confirmed');
const oldByCust = {};
for (const x of ORDERS) { if (x.status === 'cancelled') continue; if (!oldRule(x)) oldByCust[x.customer] = (oldByCust[x.customer] || 0) + Number(x.total); }
console.log('old rule on the same rows:', JSON.stringify(oldByCust), '→ total', Object.values(oldByCust).reduce((a, b) => a + b, 0));
console.log('customers tab: covered by the shared rule');
