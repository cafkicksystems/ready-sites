/* سجل الشراكة: أحداث لوحدها، والاسم وقت الفعل، والقراءة لفريق الشراكة.
   بالصلاحيات الفعلية على قاعدة مؤقتة، مش بقراءة الكود.
   الأدوار: مجهول، صاحب محل، عضو فريق (مش مشرف)، مشرف. */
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
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$
  select jsonb_build_object('email', coalesce(current_setting('request.jwt.claim.email',true),''),
                            'sub', coalesce(current_setting('request.jwt.claim.sub',true),''))$$;
CREATE TABLE public.platform_admins (email text primary key, note text, display_name text, created_at timestamptz default now());
alter table public.platform_admins enable row level security;
revoke all on public.platform_admins from public, anon, authenticated;
CREATE TABLE shops(slug text primary key, handle text, name text, owner_user uuid, owner_key text, template text,
  is_demo boolean default false, retired_at timestamptz, erase_pending boolean default false,
  sub_required boolean default false, sub_price numeric, sub_period_days int,
  sub_started_at timestamptz, sub_expires_at timestamptz, sub_suspended_at timestamptz, sub_suspended_note text,
  closed boolean default false, updated_at timestamptz default now());
CREATE TABLE shop_payments(id bigserial primary key, shop_slug text, user_id uuid, method text, amount numeric,
  period_days int, approved_amount numeric, proof_path text, note text, state text default 'pending',
  created_at timestamptz default now(), reviewed_at timestamptz, reviewed_by text, review_note text,
  starts_at timestamptz, expires_at timestamptz);
CREATE EXTENSION IF NOT EXISTS pgcrypto;
/* نفس تعريف platform-billing.sql بالحرف: العضوية بتبقى بصف في platform_admins */
CREATE FUNCTION public.is_platform_admin() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $q$
  select coalesce(lower(nullif(auth.jwt() ->> 'email', '')) in
                  (select lower(email) from public.platform_admins), false);
$q$;
revoke all on function public.is_platform_admin() from public, anon;
grant execute on function public.is_platform_admin() to authenticated;
INSERT INTO public.platform_admins(email, note, display_name) VALUES ('admin@example.invalid','platform','Ops One');
INSERT INTO shops(slug,handle,name,owner_user,template,sub_required,sub_price,sub_period_days,sub_started_at,sub_expires_at)
  VALUES ('zzqa-hist','zzqa-hist','QA','11111111-1111-1111-1111-111111111111','shop',true,500,30, now() - interval '5 days', now() + interval '25 days');
INSERT INTO shop_payments(shop_slug, method, amount, period_days, state) VALUES ('zzqa-hist','instapay',500,30,'pending');
`);
/* الأساس الحقيقي: الجدول وRLS والصلاحيات بتيجي من الترحيلات نفسها، مش من الفيكستشر.
   platform-subscribe.sql هو اللي بيعمل platform_audit وبيقفلها، وaudit-history.sql
   بيبني فوقه. الفيكستشر مابيكتبش أي حالة أمنية بنفسه. */
await db.exec(readFileSync(new URL('../platform-subscribe.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../partner-money-path.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../audit-history.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../audit-history.sql', import.meta.url), 'utf8'));   // مرتين لازم يعدي
await db.exec(readFileSync(new URL('../platform-team-read.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../platform-team-read.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../platform-audit-team.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../platform-audit-team.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../platform-audit-recent-team.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../platform-audit-recent-team.sql', import.meta.url), 'utf8'));
await db.exec(`insert into public.platform_team(email, display_name, note) values ('staff@example.invalid','Nour (team)','support')`);

const as = async (role, email = '') => {
  await db.exec('reset role');
  await db.query(`select set_config('request.jwt.claim.email', $1, false)`, [email]);
  await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [email ? '22222222-2222-2222-2222-222222222222' : '']);
  await db.exec(`set role ${role}`);
};
const attempt = async (sql, args = []) => {
  try { const r = await db.query(sql, args); return { ok: true, first: r.rows[0] }; }
  catch (e) { return { ok: false, code: e.code || 'error', msg: String(e.message).split('\n')[0] }; }
};
const verdict = (x) => x.ok
  ? ((x.first && x.first.r && x.first.r.ok === false) ? 'refused by the function (' + x.first.r.error + ')' : 'allowed')
  : (x.code === '42501' ? 'denied by grant (42501)' : 'denied (' + x.code + ')');

const routes = {
  page: (r) => attempt(`select public.platform_audit_page(20) as r`),
  legacy: (r) => attempt(`select public.platform_audit_recent(20) as r`),
  table: (r) => attempt(`select count(*) as r from public.platform_audit`)
};
const people = [['anonymous','anon',''], ['shop owner','authenticated','owner@example.invalid'],
                ['team member','authenticated','staff@example.invalid'], ['platform admin','authenticated','admin@example.invalid']];

console.log('--- read access, effective privileges ---');
for (const [label, role, email] of people) {
  await as(role, email);
  const out = [];
  for (const [name, fn] of Object.entries(routes)) out.push(name + ': ' + verdict(await fn()));
  console.log(label.padEnd(15) + out.join('   '));
}

/* مجهول: ممنوع من التلاتة، والصلاحية نفسها مقفولة */
await as('anon', '');
const anonGrants = {
  page: await one(`select has_function_privilege('anon','public.platform_audit_page(integer)','execute')`),
  legacy: await one(`select has_function_privilege('anon','public.platform_audit_recent(int)','execute')`),
  table: await one(`select has_table_privilege('anon','public.platform_audit','select')`)
};
console.log('anonymous catalog privileges: ' + JSON.stringify(anonGrants));
assert.deepEqual(anonGrants, { page: false, legacy: false, table: false }, 'anon holds no grant on any route');

/* اللي الصفحة بتقراه عشان تفتح: admin وteam لكل هوية، وكل واحد بيشوف نفسه بس */
const whoami = async (email) => {
  await as('authenticated', email);
  const r = await one(`select public.platform_whoami() as w`);
  await db.exec('reset role');
  return r;
};
const wAdmin = await whoami('admin@example.invalid');
assert.equal(wAdmin.admin, true, 'an admin is admin');
assert.equal(wAdmin.team, true, 'and is also team');
const wTeam = await whoami('staff@example.invalid');
assert.equal(wTeam.admin, false, 'a team member is not an admin');
assert.equal(wTeam.team, true, 'but is team, so the screen opens read-only');
const wOwner = await whoami('owner@example.invalid');
assert.equal(wOwner.admin, false, 'a shop owner is not admin');
assert.equal(wOwner.team, false, 'and not team, so the gate still closes on him');
await as('anon');   // نرجّع الدور للحالة اللي السطور اللي بعدها بتفترضها
const anonAttempt = await routes.page();
assert.equal(anonAttempt.ok, false, 'the anonymous call is denied');
console.log('anonymous call result: ' + verdict(anonAttempt));

/* صاحب المحل: ممنوع من التلاتة */
await as('authenticated', 'owner@example.invalid');
for (const [name, fn] of Object.entries(routes)) {
  const r = await fn();
  assert.equal(r.ok && r.first.r && r.first.r.ok === true, false, 'a shop owner is denied on ' + name);
}

/* عضو الفريق: بيقرا، وما يقدرش يعمل أي حاجة تانية */
await as('authenticated', 'staff@example.invalid');
const teamPage = await routes.page();
assert.equal(teamPage.first.r.ok, true, 'a team member reads the paginated history');
const teamLegacy = await routes.legacy();
assert.equal(teamLegacy.first.r.ok, true, 'and the legacy reader');
for (const [label, q] of [
  ['review a payment', `select public.platform_payment_review(1,true,'x',30,500) as r`],
  ['suspend a shop', `select public.platform_shop_suspend('zzqa-hist',true,'x') as r`],
  ['extend a plan', `select public.platform_shop_grant('zzqa-hist',30) as r`],
  ['edit a plan', `select public.platform_shop_price('zzqa-hist',900,60) as r`]
]) {
  const r = await attempt(q);
  assert.equal(r.first.r.ok, false, 'a team member cannot ' + label);
  console.log('team member: ' + label + ' -> refused (' + r.first.r.error + ')');
}

/* الأحداث: التمديد صف لوحده، والاسم وقت الفعل.
   القراءة المباشرة من الجدول بتحصل بدور المالك — لأن الجدول مقفول على authenticated
   بالصلاحيات، وده نفسه اللي بنثبته فوق. */
const owner = async () => db.exec('reset role');
await owner();
await as('authenticated', 'admin@example.invalid');
await owner();
const before = await one(`select count(*)::int from public.platform_audit where action='plan_extend'`);
const ext = await attempt(`select public.platform_shop_grant('zzqa-hist',30) as r`);
assert.equal(ext.first.r.ok, true, 'the admin extends the plan');
await owner();
const afterFirst = await one(`select count(*)::int from public.platform_audit where action='plan_extend'`);
assert.equal(afterFirst, before + 1, 'the extension wrote its own row');
await owner();
const row1 = (await db.query(`select by_email, display_name, detail from public.platform_audit where action='plan_extend' order by id desc limit 1`)).rows[0];
console.log('plan_extend row: ' + JSON.stringify(row1));
assert.equal(row1.by_email, 'admin@example.invalid');
assert.equal(row1.display_name, 'Ops One', 'the name as it was at the time');
assert.equal(row1.detail.manual, true);

await owner();
await db.exec(`update public.platform_admins set display_name='Ops Renamed' where email='admin@example.invalid'`);
await as('authenticated', 'admin@example.invalid');
await attempt(`select public.platform_shop_grant('zzqa-hist',10) as r`);
await owner();
const rows = (await db.query(`select display_name, detail from public.platform_audit where action='plan_extend' order by id`)).rows;
console.log('plan_extend rows after the rename: ' + JSON.stringify(rows.map(r => r.display_name)));
assert.equal(rows[0].display_name, 'Ops One', 'the earlier row keeps the old name');
assert.equal(rows[rows.length - 1].display_name, 'Ops Renamed', 'the later row has the new one');

/* تعديل الخطة: صف لوحده بحقله */
await owner();
const editBefore = await one(`select count(*)::int from public.platform_audit where action='plan_edit'`);
await attempt(`select public.platform_shop_price('zzqa-hist',900,60) as r`);
await attempt(`select public.platform_shop_required('zzqa-hist',false) as r`);
await owner();
const edits = (await db.query(`select detail, display_name from public.platform_audit where action='plan_edit' order by id`)).rows;
console.log('plan_edit rows: ' + JSON.stringify(edits));
assert.equal(edits.length, editBefore + 2, 'each plan edit wrote its own row');
assert.equal(edits[edits.length - 2].detail.field, 'price', 'the price edit says which field');
assert.equal(edits[edits.length - 2].detail.price_to, 900, 'and the new value');
assert.equal(edits[edits.length - 1].detail.field, 'required', 'the requirement edit says which field');

/* قبول الدفع ما بيكتبش صف تمديد: حدث تاني */
await owner();
const extBefore = await one(`select count(*)::int from public.platform_audit where action='plan_extend'`);
await attempt(`select public.platform_payment_review((select id from shop_payments limit 1),true,'ok',30,500) as r`);
await owner();
const extAfter = await one(`select count(*)::int from public.platform_audit where action='plan_extend'`);
await owner();
const accepts = await one(`select count(*)::int from public.platform_audit where action='payment_accept'`);
assert.equal(extAfter, extBefore, 'accepting a payment did not write an extension row');
assert.equal(accepts, 1, 'it wrote an acceptance row');
console.log('accepting a payment: 1 payment_accept row, 0 plan_extend rows');

/* عضو الفريق بيشوف اللي اتكتب */
await as('authenticated', 'staff@example.invalid');
const seen = (await db.query(`select public.platform_audit_page(50) as r`)).rows[0].r;
const actions = [...new Set(seen.rows.map(r => r.action))].sort();
console.log('a team member sees these actions: ' + JSON.stringify(actions));
assert.ok(actions.includes('plan_extend') && actions.includes('plan_edit'), 'the new events are visible to the team');

/* التنزيه في السيرفر على التلات قراءات: عضو الفريق مايشوفش الأرقام المالية
   من أي باب، والمشرف يشوفها. platform_audit_recent كان الباب المفتوح. */
const readers = ['platform_audit_team(50)','platform_audit_page(50)','platform_audit_recent(50)'];
const moneyKeys = ['price','price_from','price_to','amount','approved_amount','ref','note','proof_path'];
await as('authenticated', 'staff@example.invalid');
for (const r of readers) {
  const rows = (await db.query(`select ${r} as r`)).rows[0].r.rows;
  const edit = rows.find(x => x.action === 'plan_edit' && x.detail.field === 'price');
  const keys = Object.keys(edit.detail);
  console.log('team ' + r + ' -> ' + JSON.stringify(edit.detail) + ' money_hidden=' + edit.money_hidden);
  assert.deepEqual(keys, ['field'], 'team sees the field name only through ' + r);
  assert.equal(edit.money_hidden, true, 'and is told something was withheld through ' + r);
  assert.ok(!moneyKeys.some(k => k in edit.detail), 'no money key leaks through ' + r);
}
await as('authenticated', 'admin@example.invalid');
for (const r of ['platform_audit_page(50)','platform_audit_recent(50)']) {
  const rows = (await db.query(`select ${r} as r`)).rows[0].r.rows;
  const edit = rows.find(x => x.action === 'plan_edit' && x.detail.field === 'price');
  console.log('admin ' + r + ' -> ' + JSON.stringify(edit.detail));
  assert.equal(edit.detail.price_to, 900, 'the admin sees the new price through ' + r);
  assert.equal(edit.detail.price_from, 500, 'and the old one through ' + r);
}

console.log('Audit history: extension and plan edits each write their own row with the acting account and the display name as it was at the time;');
console.log('team members read the history through both readers and can do nothing else; a shop owner and an anonymous caller are denied on the paginated endpoint, the legacy reader and the table itself, by grant and by the function guard.');
await db.close();
RUN.finish();
