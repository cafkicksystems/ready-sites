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
CREATE FUNCTION public.hours_owner_set(h jsonb) RETURNS boolean LANGUAGE sql IMMUTABLE AS
  $$select coalesce(jsonb_array_length(coalesce(h,'[]'::jsonb)) > 0, false)$$;
CREATE FUNCTION public.shop_paid_ok(p_slug text) RETURNS boolean LANGUAGE sql STABLE AS $$select true$$;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
`;

async function build(fnSql) {
  const db = new PGlite({ extensions: { pgcrypto } });
  await db.exec(SCHEMA);
  await db.exec(fnSql);
  await db.exec(`insert into shops(slug,handle,name,phone,address,hours,owner_user,theme) values
    ('zzqa-save','zzqa-save','محل','01012345678','شارع الفحص','١٠ - ٦','${OWNER}','{}'::jsonb)`);
  await db.exec(`insert into products(slug,name,price,image) values ('zzqa-save','قص',100,'https://example.invalid/a.jpg')`);
  await db.query(`select set_config('request.jwt.claim.sub',$1,false)`, [OWNER]);
  return db;
}
const one = async (db, sql, args = []) => Object.values((await db.query(sql, args)).rows[0] || {})[0];

const before = execSync('git show main:db/shop-save-empty-products.sql', { encoding: 'utf8' });
const after = readFileSync(new URL('../shop-save-empty-products.sql', import.meta.url), 'utf8');
const dbA = await build(before);
const dbB = await build(after);


/* الحالات الست + الانتقال، كلها بجلسة صاحب محل حقيقية على صفوف مؤقتة */
const setAddr = (db, patch) => db.query(`select public.shop_save($1,$2::jsonb,null)`, ['zzqa-save', JSON.stringify(patch)]);
const stamp = (db) => one(db, `select address_confirmed_at from shops where slug='zzqa-save'`);
const readyOf = (db) => one(db, `select public.shop_ready('zzqa-save') as v`);
const listed = async (db) => ((await db.query(`select public.shop_index() as j`)).rows[0].j || []).some(r => r.handle === 'zzqa-save');
const setRaw = (db, sql, args=[]) => db.query(sql, args);

await dbB.exec(readFileSync(new URL('../shop-onboarding.sql', import.meta.url), 'utf8'));
await dbB.exec(readFileSync(new URL('../shop-ready-payment-gate.sql', import.meta.url), 'utf8'));

/* (١) نص قالب زي ما هو، من غير تأكيد */
await setRaw(dbB, `update shops set address='شارع الهرم، الجيزة', address_confirmed_at=null, phone='01012345678', hours_struct='[{"d":0,"o":"10:00","c":"18:00","x":false}]'::jsonb where slug='zzqa-save'`);
await setRaw(dbB, `insert into products(slug,name,image) values ('zzqa-save','قص','https://example.invalid/z.jpg') on conflict do nothing`);
console.log('1 template, unconfirmed -> ready=' + await readyOf(dbB) + ' listed=' + await listed(dbB));
assert.equal(await readyOf(dbB), false, '1: template text, unconfirmed, is not ready');
assert.equal(await listed(dbB), false, '1: and is not in the index');

/* (٢) نفس النص، تأكيد صريح من غير تغيير */
await setAddr(dbB, { address: 'شارع الهرم، الجيزة', address_confirmed: 'شارع الهرم، الجيزة' });
console.log('2 template, explicitly confirmed -> stamp=' + (!!(await stamp(dbB))) + ' ready=' + await readyOf(dbB) + ' listed=' + await listed(dbB));
assert.ok(await stamp(dbB), '2: an explicit confirmation stamps even when the text did not change');
assert.equal(await readyOf(dbB), true, '2: and the shop is ready');
assert.equal(await listed(dbB), true, '2: and listed');

/* (٣) حفظ بيغيّر الرقم بس: مفيش ختم جديد، والختم القايم بيفضل */
const beforeStamp = await stamp(dbB);
await new Promise(r => setTimeout(r, 50));
await setAddr(dbB, { phone: '01098765432' });
console.log('3 phone-only save -> stamp unchanged=' + ((await stamp(dbB))?.getTime() === beforeStamp?.getTime()));
assert.equal((await stamp(dbB))?.getTime(), beforeStamp?.getTime(), '3: a save that does not touch the address keeps the confirmation as it was');

/* (٤) عنوان حقيقي بتأكيد */
await setAddr(dbB, { address: 'شارع التحرير، الدقي', address_confirmed: 'شارع التحرير، الدقي' });
console.log('4 real address, confirmed -> stamp=' + (!!(await stamp(dbB))) + ' ready=' + await readyOf(dbB));
assert.ok(await stamp(dbB), '4: stamped');
assert.equal(await readyOf(dbB), true, '4: ready');

/* (٥) عنوان حقيقي من غير تأكيد: مابيتختمش، بس مايتخفيش — نصه مش نص قالب */
await setAddr(dbB, { address: 'شارع ٩، المعادي' });
await setRaw(dbB, `update shops set address='شارع الاختبار ١٢، الجيزة' where slug='zzqa-save'`);
const stamp5 = await stamp(dbB);
console.log('5 real address, unconfirmed -> stamp=' + (!!stamp5) + ' ready=' + await readyOf(dbB));
assert.equal(stamp5, null, '5: no stamp');
assert.equal(await readyOf(dbB), true, '5: a good address is never hidden for lack of a tick');

/* (٦) علامة محفوظة من نص قديم: true مش تأكيد، والحفظ بيترفض بدل ما يختم نص جديد */
await dbB.query(`select set_config('request.jwt.claim.sub','',false)`);
const refused = await one(dbB, `select public.shop_save('zzqa-save',$1::jsonb,null)`, [JSON.stringify({ address: 'شارع الهرم، الجيزة', address_confirmed: true })]);
const stampAfterRefusal = await stamp(dbB);
console.log('6 refused save carrying the flag and template text -> returned=' + JSON.stringify(refused) + ' stamp=' + (!!stampAfterRefusal));
assert.equal(refused, false, '6: the save is refused');
assert.equal(stampAfterRefusal, null, '6: and nothing was stamped');
await dbB.query(`select set_config('request.jwt.claim.sub',$1,false)`, [OWNER]);

/* (٧) الانتقال: تأكيد عنوان حقيقي، بعدين استبداله بنص قالب من غير تأكيد */
await setRaw(dbB, `update shops set address='شارع التحرير، الدقي' where slug='zzqa-save'`);
await setAddr(dbB, { address: 'شارع التحرير، الدقي', address_confirmed: 'شارع التحرير، الدقي' });
assert.equal(await readyOf(dbB), true, '7: confirmed real address is ready');
assert.equal(await listed(dbB), true, '7: and listed');
await setAddr(dbB, { address: 'شارع الهرم، الجيزة' });
console.log('7 after replacing it with template text, unconfirmed -> stamp=' + (!!(await stamp(dbB))) + ' ready=' + await readyOf(dbB) + ' listed=' + await listed(dbB));
assert.equal(await stamp(dbB), null, '7: the old confirmation is cleared when the address changes without one');
assert.equal(await readyOf(dbB), false, '7: the shop drops out of readiness');
assert.equal(await listed(dbB), false, '7: and out of the index');

/* (٨) تأكيد بنص عنوان تاني (العلامة القديمة اتنقلت بنص مختلف) — بيترفض، والختم مايتغيّرش */
await setRaw(dbB, `update shops set address='شارع التحرير، الدقي', address_confirmed_at=now(), address_confirmed_value='شارع التحرير، الدقي' where slug='zzqa-save'`);
const mism = await one(dbB, `select public.shop_save('zzqa-save',$1::jsonb,null)`, [JSON.stringify({ address: 'شارع الهرم، الجيزة', address_confirmed: 'شارع التحرير، الدقي' })]);
const stamp8 = await one(dbB, `select address_confirmed_value from shops where slug='zzqa-save'`);
console.log('8 confirmation carrying a different address -> returned=' + JSON.stringify(mism) + ' confirmed_value=' + JSON.stringify(stamp8) + ' ready=' + await readyOf(dbB));
assert.equal(mism, false, '8: a confirmation for another value is refused');
assert.equal(stamp8, 'شارع التحرير، الدقي', '8: and the stamp still points at the text it was given for');

/* (٩) ختم على نص، والنص اتغيّر بعده من غير حفظ: الختم مابيشهدش للنص الجديد */
await setRaw(dbB, `update shops set address='شارع الهرم، الجيزة' where slug='zzqa-save'`);
console.log('9 stamp on one value, template text written behind it -> ready=' + await readyOf(dbB));
assert.equal(await readyOf(dbB), false, '9: a stamp bound to another value does not vouch for new text');

/* (١٠) صف قديم: ختم من غير قيمة محفوظة — بيتحسب على النص الحالي، عشان مفيش محل يتخفي */
await setRaw(dbB, `update shops set address='شارع الهرم، الجيزة', address_confirmed_value=null where slug='zzqa-save'`);
console.log('10 legacy stamp with no stored value -> ready=' + await readyOf(dbB));
assert.equal(await readyOf(dbB), true, '10: a stamp from before the value column keeps counting');

console.log('address confirmation: explicit, bound to the value, cleared when the value changes without it.');
await dbA.close(); await dbB.close();
RUN.finish();
