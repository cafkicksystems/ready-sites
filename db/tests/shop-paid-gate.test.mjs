/* بوابة الدفع: المحل بيتنشر ولا لأ.
   كانت `select true`، يعني البوابة موجودة ومابترفضش حاجة. الاختبار ده بيثبت القاعدة
   على صفوف حقيقية: مش مطلوب دفع = منشور، مطلوب ومدفوع في مدته = منشور،
   مش مدفوع/معلّق/منتهي = مش منشور، والديمو وفيكستشر معفيين زي ما كانوا. */
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';

const TARGET = requireTarget();
const RUN = openRun(TARGET);
const db = new PGlite({ dataDir: RUN.dir, extensions: { pgcrypto } });
const one = async (sql, args = []) => Object.values((await db.query(sql, args)).rows[0] || {})[0];

await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE TABLE shops(
  slug text primary key, handle text, name text, owner_user uuid, template text,
  is_demo boolean default false, retired_at timestamptz, erase_pending boolean default false,
  sub_required boolean default false, sub_price numeric, sub_period_days int,
  sub_started_at timestamptz, sub_expires_at timestamptz, sub_suspended_at timestamptz, sub_suspended_note text,
  closed boolean default false, updated_at timestamptz default now(),
  phone text, hours_struct jsonb default '[]'::jsonb);
CREATE TABLE products(
  id bigserial primary key, slug text, name text, active boolean default true,
  from_template boolean default false, image text, sort int default 0);
CREATE FUNCTION public.hours_owner_set(h jsonb) RETURNS boolean LANGUAGE sql IMMUTABLE AS
  $$select coalesce(jsonb_array_length(coalesce(h,'[]'::jsonb)) > 0, false)$$;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
`);
await db.exec(readFileSync(new URL('../shop-ready-payment-gate.sql', import.meta.url), 'utf8'));

const OWNER = '11111111-1111-1111-1111-111111111111';
const HOURS = '[{"d":0,"o":"10:00","c":"18:00","x":false}]';
const mk = (slug, o) => db.query(
  `insert into shops(slug,handle,name,owner_user,template,phone,hours_struct,is_demo,sub_required,sub_started_at,sub_expires_at,sub_suspended_at)
   values ($1,$2,'QA',$3,'shop','01012345678',$4::jsonb,$5,$6,$7,$8,$9)`,
  [slug, o.handle || slug, OWNER, HOURS, !!o.demo, !!o.required, o.started || null, o.expires || null, o.suspended || null]);

await mk('zzqa-noreq',   {});
await mk('zzqa-paid',    { required: true, started: new Date(Date.now() - 5 * 864e5).toISOString(), expires: new Date(Date.now() + 25 * 864e5).toISOString() });
await mk('zzqa-unpaid',  { required: true });
await mk('zzqa-expired', { required: true, started: new Date(Date.now() - 40 * 864e5).toISOString(), expires: new Date(Date.now() - 10 * 864e5).toISOString() });
await mk('zzqa-susp',    { required: true, started: new Date(Date.now() - 5 * 864e5).toISOString(), expires: new Date(Date.now() + 25 * 864e5).toISOString(), suspended: new Date().toISOString() });
await mk('zzqa-demo',    { demo: true, required: true, expires: new Date(Date.now() - 10 * 864e5).toISOString() });
await mk('zzqa-fix',     { handle: 'fixture-qa', required: true, expires: new Date(Date.now() - 10 * 864e5).toISOString() });
await db.exec(`insert into products(slug,name,image) values
  ('zzqa-noreq','قص','https://example.invalid/a.jpg'),
  ('zzqa-paid','قص','https://example.invalid/b.jpg'),
  ('zzqa-unpaid','قص','https://example.invalid/c.jpg'),
  ('zzqa-expired','قص','https://example.invalid/d.jpg'),
  ('zzqa-susp','قص','https://example.invalid/e.jpg'),
  ('zzqa-demo','قص','https://example.invalid/f.jpg'),
  ('zzqa-fix','قص','https://example.invalid/g.jpg')`);

const paid = async (s) => one(`select public.shop_paid_ok($1) as v`, [s]);
assert.equal(await paid('zzqa-noreq'), true, 'no subscription required: public, exactly as today');
assert.equal(await paid('zzqa-paid'), true, 'required, paid and inside its expiry: public');
assert.equal(await paid('zzqa-unpaid'), false, 'required and unpaid: not public');
assert.equal(await paid('zzqa-expired'), false, 'required and expired: not public');
assert.equal(await paid('zzqa-susp'), false, 'required and suspended: not public');
assert.equal(await paid('zzqa-demo'), true, 'a demo keeps its exemption even with an expired subscription');
assert.equal(await paid('zzqa-fix'), true, 'a fixture- handle keeps its exemption');
assert.equal(await paid('zzqa-missing'), false, 'an unknown slug is not public');

/* الفهرس العام بيسأل نفس الدالة: مفيش محل بيتنشر في مكان وبيتقفل في مكان */
const idx = (await db.query(`select public.shop_index() as j`)).rows[0].j.map(r => r.handle).sort();
console.log('public index: ' + JSON.stringify(idx));
/* الديمو وفيكستشر بره الفهرس أصلاً بقاعدة الفهرس نفسها، مش بقاعدة الدفع */
assert.deepEqual(idx, ['zzqa-noreq','zzqa-paid'], 'only shops the gate allows are listed');

/* اليوم: مفيش محل عنده اشتراك مطلوب، فمفيش محل بيتغير وضعه */
await db.exec(`update shops set sub_required=false, sub_started_at=null, sub_expires_at=null, sub_suspended_at=null where slug like 'zzqa-%'`);
const all = (await db.query(`select slug, public.shop_paid_ok(slug) as v from shops order by slug`)).rows;
console.log('with no subscription state at all: ' + all.map(r => r.slug + '=' + r.v).join(' '));
assert.ok(all.every(r => r.v === true), 'every shop stays public when nobody requires payment');

console.log('Paid gate: a gate that cannot refuse is not a gate. Unpaid, suspended and expired shops are refused; demos and fixtures keep their exemption; with no subscription state anywhere, nothing changes.');
await db.close();
RUN.finish();
