import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import vm from 'node:vm';

// Exercise the exact functions the dashboard ships, with fixed dates and no live writes.
export function checkWeeklyReport(root) {
  const html = readFileSync(join(root, 'dashboard.html'), 'utf8');
  const body = name => {
    const match = html.match(new RegExp(`^function ${name}\\([^)]*\\)\\{[\\s\\S]*?^\\}`, 'm'));
    assert.ok(match, `dashboard function not found: ${name}`);
    return match[0];
  };
  let clock = '2026-12-14T12:00:00Z', localDate = '2026-12-14';
  const runtime = vm.createContext({
    Date: class extends Date { static now() { return Date.parse(clock); } },
    todayISO: () => localDate, window: {}, ORDERS: [], BOOKINGS: [], SHOP: {currency:'EGP'},
    isRental: () => runtime.rental, isSlot: () => !runtime.rental,
    curLabel: () => 'EGP', grp: String, esc: String, RS_count: String,
  });
  const app = readFileSync(join(root, 'app.js'), 'utf8');
  const addDays = app.match(/window\.addDays = function \(iso, n\) \{[\s\S]*?^  \};/m);
  assert.ok(addDays, 'shared calendar-day helper not found');
  vm.runInContext(addDays[0], runtime);
  runtime.addDays = runtime.window.addDays;
  /* weeklyReport بيسأل rsCollected عن المحصّل، ولو مش في السياق الاختبار بيفشل
     بخطأ مرجعي مش بفشل حقيقي في الكود */
  vm.runInContext(['rsCollected','rtMoneyRows','bkMoneyRows','weeklyReport'].map(body).join('\n'), runtime);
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

  // Cairo's midnight and midday have the same local date but different UTC dates.
  localDate = '2026-12-15';
  for (const rentalMode of [true,false]) {
    runtime.rental = rentalMode;
    const state = rentalMode ? 'confirmed' : 'done';
    runtime.BOOKINGS = [row('2026-12-07',700,true,state), row('2026-12-08',80,true,state)];
    const label = rentalMode ? 'المحصّل (حجوزات بدأت في الأسبوع)' : 'المحصّل في الأسبوع (مواعيد عدّت)';
    const readings = [];
    for (clock of ['2026-12-15T00:30:00+02:00','2026-12-15T12:00:00+02:00']) {
      const result = report();
      line(result,label,'80 EGP');
      readings.push(result);
    }
    assert.equal(readings[0],readings[1],'weekly report changed within the same Cairo date');
  }

}
