import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';
/* مفيش تشغيل من غير هدف مؤقت: الحارس بيتنادى قبل أي اتصال */
const TARGET = requireTarget();
const RUN = openRun(TARGET);

const db = new PGlite({ dataDir: RUN.dir, extensions: { pgcrypto } });

await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$
  select jsonb_build_object('email', coalesce(current_setting('request.jwt.claim.email',true),''), 'sub', coalesce(current_setting('request.jwt.claim.sub',true),''))$$;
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
CREATE FUNCTION is_platform_admin() RETURNS boolean LANGUAGE sql STABLE AS $$
  select coalesce(lower(nullif(current_setting('request.jwt.claim.email',true),'')) in (select lower(email) from platform_admins), false)$$;
INSERT INTO platform_admins(email, note) VALUES ('boss@example.invalid','owner');
INSERT INTO shops(slug,handle,name,owner_user,template,sub_required,sub_price,sub_period_days)
  VALUES ('zzqa-pay','zzqa-pay','QA pay','11111111-1111-1111-1111-111111111111','shop',true,500,30);
`);
const owner = `select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false),
                      set_config('request.jwt.claim.email','owner@example.invalid',false)`;
const admin = `select set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false),
                      set_config('request.jwt.claim.email','boss@example.invalid',false)`;
const asOwner = async () => { await db.exec(`select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false)`); await db.exec(`select set_config('request.jwt.claim.email','owner@example.invalid',false)`); };
const asAdmin = async () => { await db.exec(`select set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false)`); await db.exec(`select set_config('request.jwt.claim.email','boss@example.invalid',false)`); };
const one = async (sql, args = []) => Object.values((await db.query(sql, args)).rows[0] || {})[0];

await db.exec("create extension if not exists pgcrypto;");
let file = readFileSync(process.env.PARTNER_SQL || new URL('../partner-money-path.sql', import.meta.url), 'utf8');
file = file.split('-- (١٠) فحص الانتهاء كل ربع ساعة')[0];   // الكرون مش موجود في PGlite
await db.exec(file);
await db.exec(file);  // التطبيق مرتين لازم يعدي

const sig = async (hash, ref, phone, ts) => one(`select private.proof_sig('zzqa-pay',$1,$2,$3,$4)`, [hash, ref, phone, ts]);
const ts = Math.floor(Date.now() / 1000);
const H1 = 'a'.repeat(64), H2 = 'b'.repeat(64), H3 = 'c'.repeat(64);
const send = async (hash, ref, phone, t = ts, signature = null, path = 'zzqa-pay/p.jpg') => {
  const s = signature === null ? await sig(hash, ref, phone, t) : signature;
  return one(`select public.shop_payment_create('zzqa-pay','instapay',$1,'',$2,$3,$4,1234,$5,$6)`, [path, ref, phone, hash, t, s]);
};
await asOwner();
assert.equal((await send(H1, 'TRX12345', '01099990000')).ok, true, 'first request accepted');
assert.equal((await send(H1, 'TRX99999', '01099990000')).error, 'replay', 'same bytes refused');
assert.equal((await send(H2, 'TRX12345', '01099990000')).error, 'ref_used', 'same reference, different bytes, refused');
assert.equal((await send(H3, 'TRX77777', '01099990000')).error, 'slow', 'second request inside two minutes');
assert.equal((await send(H3, 'TRX77777', '01099990000', ts, 'deadbeef')).error, 'unsigned', 'forged signature refused');
assert.equal((await send(H3, 'TRX77777', '01099990000', ts - 3600)).error, 'stale', 'old timestamp refused');
assert.equal((await send(H3, 'TRX77777', '01099990000', ts, null, 'other-shop/p.jpg')).error, 'path', 'proof outside the shop folder refused');

// القبول: بيمدّد ومش بيفك وقف
await asAdmin();
await db.exec(`update shops set sub_suspended_at = now(), sub_suspended_note = 'manual stop' where slug='zzqa-pay'`);
const acc = await one(`select public.platform_payment_review((select id from shop_payments where proof_sha256=$1), true, 'ok', 30, 500)`, [H1]);
assert.equal(acc.state, 'approved');
assert.equal(acc.still_stopped, true, 'approval does not reopen a stopped shop');
assert.equal(await one(`select sub_suspended_at is not null from shops where slug='zzqa-pay'`), true);

// الانتهاء: وقف محفوظ، والتمديد ما بيفتحوش
await db.exec(`update shops set sub_suspended_at=null, sub_suspended_note='', sub_expires_at = now() - interval '1 day' where slug='zzqa-pay'`);
assert.equal(await one(`select public.platform_apply_expiry()`), 1, 'expiry sweep stops one shop');
assert.equal(await one(`select public.shop_paid_ok('zzqa-pay')`), false);
await asOwner();
const H4 = 'd'.repeat(64);
const r4 = await send(H4, 'TRX55555', '01099990000');
assert.equal(r4.ok, true);
await asAdmin();
const acc2 = await one(`select public.platform_payment_review((select id from shop_payments where proof_sha256=$1), true, 'renew', 30, 500)`, [H4]);
assert.equal(acc2.state, 'approved');
assert.equal(await one(`select sub_expired_at is not null from shops where slug='zzqa-pay'`), true, 'extending dates does not clear the expiry stop');
assert.equal(await one(`select public.shop_paid_ok('zzqa-pay')`), false, 'still not paid-ok after an extension');

// الفك: كل سبب لوحده
await db.exec(`update shops set sub_suspended_at = now() where slug='zzqa-pay'`);
const rest1 = await one(`select public.platform_shop_restore('zzqa-pay','expiry')`);
assert.equal(rest1.manual_stopped, true, 'restoring expiry leaves the manual stop');
assert.equal(rest1.expired, false);
const rest2 = await one(`select public.platform_shop_restore('zzqa-pay','manual')`);
assert.equal(rest2.manual_stopped, false);
assert.equal(await one(`select public.shop_paid_ok('zzqa-pay')`), true, 'after both restores the shop is paid-ok');

// السجل: اسم الفاعل وقت الفعل، مش اسمه بعدين
await db.exec(`update platform_admins set display_name='Boss One' where email='boss@example.invalid'`);
await asAdmin();
await one(`select public.platform_shop_suspend('zzqa-pay', true, 'stopped for review')`);
await db.exec(`update platform_admins set display_name='Boss Renamed' where email='boss@example.invalid'`);
const rows = (await db.query(`select action, by_email, display_name, shop_slug from platform_audit order by id`)).rows;
const stop = rows.find(r => r.action === 'shop_stop');
assert.equal(stop.display_name, 'Boss One', 'audit keeps the name as it was at the time');
assert.ok(rows.some(r => r.action === 'payment_request'), 'request audited');
assert.ok(rows.some(r => r.action === 'payment_accept'), 'accept audited');
assert.ok(rows.some(r => r.action === 'plan_expired'), 'expiry audited');
assert.ok(rows.every(r => r.by_email), 'every row names the actor');
console.log('Local SQL (PGlite, synthetic data): replay, reference reuse, slow, unsigned, stale and path refusals hold;');
console.log('approval extends without reopening; expiry is a stored stop that extension does not clear;');
console.log('restore clears one reason at a time; audit rows keep the actor name from the moment of the action.');
await db.close();
RUN.finish();
