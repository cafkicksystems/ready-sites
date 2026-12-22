/* التزامن الحقيقي: كلاستر PostgreSQL محلي بجلسات متعددة، مش اتصال واحد.
   الفكرة: نفس اللحظة، مطالبين مختلفين، وكل واحد بيقول النتيجة اللي شافها.
   القاعدة اللي بيتأكد منها: قفل المحل بيخلي الخسران ياخد رفض مفهوم (replay/ref_used/slow)
   بدل خطأ فريد خام، والفهارس الفريدة هي الشبكة اللي تحته لو القفل اتشال. */
import EmbeddedPostgres from 'embedded-postgres';
import pg from 'pg';
import { readFileSync, mkdtempSync, rmSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { requireLocalPg } from './_target.mjs';

const PORT = requireLocalPg();
const DIR = mkdtempSync(join(tmpdir(), 'rs-test-conc-'));
console.log('cluster created: ' + DIR);
let stopped = false;
const finish = async (code = 0) => {
  if (stopped) return;
  stopped = true;
  try { await epg.stop(); } catch (e) {}
  try { rmSync(DIR, { recursive: true, force: true }); } catch (e) {}
  console.log('cluster removed: ' + DIR + (existsSync(DIR) ? ' (STILL THERE)' : ''));
  process.exitCode = code;
};
process.on('exit', () => { try { rmSync(DIR, { recursive: true, force: true }); } catch (e) {} });

const epg = new EmbeddedPostgres({ databaseDir: DIR, user: 'zzqa', password: 'zzqa-placeholder', port: PORT, persistent: false, onLog: () => {} });
await epg.initialise();
await epg.start();
const CFG = { host: '127.0.0.1', port: PORT, user: 'zzqa', password: 'zzqa-placeholder', database: 'postgres' };

const admin = new pg.Client(CFG);
await admin.connect();

/* إثبات على عملية القاعدة نفسها: بنقرا بيئتها من /proc مش بنفترضها.
   postmaster هو اللي بيورّث البيئة لكل backend، فبنقرا بيئته هو. */
{
  const { readdirSync } = await import('node:fs');
  /* LC_MESSAGES مش موروث: القاعدة نفسها بتحطه؛ أي حاجة تانية لازم تكون من القايمة */
  const allow = (process.env.RS_ALLOW_ENV || '').split(/\s+/).filter(Boolean).concat(['LC_MESSAGES']);
  const hits = [];
  for (const pid of readdirSync('/proc')) {
    if (!/^\d+$/.test(pid)) continue;
    try {
      const cmd = readFileSync('/proc/' + pid + '/cmdline', 'utf8').replace(/\0/g, ' ');
      if (!cmd.includes(DIR)) continue;
      if (!cmd.includes('postgres')) continue;
      let names = [];
      try { names = readFileSync('/proc/' + pid + '/environ', 'utf8').split('\0').filter(Boolean).map((kv) => kv.split('=')[0]).sort(); }
      catch (e) { names = ['<unreadable:' + e.code + '>']; }
      hits.push({ pid, names });
    } catch (e) {}
  }
  console.log('database processes found for this cluster: ' + hits.length);
  for (const h of hits) console.log('  pid ' + h.pid + ' environment: ' + JSON.stringify(h.names));
  assert.ok(hits.length > 0, 'the cluster process was found');
  if (allow.length) {
    for (const h of hits) {
      const extra = h.names.filter((n) => !allow.includes(n));
      assert.equal(extra.length, 0, 'the database process inherited nothing beyond the allowlist: ' + extra.join(','));
    }
    console.log('the database process inherits only the launcher allowlist: ' + allow.join(', '));
  }
}
await admin.query(`
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$select jsonb_build_object('email', coalesce(current_setting('request.jwt.claim.email',true),''))$$;
CREATE TABLE platform_admins(email text primary key, note text, created_at timestamptz default now());
CREATE TABLE platform_audit(id bigserial primary key, at timestamptz default now(), by_email text, action text, shop_slug text, detail jsonb);
CREATE TABLE shops(
  slug text primary key, handle text, name text, owner_user uuid, owner_key text, template text,
  is_demo boolean default false, retired_at timestamptz, erase_pending boolean default false,
  sub_required boolean default false, sub_price numeric, sub_period_days int,
  sub_started_at timestamptz, sub_expires_at timestamptz, sub_suspended_at timestamptz, sub_suspended_note text,
  closed boolean default false, updated_at timestamptz default now());
CREATE TABLE shop_payments(
  id bigserial primary key, shop_slug text, user_id uuid, method text, amount numeric, period_days int,
  approved_amount numeric, proof_path text, note text, state text default 'pending',
  created_at timestamptz default now(), reviewed_at timestamptz, reviewed_by text, review_note text,
  starts_at timestamptz, expires_at timestamptz);
CREATE FUNCTION is_platform_admin() RETURNS boolean LANGUAGE sql STABLE AS $$select false$$;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
INSERT INTO shops(slug,handle,name,owner_user,template,sub_required,sub_price,sub_period_days)
SELECT 'zzqa-c'||i, 'zzqa-c'||i, 'QA c'||i, '11111111-1111-1111-1111-111111111111', 'shop', true, 500, 30
FROM generate_series(1,6) i;
`);
await admin.query(readFileSync(new URL('../partner-money-path.sql', import.meta.url), 'utf8').split('-- (١٠) فحص الانتهاء كل ربع ساعة')[0]);

/* كل مطالب = جلسة لوحده */
const caller = async () => {
  const c = new pg.Client(CFG);
  await c.connect();
  await c.query(`select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false),
                        set_config('request.jwt.claim.email','owner@example.invalid',false)`);
  return c;
};
const sig = async (c, slug, hash, ref, phone, ts) => (await c.query(`select private.proof_sig($1,$2,$3,$4,$5) as s`, [slug, hash, ref, phone, ts])).rows[0].s;
const submit = async (c, slug, hash, ref, phone, ts) => {
  const s = await sig(c, slug, hash, ref, phone, ts);
  const t0 = Date.now();
  const r = await c.query(`select public.shop_payment_create($1,'instapay',$2,'',$3,$4,$5,1234,$6,$7) as r`,
    [slug, slug + '/p.jpg', ref, phone, hash, ts, s]);
  return { ms: Date.now() - t0, out: r.rows[0].r };
};
const ts = Math.floor(Date.now() / 1000);
const H = (ch) => ch.repeat(64);
const pair = async (label, a, b) => {
  const [ca, cb] = [await caller(), await caller()];
  const [ra, rb] = await Promise.all([a(ca), b(cb)]);
  await ca.end(); await cb.end();
  console.log(label + ':');
  console.log('  caller A -> ' + JSON.stringify(ra.out) + '  (' + ra.ms + ' ms)');
  console.log('  caller B -> ' + JSON.stringify(rb.out) + '  (' + rb.ms + ' ms)');
  return [ra, rb];
};

/* (أ) نفس بايتات الإيصال، مرجعين مختلفين، نفس المحل */
let [ra, rb] = await pair('same receipt bytes, two references, one shop',
  (c) => submit(c, 'zzqa-c1', H('a'), 'REF-AAA1', '01000000001', ts),
  (c) => submit(c, 'zzqa-c1', H('a'), 'REF-BBB2', '01000000001', ts));
assert.deepEqual([ra.out.ok, rb.out.ok].sort(), [false, true], 'exactly one of the two lands');
assert.equal([ra, rb].find((x) => !x.out.ok).out.error, 'replay', 'the loser is told it is a replay, not a database error');

/* (ب) نفس مرجع التحويل، بايتات مختلفة */
[ra, rb] = await pair('same transfer reference, different bytes, one shop',
  (c) => submit(c, 'zzqa-c2', H('b'), 'REF-SAME9', '01000000002', ts),
  (c) => submit(c, 'zzqa-c2', H('c'), 'REF-SAME9', '01000000002', ts));
assert.deepEqual([ra.out.ok, rb.out.ok].sort(), [false, true], 'exactly one of the two lands');
assert.equal([ra, rb].find((x) => !x.out.ok).out.error, 'ref_used', 'the loser is told the reference is taken');

/* (ج) مختلفين تماماً، نفس المحل: قفل المحل بيخلي واحد يعدي والتاني ياخد المهلة */
[ra, rb] = await pair('different bytes and references, one shop',
  (c) => submit(c, 'zzqa-c3', H('d'), 'REF-ONE1', '01000000003', ts),
  (c) => submit(c, 'zzqa-c3', H('e'), 'REF-TWO2', '01000000003', ts));
assert.equal([ra.out.ok, rb.out.ok].filter(Boolean).length, 1, 'only one lands inside the two-minute window');
assert.equal([ra, rb].find((x) => !x.out.ok).out.error, 'slow', 'the second is told to wait, not a raw error');

/* (د) محلين مختلفين في نفس اللحظة: القفل على المحل مش على الدنيا */
[ra, rb] = await pair('two different shops at the same moment',
  (c) => submit(c, 'zzqa-c4', H('f'), 'REF-SHOP1', '01000000004', ts),
  (c) => submit(c, 'zzqa-c5', H('9'), 'REF-SHOP2', '01000000004', ts));
assert.equal(ra.out.ok && rb.out.ok, true, 'both shops accept at the same time: the lock is per shop');

/* (هـ) الشبكة اللي تحت القفل: نفس البايتات بالضبط، إدخالين متزامنين بدون الدالة */
{
  const [ca, cb] = [await caller(), await caller()];
  const ins = (c, ref) => c.query(
    `insert into shop_payments(shop_slug,method,amount,period_days,proof_path,proof_sha256,payment_ref,payer_phone,state)
     values ('zzqa-c6','instapay',500,30,'zzqa-c6/x.jpg',$1,$2,'01000000005','pending')`, [H('7'), ref]);
  const res = await Promise.allSettled([ins(ca, 'REF-RAW01'), ins(cb, 'REF-RAW02')]);
  await ca.end(); await cb.end();
  const codes = res.map((r) => (r.status === 'fulfilled' ? 'inserted' : (r.reason && r.reason.code) || 'error'));
  console.log('raw simultaneous inserts with the same bytes: ' + JSON.stringify(codes));
  assert.equal(codes.filter((c) => c === 'inserted').length, 1, 'the unique index lets exactly one row in');
  assert.equal(codes.filter((c) => c === '23505').length, 1, 'the other is refused by the unique index');
}

const rows = (await admin.query(`select count(*)::int as c from shop_payments`)).rows[0].c;
console.log('rows in the table at the end: ' + rows);
await admin.end();
console.log('Concurrency (real local PostgreSQL, separate sessions): same bytes -> one ok, one replay; same reference -> one ok, one ref_used; same shop different requests -> one ok, one slow; two shops -> both ok; raw simultaneous inserts -> one row, one unique violation.');
await finish(0);
