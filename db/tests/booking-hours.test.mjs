import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';
/* مفيش تشغيل من غير هدف مؤقت: الحارس بيتنادى قبل أي اتصال */
const TARGET = requireTarget();
const RUN = openRun(TARGET);

const db = new PGlite({ dataDir: RUN.dir });

await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE TABLE shops(
  slug text primary key, handle text, name text, owner_user uuid, template text, kind text default 'order',
  hours text, hours_struct jsonb default '[]'::jsonb, booking jsonb default '{}'::jsonb,
  closed boolean default false, is_demo boolean default false, updated_at timestamptz default now());
CREATE TABLE products(
  id bigserial primary key, slug text, name text, name_en text, price numeric, dur_min int,
  sort int default 0, active boolean default true);
CREATE TABLE bookings(
  id bigserial primary key, slug text, product_id bigint, service_name text, service_name_en text,
  staff_id text, staff_name text, code text, customer text, phone text, notes text,
  b_date date, b_time text, dur_min int, total numeric, status text default 'new',
  items jsonb, party_size int default 1, created_at timestamptz default now());
`);

/* الملفات الحقيقية بالترتيب: ساعات المحل، بعدين الحجز زي ما هو، بعدين الترقية */
await db.exec(readFileSync(new URL('../hours-single-source.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../party-pricing-per-head.sql', import.meta.url), 'utf8'));
const upgrade = readFileSync(new URL('../booking-hours-from-shop.sql', import.meta.url), 'utf8');
await db.exec(upgrade);
await db.exec(upgrade);   // التطبيق مرتين لازم يعدي

const one = async (sql, args = []) => Object.values((await db.query(sql, args)).rows[0] || {})[0];
const asOwner = async () => db.exec(`select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false)`);

/* كل الأيام بنفس الساعات، ويوم واحد مقفول لما نحتاجه */
const week = (o, c, closedDow = null) => JSON.stringify(
  Array.from({ length: 7 }, (_, d) => ({ d, o: d === closedDow ? null : o, c: d === closedDow ? null : c, x: d === closedDow })));

const D = '2027-01-15';
const DOW = new Date(D + 'T00:00:00Z').getUTCDay();
const OTHER = '2027-01-16';

await db.query(`insert into shops(slug,handle,name,owner_user,template,kind,hours,hours_struct,booking) values
  ('zzqa-hours','zzqa-hours','QA hours','11111111-1111-1111-1111-111111111111','shop','booking','١٠ ص - ٦ م',$1::jsonb,$2::jsonb),
  ('zzqa-nohours','zzqa-nohours','QA no hours','11111111-1111-1111-1111-111111111111','shop','booking','',$3::jsonb,$2::jsonb),
  ('zzqa-closedday','zzqa-closedday','QA closed day','11111111-1111-1111-1111-111111111111','shop','booking','',$4,$2::jsonb),
  ('zzqa-midnight','zzqa-midnight','QA closes at midnight','11111111-1111-1111-1111-111111111111','shop','booking','',$5,$6::jsonb)`,
  [week('10:00', '18:00'), JSON.stringify({ open: '09:00', close: '21:00', step: 30, capacity: 2, staff: [], horizon: 60 }), '[]', week('10:00', '18:00', DOW),
   week('06:00', '00:00'), JSON.stringify({ open: '06:00', close: '23:00', step: 30, capacity: 2, staff: [], horizon: 60 })]);

await db.query(`insert into products(slug,name,name_en,price,dur_min,sort,active) values
  ('zzqa-hours','قص','Cut',100,60,1,true),
  ('zzqa-nohours','قص','Cut',100,60,1,true),
  ('zzqa-closedday','قص','Cut',100,60,1,true),
  ('zzqa-midnight','قص','Cut',100,60,1,true)`);

const svc = async (slug) => JSON.stringify([{ id: (await one(`select id from products where slug=$1`, [slug])) }]);
const book = async (slug, date, time, phone = '01000000001') =>
  one(`select public.booking_create_multi_ungated($1,$2,$3::date,$4,'','QA',$5,'',1)`,
    [slug, await svc(slug), date, time, phone]);

/* ١) ساعات المحل هي الحاكمة، مش نافذة إعدادات الحجز.
   إعدادات الحجز بتقول ٩ الصبح - ٩ بالليل، وساعات المحل ١٠ - ٦.
   أول ميعاد معروض لازم يكون ١٠، والـ٩ يتترفض. */
const h = async (t) => one(`select public.shop_hours_for('zzqa-hours',$1::date)`, [D]);
assert.deepEqual((await h(D)).o, '10:00', 'shop_hours_for reads the owner hours');
assert.deepEqual((await h(D)).c, '18:00');
assert.equal((await book('zzqa-hours', D, '09:00', '01000000001')).error, 'hours', '09:00 refused: the shop opens 10:00');
assert.equal((await book('zzqa-hours', D, '10:00', '01000000002')).ok, true, 'first slot is 10:00');
assert.equal((await book('zzqa-hours', D, '19:00', '01000000003')).error, 'hours', '19:00 refused: the shop closes 18:00');

/* ٢) الخدمة كلها لازم تخلص قبل القفل: ٦٠ دقيقة من ٥:٣٠ تخلص ٦:٣٠ بعد القفل */
assert.equal((await book('zzqa-hours', D, '17:30', '01000000004')).error, 'hours', '17:30 + 60 runs past 18:00');
assert.equal((await book('zzqa-hours', D, '17:00', '01000000005')).ok, true, '17:00 + 60 ends exactly at 18:00');

/* ٣) يوم مقفول في ساعات المحل = مفيش مواعيد، حتى لو إعدادات الحجز مفتوحة */
assert.equal((await book('zzqa-closedday', D, '12:00', '01000000006')).error, 'closed', 'closed day refused');
assert.equal((await book('zzqa-closedday', OTHER, '12:00', '01000000007')).ok, true, 'the next day is open');

/* ٤) محل لسه مظبطش ساعات: مفيش مواعيد، زي الصفحة بالحرف — مش رجوع لنافذة القالب */
const nh = await one(`select public.shop_hours_for('zzqa-nohours',$1::date)`, [D]);
assert.equal(nh.known, false, 'no owner hours = nothing known');
assert.equal((await book('zzqa-nohours', D, '09:00', '01000000008')).error, 'nohours', 'no hours = no slots');
assert.equal((await book('zzqa-nohours', D, '12:00', '01000000009')).error, 'nohours', 'not even midday');

/* ٥) نقل الحجز بيقرا نفس المصدر */
await asOwner();
const id = await one(`select id from bookings where slug='zzqa-hours' and b_time='10:00' limit 1`);
assert.equal((await one(`select public.booking_reschedule('zzqa-hours',$1,$2::date,'09:00','')`, [id, D])).error, 'hours',
  'reschedule to 09:00 refused');
assert.equal((await one(`select public.booking_reschedule('zzqa-hours',$1,$2::date,'11:00','')`, [id, D])).ok, true,
  'reschedule to 11:00 accepted');

/* ٦) محل بيقفل ١٢ بالليل: القفل 00:00 معناه آخر اليوم مش أوله، زي الصفحة بالحرف.
   إعدادات الحجز بتقول ٦ الصبح - ١١ بالليل، وساعات المحل ٦ - ١٢. */
const mh = await one(`select public.shop_hours_for('zzqa-midnight',$1::date)`, [D]);
assert.deepEqual([mh.o, mh.c], ['06:00', '00:00'], 'hours run to midnight');
assert.equal((await book('zzqa-midnight', D, '05:00', '01000000010')).error, 'hours', 'before opening refused');
assert.equal((await book('zzqa-midnight', D, '23:00', '01000000011')).ok, true, '23:00 + 60 ends exactly at midnight');
assert.equal((await book('zzqa-midnight', D, '23:30', '01000000012')).error, 'hours', '23:30 + 60 runs past midnight');
assert.equal((await book('zzqa-midnight', D, '22:30', '01000000013')).ok, true, 'late slot that the old settings window refused');
await asOwner();
const mid = await one(`select id from bookings where slug='zzqa-midnight' and b_time='23:00' limit 1`);
assert.equal((await one(`select public.booking_reschedule('zzqa-midnight',$1,$2::date,'23:30','')`, [mid, D])).error, 'hours',
  'reschedule past midnight refused');
assert.equal((await one(`select public.booking_reschedule('zzqa-midnight',$1,$2::date,'22:00','')`, [mid, D])).ok, true,
  'reschedule to 22:00 accepted');

console.log('booking hours: all checks passed');
await db.close();
RUN.finish();
