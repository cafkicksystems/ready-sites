/* الحراس اللي شهاب طلب إثباتهم:
   ١) نسخة shop_payment_create من غير توقيع بتتشال من القاعدة نفسها، وفاضل واحدة بس.
   ٢) سجل الانتهاء بيسجّل اللي اتغيّر في التشغيل ده بس.
   ٣) حد الرفع على السيرفر، وردّه.
   ٤) فحص ما قبل النشر بيسمّي اللي ناقص.
   كل ده على قاعدة مؤقتة؛ النسخة القديمة بتتعمل هنا عشان نثبت إن الترحيل بيشيلها،
   وعمرنا ما بننادي عليها. */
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
/* دور النشر من الخطة: الترحيل بيتطبّق بدور المالك (postgres في Supabase)، والـAPI
   بتشتغل بـservice_role. الاتنين بيتعملوا هنا، وكمان دور مالوش أي صلاحية زيادة
   عن الافتراضي عشان نثبت إنه مرفوض. */
CREATE ROLE service_role;
CREATE ROLE zzqa_public_only;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$select jsonb_build_object('email', coalesce(current_setting('request.jwt.claim.email',true),''))$$;
CREATE TABLE platform_admins(email text primary key, note text, created_at timestamptz default now());
CREATE TABLE platform_audit(id bigserial primary key, at timestamptz default now(), by_email text, display_name text, action text, shop_slug text, detail jsonb);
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

/* قاعدة قايمة من قبل: النسختين القديمتين موجودتين فعلاً — الأصلية بأربع أرجومنتس
   (اللي كانت في الكتالوج بعد الحادثة) والتمانيات بدون توقيع. بنعملهم هنا، وبعدين
   بنطبّق الترحيل ونشوف بيشيلهم ولا لأ. */
CREATE FUNCTION public.shop_payment_create(p_slug text, p_method text, p_proof_path text, p_note text)
RETURNS jsonb LANGUAGE sql AS $$ select jsonb_build_object('ok', false, 'error', 'legacy-four') $$;
CREATE FUNCTION public.shop_payment_create(p_slug text, p_method text, p_proof_path text, p_note text,
  p_ref text, p_phone text, p_sha256 text, p_bytes integer)
RETURNS jsonb LANGUAGE sql AS $$ select jsonb_build_object('ok', false, 'error', 'legacy-eight') $$;
CREATE FUNCTION public.shop_payment_create(p_slug text, p_method text, p_proof_path text)
RETURNS jsonb LANGUAGE sql AS $$ select jsonb_build_object('ok', false, 'legacy-three') $$;
`);
const beforeRows = (await db.query(`select p.pronargs::int as n from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
  where ns.nspname='public' and p.proname='shop_payment_create' order by p.pronargs`)).rows.map(r => r.n);
console.log('shop_payment_create in the old database: ' + JSON.stringify(beforeRows));
assert.deepEqual(beforeRows, [3, 4, 8], 'the old database starts with three legacy overloads');

await db.exec(readFileSync(new URL('../partner-money-path.sql', import.meta.url), 'utf8'));

/* ١) الكتالوج: واحدة بس، وبالتوقيع */
const defs = (await db.query(`select p.pronargs::int as n, p.prosrc as src
  from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
  where ns.nspname='public' and p.proname='shop_payment_create' order by p.pronargs`)).rows;
console.log('shop_payment_create definitions after the migration: ' + JSON.stringify(defs.map(d => d.n)));
assert.equal(defs.length, 1, 'exactly one definition remains');
assert.equal(defs[0].n, 10, 'and it is the one that takes the signature');
assert.match(defs[0].src, /proof_sig/, 'the remaining one verifies the signature');
assert.equal((await one(`select count(*)::int from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
  where ns.nspname='public' and p.proname='shop_payment_create' and p.pronargs <> 10`)), 0,
  'no overload other than the signed one survives, whatever its signature was');

/* الصلاحيات الفعلية: anon ما يقدرش ينفّذ أي نسخة، والمسجّل يقدر ينفّذ الموقّعة بس */
const anonExec = await one(`select count(*)::int from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
  where ns.nspname='public' and p.proname='shop_payment_create' and has_function_privilege('anon', p.oid, 'execute')`);
const authExec = await one(`select count(*)::int from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
  where ns.nspname='public' and p.proname='shop_payment_create' and has_function_privilege('authenticated', p.oid, 'execute')`);
console.log('effective execute rights — anon: ' + anonExec + ', authenticated: ' + authExec);
assert.equal(anonExec, 0, 'anon cannot execute it directly');
assert.equal(authExec, 1, 'authenticated can execute exactly one definition');

/* ٢) سجل الانتهاء: التشغيل التاني ما بيكتبش أحداث مش حصلت */
await db.exec(`insert into shops(slug,handle,name,owner_user,template,sub_required,sub_price,sub_period_days,sub_started_at,sub_expires_at)
  values ('zzqa-exp1','zzqa-exp1','e1','11111111-1111-1111-1111-111111111111','shop',true,500,30, now() - interval '40 days', now() - interval '1 day'),
         ('zzqa-exp2','zzqa-exp2','e2','11111111-1111-1111-1111-111111111111','shop',true,500,30, now() - interval '40 days', now() - interval '2 days'),
         ('zzqa-fine','zzqa-fine','ok','11111111-1111-1111-1111-111111111111','shop',true,500,30, now(), now() + interval '20 days')`);
const first = await one(`select public.platform_apply_expiry()`);
const afterFirst = await one(`select count(*)::int from platform_audit where action='plan_expired'`);
const second = await one(`select public.platform_apply_expiry()`);
const afterSecond = await one(`select count(*)::int from platform_audit where action='plan_expired'`);
console.log('expiry: first run stopped ' + first + ' shop(s), audit rows ' + afterFirst +
            '; second run stopped ' + second + ', audit rows ' + afterSecond);
assert.equal(first, 2, 'two plans had run out');
assert.equal(afterFirst, 2, 'two audit rows, one per shop that actually changed');
assert.equal(second, 0, 'the second run changes nothing');
assert.equal(afterSecond, 2, 'and writes nothing: the log holds events, not inspections');

/* ٣) حد الرفع */
await db.exec(`select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false)`);
const gate = async (slug, ip = '') => one(`select public.payment_upload_gate($1,$2)`, [slug, ip]);
const results = [];
for (let i = 0; i < 7; i++) results.push((await gate('zzqa-exp1', 'ip-a')).ok);
console.log('upload gate, seven attempts on one shop: ' + JSON.stringify(results));
assert.deepEqual(results.slice(0, 6), [true, true, true, true, true, true], 'six uploads are allowed');
const blocked = await gate('zzqa-exp1', 'ip-a');
assert.equal(blocked.ok, false, 'the seventh is refused');
assert.equal(blocked.error, 'busy');
assert.equal(blocked.retry_after, 600, 'and the caller is told when to come back');
assert.equal(blocked.limit, 6, 'and what the limit is');
assert.equal((await gate('zzqa-exp2', 'ip-b')).ok, true, 'another shop is unaffected');
/* حد الـIP: ٢٠ في الساعة على كل المحلات. بنعمل ٥ محلات و٤ محاولات لكل واحد = ٢٠،
   وبعدين محاولة على محل تاني بنفس الـIP لازم تتقفل بحد الساعة. */
await db.exec(`insert into shops(slug,handle,name,owner_user,template,sub_required,sub_price,sub_period_days)
  select 'zzqa-ip'||i, 'zzqa-ip'||i, 'ip'||i, '11111111-1111-1111-1111-111111111111', 'shop', true, 500, 30
  from generate_series(1,5) i`);
const ipResults = [];
for (let shop = 1; shop <= 4; shop++) for (let i = 0; i < 5; i++) ipResults.push((await gate('zzqa-ip' + shop, 'ip-zz')).ok);
assert.equal(ipResults.filter(Boolean).length, 20, 'twenty uploads across shops on one IP are allowed');
const ipBlocked = await gate('zzqa-ip5', 'ip-zz');
assert.equal(ipBlocked.ok, false, 'the twenty-first on that IP is refused');
assert.equal(ipBlocked.window, '1 hour', 'the IP window is an hour');
assert.equal(ipBlocked.limit, 20, 'and its limit is named');
console.log('upload gate: six per shop per ten minutes and twenty per IP per hour; refusals carry retry_after (600 / 3600) and the limit that was hit');

/* ٤) فحص ما قبل النشر بيسّمّي الناقص */
const pre = await one(`select public.deploy_preflight()`);
const names = (pre.checks || []).map(c => c.name + '=' + (c.ok ? 'ok' : 'FAIL'));
console.log('deploy preflight: ' + JSON.stringify(names));
const failed = (pre.checks || []).filter(c => !c.ok).map(c => c.name);
assert.deepEqual(failed, ['pg_cron'], 'the only failing check here is pg_cron, and it is named');
assert.equal((pre.checks || []).find(c => c.name === 'payment_create_single_signed').ok, true, 'one signed definition');
assert.equal((pre.checks || []).find(c => c.name === 'payment_create_unsigned_absent').ok, true, 'no unsigned definition');
assert.equal((pre.checks || []).find(c => c.name === 'unique_indexes').ok, true, 'the unique indexes exist');
assert.equal((pre.checks || []).find(c => c.name === 'proof_secret').ok, true, 'the signing secret exists');

/* صلاحيات الفحص الفعلية: المصفوفة كلها، مش نصها.
   دور النشر = دور المالك اللي بيطبّق الترحيل (postgres في Supabase)، وservice_role
   للـAPI. الاتنين مسموحين؛ anon و authenticated والدور اللي مالوش صلاحية زيادة مرفوضين. */
const preExec = async (role) => one(`select has_function_privilege($1, p.oid, 'execute') from pg_proc p
  join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='deploy_preflight'`, [role]);
const matrix = {
  anon: await preExec('anon'),
  authenticated: await preExec('authenticated'),
  zzqa_public_only: await preExec('zzqa_public_only'),
  service_role: await preExec('service_role'),
  owner: await one(`select has_function_privilege(current_user, p.oid, 'execute') from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname='deploy_preflight'`)
};
console.log('deploy_preflight effective execute rights: ' + JSON.stringify(matrix));
assert.equal(matrix.anon, false, 'anon is refused');
assert.equal(matrix.authenticated, false, 'authenticated is refused');
assert.equal(matrix.zzqa_public_only, false, 'a role with only default privileges is refused');
assert.equal(matrix.service_role, true, 'service_role, the API deploy role, is allowed');
assert.equal(matrix.owner, true, 'the role that applies the migration is allowed');

console.log('Payment guards: one signed shop_payment_create and no unsigned one, verified from the catalog and from effective grants;');
console.log('the expiry audit records only shops that changed in that run; the upload gate refuses with a named limit and a retry time;');
console.log('the deploy preflight names the one thing missing here (pg_cron) instead of failing anonymously.');
await db.close();
RUN.finish();
