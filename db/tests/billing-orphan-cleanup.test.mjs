/* اليتيمة: الـWorker بيرفع بتوكن صاحب المحل، ولو الطلب اترفض بيحاول يشيل الصورة
   بنفس التوكن. سياسة الحذف الوحيدة كانت للأدمن، فالصورة بتفضل في الدلو.
   الاختبار ده بيبني نفس بيئة الإنتاج على قاعدة مؤقتة، بيطبّق تصليح السياسات
   الأول (لازم، لأن المسح بيقرا سياسة القراءة)، وبعدين بيختبر التلات حالات:
   الرفض بيسيب الدلو نضيف، إيصال قائم بيتحمّى، ومستخدم تاني مش قادر يمسح. */
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';

const TARGET = requireTarget();
const RUN = openRun(TARGET);
const db = new PGlite({ dataDir: RUN.dir, extensions: { pgcrypto } });

const OWNER = '11111111-1111-1111-1111-111111111111';
const OTHER = '22222222-2222-2222-2222-222222222222';
const ADMIN = '33333333-3333-3333-3333-333333333333';

const BOOT = `
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$
  select jsonb_build_object('email', coalesce(current_setting('request.jwt.claim.email',true),''),
                            'sub',   coalesce(current_setting('request.jwt.claim.sub',true),''))$$;

CREATE TABLE platform_admins(email text primary key, note text, created_at timestamptz default now());
CREATE TABLE platform_audit(id bigserial primary key, at timestamptz default now(), by_email text,
  display_name text, action text, shop_slug text, detail jsonb);

/* نفس شكل الإنتاج: RLS على shops، ومن غير أي صلاحية لـauthenticated عليه */
CREATE TABLE shops(
  slug text primary key, handle text, name text, owner_user uuid, owner_key text, template text,
  is_demo boolean default false, retired_at timestamptz, erase_pending boolean default false,
  sub_required boolean default false, sub_price numeric, sub_period_days int,
  sub_started_at timestamptz, sub_expires_at timestamptz, sub_suspended_at timestamptz, sub_suspended_note text,
  closed boolean default false, updated_at timestamptz default now());
ALTER TABLE shops ENABLE ROW LEVEL SECURITY;

CREATE TABLE shop_payments(
  id bigserial primary key, shop_slug text, user_id uuid, method text, amount numeric, period_days int,
  approved_amount numeric, proof_path text, note text, state text default 'pending',
  created_at timestamptz default now(), reviewed_at timestamptz, reviewed_by text, review_note text,
  starts_at timestamptz, expires_at timestamptz);

CREATE FUNCTION public.is_platform_admin() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
  SET search_path TO 'public' AS $$
  select coalesce(lower(nullif(current_setting('request.jwt.claim.email',true),''))
                  in (select lower(email) from platform_admins), false)$$;
CREATE FUNCTION public.shop_owns_folder(p_folder text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER
  SET search_path TO 'public' AS $$
  select exists (select 1 from shops where slug = p_folder and owner_user = auth.uid())$$;

/* شكل storage في Supabase: anon وauthenticated عندهم الصلاحيات، وRLS هي البوابة */
CREATE SCHEMA storage;
CREATE TABLE storage.objects(id bigserial primary key, bucket_id text, name text);
ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY;
CREATE FUNCTION storage.extension(text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  select lower(nullif(regexp_replace($1, '^.*\\.', ''), ''))$$;
GRANT USAGE ON SCHEMA storage TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON storage.objects TO anon, authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA storage TO anon, authenticated;
GRANT EXECUTE ON FUNCTION storage.extension(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.is_platform_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.shop_owns_folder(text) TO authenticated;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

INSERT INTO platform_admins(email, note) VALUES ('boss@example.invalid','owner');
INSERT INTO shops(slug,handle,name,owner_user,template,sub_required,sub_price,sub_period_days)
  VALUES ('zzqa-a','zzqa-a','QA A', '${OWNER}','shop',true,500,30),
         ('zzqa-b','zzqa-b','QA B', '${OTHER}','shop',true,500,30);
`;
await db.exec(BOOT);

const as = async (role, sub, email) => {
  await db.exec('reset role');
  await db.exec(`select set_config('request.jwt.claim.sub', ${sub ? `'${sub}'` : "''"}, false),
                        set_config('request.jwt.claim.email', ${email ? `'${email}'` : "''"}, false)`);
  await db.exec(`set role ${role}`);
};
const reset = async () => { await db.exec('reset role'); };
const one = async (sql, args = []) => Object.values((await db.query(sql, args)).rows[0] || {})[0];
const insert = (name) => db.query(`insert into storage.objects(bucket_id, name) values ('billing', $1)`, [name]);
const del = (name) => db.query(`delete from storage.objects where name = $1`, [name]);
const rows = async (like) => one(`select count(*) from storage.objects where bucket_id='billing' and name like $1`, [like]);

/* تصليح السياسات الأول، بعدين التنضيف، والاتنين مرتين (idempotent) */
for (const f of ['../billing-policy-owner.sql', '../billing-orphan-cleanup.sql', '../partner-money-path.sql']) {
  const sql = readFileSync(new URL(f, import.meta.url), 'utf8');
  await db.exec(sql);
  await db.exec(sql);
}

/* سياسة الأدمن للحذف موجودة في الإنتاج وبتفضل زي ما هي — البوابة هنا بتعمل نفس الشيء */
await db.exec(`
drop policy if exists billing_delete_admin on storage.objects;
create policy billing_delete_admin on storage.objects for delete to authenticated
using (bucket_id = 'billing' and public.is_platform_admin());
`);

const sig = async (hash, ref, phone, ts) => one(`select private.proof_sig('zzqa-a',$1,$2,$3,$4)`, [hash, ref, phone, ts]);
const ts = Math.floor(Date.now() / 1000);
const H1 = 'a'.repeat(64);
const create = async (hash, ref, phone, path) => {
  await reset();
  const signature = await sig(hash, ref, phone, ts);
  await as('authenticated', OWNER, 'owner@example.invalid');
  return one(`select public.shop_payment_create('zzqa-a','instapay',$1,'',$2,$3,$4,1234,$5,$6)`,
             [path, ref, phone, hash, ts, signature]);
};

/* (١) إيصال مقبول: الصورة بتفضل، والحذف مرفوض */
await as('authenticated', OWNER, 'owner@example.invalid');
await insert('zzqa-a/accepted.jpg');
const acc = await create(H1, 'TRX12345', '01099990000', 'zzqa-a/accepted.jpg');
assert.equal(acc.ok, true, 'the valid submission is accepted');
let d = await del('zzqa-a/accepted.jpg');
assert.equal(d.affectedRows ?? 0, 0, 'an object attached to a live payment request cannot be deleted');
assert.equal(await rows('zzqa-a/accepted.jpg'), 1, 'the valid submission still has its receipt');
console.log('valid submission -> object survives a delete attempt');

/* (٢) رفض: نفس الصورة، وبعدها الـWorker بيشيل بنفس توكن صاحب المحل */
await insert('zzqa-a/dup.jpg');
const refused = await create(H1, 'TRX99999', '01099990000', 'zzqa-a/dup.jpg');
assert.equal(refused.error, 'replay', 'the duplicate is refused after the bytes are stored');
d = await del('zzqa-a/dup.jpg');
assert.equal(d.affectedRows ?? 0, 1, 'the caller-token delete goes through on the refusal path');
assert.equal(await rows('zzqa-a/dup.jpg'), 0, 'the refused upload leaves nothing behind');
console.log('refused upload -> object deleted, nothing orphaned');

/* (٣) حساب تاني: مش قادر يمسح صورة محل مش بتاعه، ولا يشوفها */
await as('authenticated', OTHER, 'other@example.invalid');
d = await del('zzqa-a/accepted.jpg');
assert.equal(d.affectedRows ?? 0, 0, 'another signed-in account cannot delete someone else object');
assert.equal(await rows('zzqa-a/%'), 0, 'and it cannot even see it');
console.log('other account -> delete refused, object untouched');

/* (٤) إيصال مربوط بطلب مرفوض: برضه بيتحمّى — الإيصال دليل */
await reset();
await db.exec(`insert into shop_payments(shop_slug, user_id, method, amount, period_days, proof_path, state)
               values ('zzqa-a', '${OWNER}', 'instapay', 500, 30, 'zzqa-a/rejected.jpg', 'rejected')`);
await insert('zzqa-a/rejected.jpg');
await as('authenticated', OWNER, 'owner@example.invalid');
d = await del('zzqa-a/rejected.jpg');
assert.equal(d.affectedRows ?? 0, 0, 'a rejected payment receipt is still evidence and cannot be deleted by its owner');
assert.equal(await rows('zzqa-a/rejected.jpg'), 1, 'the rejected receipt object remains');
console.log('rejected payment receipt -> delete refused, object remains');

/* (٥) الأدمن: سياسته زي ما هي */
await as('authenticated', ADMIN, 'boss@example.invalid');
assert.equal(await rows('zzqa-a/%'), 2, 'admin still sees the bucket');
d = await del('zzqa-a/accepted.jpg');
assert.equal(d.affectedRows ?? 0, 1, 'admin delete policy is unchanged and still works');
console.log('admin -> delete policy unchanged');

await reset();
RUN.finish();
console.log('billing orphan cleanup: all checks passed');
