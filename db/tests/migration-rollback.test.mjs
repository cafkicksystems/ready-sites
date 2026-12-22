/* الترحيل معاملة واحدة: لو فشل في أي نقطة، القاعدة تفضل زي ما كانت.
   بنطبّق نسخة متكسّرة عمداً (فشل قبل الآخر)، وبنقارن حالة الكتالوج قبل وبعد.
   وبعدين بنطبّق النسخة السليمة كدليل إن الاختبار نفسه بيشتغل. */
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';

const TARGET = requireTarget();
const RUN = openRun(TARGET);
const db = new PGlite({ dataDir: RUN.dir, extensions: { pgcrypto } });
const one = async (sql) => Object.values((await db.query(sql)).rows[0] || {})[0];

await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$select '{}'::jsonb$$;
CREATE TABLE platform_admins(email text primary key, note text, created_at timestamptz default now());
CREATE TABLE platform_audit(id bigserial primary key, at timestamptz default now(), by_email text, action text, shop_slug text, detail jsonb);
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
`);

const snapshot = async () => ({
  funcs: await one(`select count(*)::int from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in ('public','private')`),
  cols: await one(`select count(*)::int from information_schema.columns where table_schema='public' and table_name='shop_payments'`),
  uploadLog: await one(`select count(*)::int from information_schema.tables where table_schema='public' and table_name='payment_upload_log'`),
  priv: await one(`select count(*)::int from pg_namespace where nspname='private'`),
  cron: await one(`select count(*)::int from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='deploy_preflight'`)
});
const before = await snapshot();
console.log('before: ' + JSON.stringify(before));

const good = readFileSync(new URL('../partner-money-path.sql', import.meta.url), 'utf8');
assert.ok(good.trimStart().startsWith('begin;'), 'the migration opens a transaction itself');
assert.ok(good.trimEnd().endsWith('commit;'), 'and closes it');

/* نسخة بتفشل قبل الآخر، جوّه نفس المعاملة */
const broken = good.replace('revoke all on function public.deploy_preflight() from public, anon, authenticated;',
                            'select 1/0;  /* injected failure for this test */');
assert.notEqual(broken, good, 'the injected failure landed in the file');
let failed = false;
try { await db.exec(broken); } catch (e) { failed = true; console.log('the broken migration failed as intended: ' + String(e.message).split('\n')[0]); }
try { await db.exec('rollback;'); } catch (e) {}
assert.equal(failed, true, 'the broken migration did not succeed');

const after = await snapshot();
console.log('after the failure: ' + JSON.stringify(after));
assert.deepEqual(after, before, 'the database is exactly as it was: no functions, no columns, no tables, no schema');

/* الدليل إن الاختبار نفسه شغال: النسخة السليمة بتغيّر الحالة */
await db.exec(good);
const applied = await snapshot();
console.log('after the real migration: ' + JSON.stringify(applied));
assert.notDeepEqual(applied, before, 'the good migration does change the database');
assert.equal(applied.uploadLog, 1, 'the upload log table exists only after a successful apply');
assert.equal(applied.cron, 1, 'and so does the preflight function');

console.log('Migration transaction: a failure partway through leaves the database untouched (functions, columns, tables and the private schema all unchanged); the same file applied cleanly does change it.');
await db.close();
RUN.finish();
