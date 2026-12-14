import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import vm from 'node:vm';

// Exercise the exact functions the dashboard ships, with fixed dates and no live writes.
export function checkWeeklyReport(root) {
  const html = readFileSync(join(root, 'dashboard.html'), 'utf8');
  const body = name => {
    const match = html.match(new RegExp(`^function ${name}\\(\\)\\{[\\s\\S]*?^\\}`, 'm'));
    assert.ok(match, `dashboard function not found: ${name}`);
    return match[0];
  };
  const runtime = vm.createContext({
    Date: class extends Date { static now() { return Date.parse('2026-12-14T12:00:00Z'); } },
    todayISO: () => '2026-12-14', ORDERS: [], BOOKINGS: [], SHOP: {currency:'EGP'},
    isRental: () => runtime.rental, isSlot: () => !runtime.rental,
    curLabel: () => 'EGP', grp: String, esc: String, RS_count: String,
  });
  vm.runInContext(['rtMoneyRows','bkMoneyRows','weeklyReport'].map(body).join('\n'), runtime);
  const row = (date, total, paid, status='confirmed', refunded_at=null) =>
    ({ d_from: date, b_date: date, total, paid, status, refunded_at });
  const report = () => vm.runInContext('weeklyReport()', runtime);
  const line = (html, label, value) => assert.ok(html.includes(`${label}</span><b>${value}</b>`), `${label}: expected ${value}`);
  const total = kind => vm.runInContext(`${kind}().${kind === 'rtMoneyRows' ? 'collected' : 'paidDone'}.reduce((sum,b)=>sum+b.total,0)`, runtime);

  runtime.rental = true;
  const priorDue = row('2026-12-04',305,true,'cancelled');
  const priorReturned = row('2026-12-03',400,true,'cancelled','2026-12-05');
  runtime.BOOKINGS = [
    row('2026-12-13',1250,true), row('2026-12-06',750,true),
    row('2026-12-12',97,null), row('2026-12-11',99,false),
    row('2026-12-14',100,true,'blocked'), row('2026-12-15',200,true), priorDue, priorReturned,
  ];
  const rental = report();
  line(rental,'المحصّل (حجوزات بدأت في الأسبوع)','1250 EGP');
  line(rental,'فلوس لسه ترجع (حجوزات ملغية من كل التواريخ)','305 EGP');
  line(rental,'فلوس رجعت (حجوزات ملغية من كل التواريخ)','400 EGP');
  // Fixture setup does not assume a blocked row can be paid in production.
  runtime.BOOKINGS = runtime.BOOKINGS.filter(b => !['blocked'].includes(b.status) && b.d_from !== '2026-12-15');
  assert.equal(total('rtMoneyRows'),2000,'rental lifetime total still includes prior paid rent');
  runtime.BOOKINGS = [priorDue, priorReturned];
  const empty = report();
  assert.ok(empty.includes('الأسبوع ده مافيش حجوزات بدأت.'),'missing empty-week message');
  line(empty,'فلوس لسه ترجع (حجوزات ملغية من كل التواريخ)','305 EGP');
  line(empty,'فلوس رجعت (حجوزات ملغية من كل التواريخ)','400 EGP');

  runtime.rental = false;
  runtime.BOOKINGS = [row('2026-12-13',170,true,'done'), row('2026-12-06',120,true,'done'),
    row('2026-12-14',52,false,'done'), row('2026-12-14',63,null,'done'), row('2026-12-14',46,true,'no_show')];
  line(report(),'المحصّل في الأسبوع (مواعيد عدّت)','170 EGP');
  assert.equal(total('bkMoneyRows'),290,'appointment lifetime total still includes prior paid appointments');
}
