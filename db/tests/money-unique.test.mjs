/* قيد التكرار على قاعدة مؤقتة سريعة: نفس البايتات مرتين، ونفس مرجع التحويل
   ببايتات مختلفة. التزامن الحقيقي (اتنين في نفس اللحظة) في money-concurrent.test.mjs
   على كلاستر PostgreSQL بجلسات متعددة؛ ده الملف بيتأكد من الشبكة اللي تحته:
   الفهارس الفريدة، اللي بتضمن إن واحد بس يعدي مهما حصل. */
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';

const TARGET = requireTarget();
const RUN = openRun(TARGET);
const db = new PGlite({ dataDir: RUN.dir, extensions: { pgcrypto } });

await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$select '{}'::jsonb$$;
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
INSERT INTO shops(slug,handle,name,owner_user,template) VALUES ('zzqa-race','zzqa-race','QA race','11111111-1111-1111-1111-111111111111','shop');
`);
await db.exec('create extension if not exists pgcrypto;');
await db.exec(readFileSync(new URL('../partner-money-path.sql', import.meta.url), 'utf8').split('-- (١٠) فحص الانتهاء كل ربع ساعة')[0]);

const insert = (sha, ref) => db.query(
  `insert into shop_payments(shop_slug, method, amount, period_days, proof_path, proof_sha256, payment_ref, payer_phone, state)
   values ('zzqa-race','instapay',500,30,'zzqa-race/a.jpg',$1,$2,'01099990000','pending')`, [sha, ref]);
const code = async (p) => { try { await p; return 'accepted'; } catch (e) { return e.code || e.message; } };

const A = 'a'.repeat(64), B = 'b'.repeat(64);
assert.equal(await code(insert(A, 'REF-ONE')), 'accepted', 'first row lands');
assert.equal(await code(insert(A, 'REF-TWO')), '23505', 'the same receipt bytes cannot be stored twice');
assert.equal(await code(insert(B, 'REF-ONE')), '23505', 'the same transfer reference cannot be claimed by different bytes');
assert.equal(await code(insert(B, 'REF-THREE')), 'accepted', 'a new reference with new bytes is accepted');
const n = (await db.query(`select count(*)::int as c from shop_payments`)).rows[0].c;
assert.equal(n, 2, 'exactly two rows survived');
console.log('Unique constraints (PGlite, synthetic): duplicate receipt bytes refused 23505, duplicate transfer reference refused 23505, two rows survive.');
console.log('True simultaneity is exercised separately, on a real local PostgreSQL with separate sessions: db/tests/money-concurrent.test.mjs.');
await db.close();
RUN.finish();
