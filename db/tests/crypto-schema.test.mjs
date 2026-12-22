/* pgcrypto مش في نفس المكان في كل قاعدة: في Supabase في schema اسمه extensions،
   وفي قواعد الاختبار في public. اللي وقف النشر على القاعدة الحقيقية كان نداء
   غير مؤهّل لـhmac. الاختبار ده بيبني القاعدتين وبيطبّق نفس الترحيل فيهم، وبيتأكد
   إن التوقيع نفسه صح — مش موجود وبس — بمقارنته بـHMAC محسوب في Node. */
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { createHmac } from 'node:crypto';
import { readFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';

const TARGET = requireTarget();
const RUN = openRun(TARGET);
const SQL = readFileSync(new URL('../partner-money-path.sql', import.meta.url), 'utf8');

const bootstrap = (layout) => `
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
${layout === 'extensions'
  ? `CREATE SCHEMA extensions; CREATE EXTENSION IF NOT EXISTS pgcrypto SCHEMA extensions;`
  : `CREATE EXTENSION IF NOT EXISTS pgcrypto;`}
`;

const one = async (db, sql, args = []) => Object.values((await db.query(sql, args)).rows[0] || {})[0];

for (const layout of ['public', 'extensions']) {
  const dir = join(RUN.dir, layout);
  mkdirSync(dir, { recursive: true });
  const db = new PGlite({ dataDir: dir, extensions: { pgcrypto } });
  await db.exec(bootstrap(layout));
  await db.exec(SQL);

  const found = await one(db, `select private.pgcrypto_schema()`);
  console.log(layout + ': pgcrypto found in schema "' + found + '"');
  assert.equal(found, layout, 'the resolved schema is the one pgcrypto is actually installed in');

  const secret = await one(db, `select value from private.secrets where name='proof_hmac'`);
  assert.match(secret, /^[0-9a-f]{64}$/, 'the signing key was generated (' + layout + ')');

  const sig = await one(db, `select private.proof_sig('zzqa-crypto','${'a'.repeat(64)}','REF1234','01000000000',1700000000)`);
  assert.match(sig, /^[0-9a-f]{64}$/, 'the signature is a 32-byte hex digest (' + layout + ')');

  /* نفس الحساب في Node، بنفس الصيغة اللي في السيرفر */
  const msg = 'zzqa-crypto|' + 'a'.repeat(64) + '|REF1234|01000000000|1700000000';
  const want = createHmac('sha256', Buffer.from(secret, 'hex')).update(msg, 'utf8').digest('hex');
  assert.equal(sig, want, 'the database signature matches an independent HMAC (' + layout + ')');
  console.log(layout + ': signature matches an independent HMAC');

  await db.close();
}

console.log('Crypto schema: the same migration applies and signs correctly whether pgcrypto lives in public or in extensions, and the signature matches an independent HMAC in both.');
RUN.finish();
