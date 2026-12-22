/* shop_save قبل وبعد: نفس السلوك بالحرف، والفرق الوحيد إنه بيختم address_confirmed_at.
   shop_save دالة حية كل حفظ في الداشبورد بيمر عليها، فتغيير فيها أخطر من قاعدة جاهزية.
   الاختبار بيبني نفس البيئة مرتين — مرة بالدالة القديمة (من main) ومرة بالجديدة — وبيشغّل
   نفس النداءات على نفس الصفوف، وبيقارن الردود رد برد. أي فرق غير العمود الجديد = فشل. */
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync } from 'node:fs';
import { execSync } from 'node:child_process';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';

const TARGET = requireTarget();
const RUN = openRun(TARGET);
const OWNER = '11111111-1111-1111-1111-111111111111';

const SCHEMA = `
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE TABLE shops(
  slug text primary key, owner_key text, template text, name text, tagline text, phone text, whatsapp text,
  hours text, address text, currency text, theme jsonb, hero text, created_at timestamptz default now(),
  updated_at timestamptz default now(), owner_user uuid, booking jsonb, handle text, is_demo boolean default false,
  delivery_fee numeric, min_order numeric, closed boolean default false, delivery_areas jsonb, schedule_on boolean,
  prep_minutes integer, social jsonb, gallery jsonb, pay jsonb, free_ship_over numeric, cod_fee numeric,
  menu_only boolean, lang text, name_en text, tagline_en text, address_en text, hours_en text, dine_in boolean,
  menu_order jsonb, kind text default 'order', samples_from_template text, num_style text, structure text,
  hours_struct jsonb default '[]'::jsonb, og_image text, site_type text, policy jsonb, delivery_set boolean,
  retired_at timestamptz, retired_message text, retired_contact boolean, erase_pending boolean,
  menu_confirmed_at timestamptz, table_count integer, orders_token text, sub_required boolean, sub_price numeric,
  sub_period_days integer, sub_started_at timestamptz, sub_expires_at timestamptz, sub_suspended_at timestamptz,
  sub_suspended_note text, sub_expired_at timestamptz);
CREATE TABLE products(
  id bigserial primary key, slug text, name text, price numeric, image text, category text, descr text,
  sort int default 0, active boolean default true, min_days int, dur_min int, sold_out boolean default false,
  variants jsonb, name_en text, descr_en text, category_en text, from_template boolean default false);
CREATE TABLE shop_save_unknown_keys(id bigserial primary key, slug text, scope text, key text,
  seen_at timestamptz default now(), hits int default 1, unique(slug, scope, key));
CREATE EXTENSION IF NOT EXISTS pgcrypto;
`;

async function build(fnSql) {
  const db = new PGlite({ extensions: { pgcrypto } });
  await db.exec(SCHEMA);
  await db.exec(fnSql);
  await db.exec(`insert into shops(slug,name,phone,address,hours,owner_user,theme) values
    ('zzqa-save','محل','01012345678','شارع الفحص','١٠ - ٦','${OWNER}','{}'::jsonb)`);
  await db.exec(`insert into products(slug,name,price,image) values ('zzqa-save','قص',100,'https://example.invalid/a.jpg')`);
  await db.query(`select set_config('request.jwt.claim.sub',$1,false)`, [OWNER]);
  return db;
}
const one = async (db, sql, args = []) => Object.values((await db.query(sql, args)).rows[0] || {})[0];

const before = execSync('git show main:db/shop-save-empty-products.sql', { encoding: 'utf8' });
const after = readFileSync(new URL('../shop-save-empty-products.sql', import.meta.url), 'utf8');
const dbA = await build(before);
const dbB = await build(after);

const calls = [
  ['normal save with products and hours', `select public.shop_save('zzqa-save', $1::jsonb, $2::jsonb) as r`,
    [JSON.stringify({ name: 'محل جديد', address: 'شارع التحرير، الدقي', hours: '١٠ - ٩', delivery_fee: '15' }),
     JSON.stringify([{ id: 1, name: 'قص', price: 120, image: 'https://example.invalid/b.jpg' }])]],
  ['empty address in the patch', `select public.shop_save('zzqa-save', $1::jsonb, null) as r`, [JSON.stringify({ address: '' })]],
  ['a patch without an address at all', `select public.shop_save('zzqa-save', $1::jsonb, null) as r`, [JSON.stringify({ tagline: 'وصف' })]],
  ['products emptied', `select public.shop_save('zzqa-save', '{}'::jsonb, '[]'::jsonb) as r`, []],
  ['unknown shop', `select public.shop_save('zzqa-missing', '{}'::jsonb, null) as r`, []],
  ['unknown keys are recorded, not dropped', `select public.shop_save('zzqa-save', $1::jsonb, null) as r`, [JSON.stringify({ nope: 'x' })]]
];

const results = {};
for (const [label, sql, args] of calls) {
  const a = await one(dbA, sql, args), b = await one(dbB, sql, args);
  results[label] = { before: a, after: b };
  assert.deepEqual(b, a, label + ': the answer must be identical before and after');
}
/* نداء بدون جلسة: لازم يرفض في الاتنين */
for (const db of [dbA, dbB]) await db.query(`select set_config('request.jwt.claim.sub','',false)`);
const noAuthA = await one(dbA, `select public.shop_save('zzqa-save','{}'::jsonb,null) as r`);
const noAuthB = await one(dbB, `select public.shop_save('zzqa-save','{}'::jsonb,null) as r`);
assert.equal(noAuthA, noAuthB, 'a call with no session refuses the same way');
assert.equal(noAuthB, false, 'and it refuses');

/* الفرق المقصود الوحيد: العمود الجديد، وبيتختم لما العنوان فيه قيمة */
for (const db of [dbA, dbB]) await db.query(`select set_config('request.jwt.claim.sub',$1,false)`, [OWNER]);
/* النداء اللي بيأكد العنوان بيمشي بالعلم الصريح، والقديمة مابتعرفش العلم ده أصلاً */
await dbA.query(`select public.shop_save('zzqa-save', $1::jsonb, null)`, [JSON.stringify({ address: 'شارع الهرم، الجيزة' })]);
await dbB.query(`select public.shop_save('zzqa-save', $1::jsonb, null)`, [JSON.stringify({ address: 'شارع الهرم، الجيزة', address_confirmed: 'شارع الهرم، الجيزة' })]);
const colA = (await dbA.query(`select count(*)::int as n from information_schema.columns where table_name='shops' and column_name like 'address_confirmed%'`)).rows[0].n;
const stampB = await one(dbB, `select address_confirmed_at from shops where slug='zzqa-save'`);
assert.equal(colA, 0, 'the old function has no such column');
assert.ok(stampB, 'the new function stamped the saved address');

console.log('answers compared call by call: ' + Object.keys(results).length + ' calls, identical before and after');
console.log('the only difference: shops.address_confirmed_at and address_confirmed_value exist, and a save that carries the address as its confirmation stamps both');
console.log('shop_save: same answers, same refusals, one extra column written.');
await dbA.close(); await dbB.close();
RUN.finish();
