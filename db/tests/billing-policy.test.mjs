/* سياسات دلو الفواتير كانت بتقرا public.shops على طول، والدور authenticated
   مالوش صلاحية على الجدول ده في الإنتاج، فكل رفع إيصال بيرجع
   permission denied for table shops. الاختبار ده بيعيد إنتاج الغلط على قاعدة
   مؤقتة، وبيطبّق التصليح، وبيتأكد من تلات هويات (صاحب المحل، حساب تاني داخل،
   وanon)، وبعدين بيشغّل مسار الدفع كامل فوق التصليح: القبول، ونفس الصورة،
   ونفس المرجع، والمرجع مايتطالبش مرتين. */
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

/* السياسات القديمة، زي ما هي في db/platform-billing.sql */
const OLD = `
drop policy if exists billing_insert_own_shop on storage.objects;
create policy billing_insert_own_shop on storage.objects for insert to authenticated
with check (
  bucket_id = 'billing'
  and exists (select 1 from public.shops s
              where s.slug = split_part(storage.objects.name, '/', 1) and s.owner_user = auth.uid())
  and lower(storage.extension(storage.objects.name)) in ('jpg','jpeg','png','webp')
);
drop policy if exists billing_read on storage.objects;
create policy billing_read on storage.objects for select to authenticated
using (
  bucket_id = 'billing' and (
    public.is_platform_admin()
    or exists (select 1 from public.shops s
               where s.slug = split_part(storage.objects.name, '/', 1) and s.owner_user = auth.uid())
  )
);
`;
await db.exec(OLD);

const as = async (role, sub, email) => {
  await db.exec('reset role');
  await db.exec(`select set_config('request.jwt.claim.sub', ${sub ? `'${sub}'` : "''"}, false),
                        set_config('request.jwt.claim.email', ${email ? `'${email}'` : "''"}, false)`);
  await db.exec(`set role ${role}`);
};
const reset = async () => { await db.exec('reset role'); };
const one = async (sql, args = []) => Object.values((await db.query(sql, args)).rows[0] || {})[0];
const insert = (name) => db.query(`insert into storage.objects(bucket_id, name) values ('billing', $1)`, [name]);

/* (١) الغلط الحالي: صاحب المحل نفسه مرفوض، والرسالة من الجدول مش من الملكية */
await as('authenticated', OWNER, 'owner@example.invalid');
let err = null;
try { await insert('zzqa-a/proof.jpg'); } catch (e) { err = e.message; }
assert.match(String(err), /permission denied for table shops/,
  'السياسة القديمة بترفض صاحب المحل برسالة permission denied — ده الغلط اللي في الإنتاج');
console.log('old policy, owner ->', String(err).split('\n')[0]);

/* (٢) التصليح */
const FIX = readFileSync(new URL('../billing-policy-owner.sql', import.meta.url), 'utf8');
await reset();
await db.exec(FIX);
await db.exec(FIX);   // التطبيق مرتين لازم يعدي

/* (٣) صاحب المحل: الصف بينزل */
await as('authenticated', OWNER, 'owner@example.invalid');
await insert('zzqa-a/proof.jpg');
assert.equal(await one(`select count(*) from storage.objects where name='zzqa-a/proof.jpg'`), 1, 'owner insert lands');
console.log('owner insert -> row landed');

/* (٤) حساب تاني داخل: ممنوع على نفس المحل */
await as('authenticated', OTHER, 'other@example.invalid');
err = null;
try { await insert('zzqa-a/other.jpg'); } catch (e) { err = e.message; }
assert.match(String(err), /row-level security/i, 'a different signed-in account is denied for that shop');
assert.equal(await one(`select count(*) from storage.objects where bucket_id='billing'`), 0, 'the other account reads nothing');
console.log('other signed-in account ->', String(err).split('\n')[0]);

/* (٥) anon: ممنوع */
await as('anon', null, null);
err = null;
try { await insert('zzqa-a/anon.jpg'); } catch (e) { err = e.message; }
assert.ok(/row-level security|permission denied/i.test(String(err)), 'anonymous caller is denied');
console.log('anon ->', String(err).split('\n')[0]);

/* (٦) الأدمن: بيقرا، ومش بيرفع باسم حد */
await as('authenticated', ADMIN, 'boss@example.invalid');
assert.equal(await one(`select count(*) from storage.objects where bucket_id='billing'`), 1, 'admin reads the bucket');

/* (٧) مسار الدفع كامل فوق التصليح */
await reset();
const MONEY = readFileSync(new URL('../partner-money-path.sql', import.meta.url), 'utf8');
await db.exec(MONEY);
await db.exec(MONEY);
await as('authenticated', OWNER, 'owner@example.invalid');
const sig = async (hash, ref, phone, ts) => one(`select private.proof_sig('zzqa-a',$1,$2,$3,$4)`, [hash, ref, phone, ts]);
const ts = Math.floor(Date.now() / 1000);
const H1 = 'a'.repeat(64), H2 = 'b'.repeat(64);
/* التوقيع بيتحسب من بره الدور (زي ما السيرفر بيعمله)، والكتابة بتتم بدور صاحب المحل */
const send = async (hash, ref, phone, path = 'zzqa-a/proof.jpg') => {
  await reset();
  const signature = await sig(hash, ref, phone, ts);
  await as('authenticated', OWNER, 'owner@example.invalid');
  return one(`select public.shop_payment_create('zzqa-a','instapay',$1,'',$2,$3,$4,1234,$5,$6)`,
             [path, ref, phone, hash, ts, signature]);
};
assert.equal((await send(H1, 'TRX12345', '01099990000')).ok, true, 'receipt accepted');
assert.equal((await send(H1, 'TRX99999', '01099990000')).error, 'replay', 'same image refused');
assert.equal((await send(H2, 'TRX12345', '01099990000')).error, 'ref_used', 'same reference, different image, refused');
await reset();
assert.equal(await one(`select count(*) from shop_payments`), 1, 'one transfer claimed once');
console.log('money path on the fix -> accept, replay, ref_used, single claim all as expected');

await reset();
RUN.finish();
console.log('billing policy: all checks passed');
