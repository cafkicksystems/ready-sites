/* حد الرفع تحت التزامن: العد والحجز خطوتين، فمطالبين في نفس اللحظة ممكن ياخدوا
   آخر مكان فاضي الاتنين. الاختبار بيملأ الحد لآخر مكان، وبيرمي مطالبين في نفس
   اللحظة من جلسات منفصلة على كلاستر حقيقي، وبيعدّ الصفوف بعده. */
import EmbeddedPostgres from 'embedded-postgres';
import pg from 'pg';
import { readFileSync, mkdtempSync, rmSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { requireLocalPg } from './_target.mjs';

const PORT = requireLocalPg();
const DIR = mkdtempSync(join(tmpdir(), 'rs-test-gate-'));
console.log('cluster created: ' + DIR);
const epg = new EmbeddedPostgres({ databaseDir: DIR, user: 'zzqa', password: 'zzqa-placeholder', port: PORT, persistent: false, onLog: () => {} });
await epg.initialise();
await epg.start();
const CFG = { host: '127.0.0.1', port: PORT, user: 'zzqa', password: 'zzqa-placeholder', database: 'postgres' };

const admin = new pg.Client(CFG);
admin.on('error', () => {});
await admin.connect();
await admin.query(`
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$select '{}'::jsonb$$;
CREATE TABLE platform_admins(email text primary key, note text, created_at timestamptz default now());
CREATE TABLE platform_audit(id bigserial primary key, at timestamptz default now(), by_email text, display_name text, action text, shop_slug text, detail jsonb);
CREATE TABLE shops(slug text primary key, handle text, name text, owner_user uuid, owner_key text, template text,
  is_demo boolean default false, retired_at timestamptz, erase_pending boolean default false,
  sub_required boolean default false, sub_price numeric, sub_period_days int,
  sub_started_at timestamptz, sub_expires_at timestamptz, sub_suspended_at timestamptz, sub_suspended_note text,
  closed boolean default false, updated_at timestamptz default now());
CREATE TABLE shop_payments(id bigserial primary key, shop_slug text, user_id uuid, method text, amount numeric,
  period_days int, approved_amount numeric, proof_path text, note text, state text default 'pending',
  created_at timestamptz default now(), reviewed_at timestamptz, reviewed_by text, review_note text,
  starts_at timestamptz, expires_at timestamptz);
CREATE FUNCTION is_platform_admin() RETURNS boolean LANGUAGE sql STABLE AS $$select false$$;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
INSERT INTO shops(slug,handle,name,owner_user,template,sub_required,sub_price,sub_period_days)
  VALUES ('zzqa-gate','zzqa-gate','gate','11111111-1111-1111-1111-111111111111','shop',true,500,30);
`);
await admin.query(readFileSync(new URL('../partner-money-path.sql', import.meta.url), 'utf8'));

const caller = async () => {
  const c = new pg.Client(CFG);
  c.on('error', () => {});
  await c.connect();
  await c.query(`select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false)`);
  return c;
};
const gate = async (c) => (await c.query(`select public.payment_upload_gate('zzqa-gate','ip-race') as r`)).rows[0].r;

/* نملا خمسة من ستة، فاضل مكان واحد */
const filler = await caller();
for (let i = 0; i < 5; i++) {
  const r = await gate(filler);
  assert.equal(r.ok, true, 'filling slot ' + (i + 1));
}
await filler.end();
const rowsBefore = (await admin.query(`select count(*)::int as c from payment_upload_log`)).rows[0].c;
console.log('reservations before the race: ' + rowsBefore + ' of 6');

/* مطالبين في نفس اللحظة على آخر مكان */
const [a, b] = [await caller(), await caller()];
const [ra, rb] = await Promise.all([gate(a), gate(b)]);
await a.end(); await b.end();
console.log('caller A -> ' + JSON.stringify(ra));
console.log('caller B -> ' + JSON.stringify(rb));
const ok = [ra, rb].filter((x) => x.ok === true).length;
assert.equal(ok, 1, 'exactly one of the two takes the last slot');
const rowsAfter = (await admin.query(`select count(*)::int as c from payment_upload_log`)).rows[0].c;
console.log('reservations after the race: ' + rowsAfter);
assert.equal(rowsAfter, 6, 'the counter ends at the limit, not one past it');

const last = await caller();
const blocked = await gate(last);
await last.end();
assert.equal(blocked.ok, false, 'and the next caller is refused');
assert.equal(blocked.retry_after, 600);
console.log('Upload gate under concurrency (real local PostgreSQL, separate sessions): with one slot left, two simultaneous callers get one acceptance and one refusal, and the counter ends exactly at the limit.');
await admin.end();
await epg.stop();
rmSync(DIR, { recursive: true, force: true });
console.log('cluster removed: ' + DIR + (existsSync(DIR) ? ' (STILL THERE)' : ''));
