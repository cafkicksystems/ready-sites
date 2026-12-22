/* قائمة التجهيز ومعنى «جاهز» في مكان واحد.
   الاختبار بيثبت: الرقم والعنوان بيتفحصوا صح (عربي، إنجليزي، أرقام بس، نص القالب)،
   shop_ready هي المصدر الوحيد، shop_index مابيفهرسش غير الجاهز، وshop_onboarding
   بيقول لصاحب المحل ناقصه إيه — ومابيفتحش لحد تاني.
   ملاحظة حدود: مفيش هنا أي فحص على قدرة محل شغال يستقبل أوردرات أو حجوزات. */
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
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS $$
  select jsonb_build_object('email', coalesce(current_setting('request.jwt.claim.email',true),''),
                            'sub', coalesce(current_setting('request.jwt.claim.sub',true),''))$$;
CREATE TABLE platform_admins(email text primary key, note text, created_at timestamptz default now());
CREATE TABLE shops(
  slug text primary key, handle text, name text, owner_user uuid, owner_key text, template text,
  is_demo boolean default false, retired_at timestamptz, erase_pending boolean default false,
  sub_required boolean default false, sub_price numeric, sub_period_days int,
  sub_started_at timestamptz, sub_expires_at timestamptz, sub_suspended_at timestamptz, sub_suspended_note text,
  closed boolean default false, updated_at timestamptz default now(),
  phone text, address text, hours_struct jsonb default '[]'::jsonb, lang text default 'ar',
  address_confirmed_at timestamptz, address_confirmed_value text);
CREATE TABLE products(
  id bigserial primary key, slug text, name text, active boolean default true,
  from_template boolean default false, image text, sort int default 0);
CREATE FUNCTION public.is_platform_admin() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $q$
  select coalesce(lower(nullif(auth.jwt() ->> 'email','')) in (select lower(email) from public.platform_admins), false);
$q$;
grant execute on function public.is_platform_admin() to authenticated;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
/* shop_public موجود على الإنتاج، وملف hours_owner_set بيعدّل جسمه. هنا نسخة صغيرة
   بنفس السطر اللي الملف بيدور عليه، عشان نطبّق الملف الحقيقي مش نسخة منه. */
create or replace function public.shop_public(p_key text) returns jsonb language sql stable as $$
  select jsonb_build_object('slug',s.slug,'name',s.name,'phone',s.phone,'address',s.address,
    'hours_struct',coalesce(s.hours_struct,'[]'::jsonb),'lang',coalesce(s.lang,'ar')) from shops s where s.slug=p_key or s.handle=p_key limit 1 $$;
`);

/* الملفات الحقيقية بالترتيب اللي في راسهم */
await db.exec(readFileSync(new URL('../shop-public-hours-owner-set.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../shop-onboarding.sql', import.meta.url), 'utf8'));
await db.exec(readFileSync(new URL('../shop-onboarding.sql', import.meta.url), 'utf8'));   // مرتين لازم يعدي
await db.exec(readFileSync(new URL('../shop-ready-payment-gate.sql', import.meta.url), 'utf8'));

const OWNER = '11111111-1111-1111-1111-111111111111';
const OTHER = '22222222-2222-2222-2222-222222222222';
const HOURS = '[{"d":0,"o":"10:00","c":"18:00","x":false},{"d":1,"o":"10:00","c":"18:00","x":false}]';

const mk = (slug, phone, address, confirmed) => db.query(
  `insert into shops(slug,handle,name,owner_user,template,phone,address,hours_struct,sub_required,sub_expires_at,address_confirmed_at, address_confirmed_value)
   values ($1,$1,'QA',$2,'shop',$3,$4,$5::jsonb,true, now() + interval '30 days',$6,$7)`,
  [slug, OWNER, phone, address, HOURS, confirmed ? new Date().toISOString() : null, confirmed ? address : null]);

await mk('zzqa-full', '01012345678', '١٢ شارع الاختبار، الجيزة');
await mk('zzqa-enaddr', '01012345678', '12 El Nile St, Giza');
await mk('zzqa-arphone', '٠١٠١٢٣٤٥٦٧٨', 'شارع التحرير، الدقي');
await mk('zzqa-noaddr', '01012345678', '');
await mk('zzqa-numaddr', '01012345678', '12');
await mk('zzqa-tpladdr', '01012345678', 'شارع الهرم، الجيزة');
await mk('zzqa-badphone', '01000000000', 'شارع التحرير، الدقي');
await mk('zzqa-tmplprod', '01012345678', 'شارع التحرير، الدقي');
await mk('zzqa-noimg', '01012345678', 'شارع التحرير، الدقي');
/* نص القالب مرتين: مرة محدش لمسه، ومرة صاحب المحل حفظه بنفسه */
await mk('zzqa-tplconf', '01012345678', 'شارع الهرم، الجيزة', new Date().toISOString());

await db.exec(`insert into products(slug,name,image,from_template) values
  ('zzqa-full','قص','https://example.invalid/a.jpg',false),
  ('zzqa-enaddr','قص','https://example.invalid/b.jpg',false),
  ('zzqa-arphone','قص','https://example.invalid/c.jpg',false),
  ('zzqa-noaddr','قص','https://example.invalid/d.jpg',false),
  ('zzqa-numaddr','قص','https://example.invalid/e.jpg',false),
  ('zzqa-tpladdr','قص','https://example.invalid/f.jpg',false),
  ('zzqa-badphone','قص','https://example.invalid/g.jpg',false),
  ('zzqa-tmplprod','قص','https://example.invalid/h.jpg',true),
  ('zzqa-noimg','قص','',false),
  ('zzqa-tplconf','قص','https://example.invalid/i.jpg',false)`);

/* (١) فحص الرقم */
const ph = async (p) => one(`select public.shop_phone_ok($1) as v`, [p]);
assert.equal(await ph('01012345678'), true, 'a normal Egyptian mobile passes');
assert.equal(await ph('٠١٠١٢٣٤٥٦٧٨'), true, 'the same number typed in Arabic-Indic digits passes');
assert.equal(await ph('01000000000'), false, 'the template number is refused');
assert.equal(await ph(''), false, 'empty is refused');
assert.equal(await ph('12345'), false, 'too short is refused');

/* (٢) فحص العنوان */
const ad = async (a) => one(`select public.shop_address_ok($1) as v`, [a]);
assert.equal(await ad('١٢ شارع الاختبار، الجيزة'), true, 'an Arabic address passes');
assert.equal(await ad('12 El Nile St, Giza'), true, 'an English address passes');
assert.equal(await ad('12'), false, 'a bare number is not an address');
assert.equal(await ad('١٢'), false, 'a bare Arabic-Indic number is not an address');
/* النص لوحده مابيقررش: نص القالب ممكن يكون عنوان حقيقي. القرار في shop_address_ready */
assert.equal(await ad('شارع الهرم، الجيزة'), true, 'the text itself is not refused for being a template string');
assert.equal(await one(`select public.shop_address_template($1) as v`, ['شارع الهرم، الجيزة']), true, 'but it is recognised as template text');
assert.equal(await one(`select public.shop_address_template($1) as v`, ['شارع التحرير، الدقي']), false, 'a real address is not template text');
assert.equal(await ad('   '), false, 'whitespace is empty');
console.log('phone and address rules: arabic and english pass, bare numbers do not, and a template string counts only when nobody saved it');

/* (٣) الجاهزية نفسها */
const ready = async (s) => one(`select public.shop_ready($1) as v`, [s]);
assert.equal(await ready('zzqa-full'), true, 'phone, address, hours, own product with image: ready');
assert.equal(await ready('zzqa-arphone'), true, 'an Arabic-digit phone does not block readiness');
assert.equal(await ready('zzqa-noaddr'), false, 'no address: not ready');
assert.equal(await ready('zzqa-numaddr'), false, 'number-only address: not ready');
assert.equal(await ready('zzqa-tpladdr'), false, 'template address nobody saved: not ready');
assert.equal(await ready('zzqa-tplconf'), true, 'the same text saved by the owner: ready');
assert.equal(await ready('zzqa-badphone'), false, 'template phone: not ready');
assert.equal(await ready('zzqa-tmplprod'), false, 'a product that came from the template does not count');
assert.equal(await ready('zzqa-noimg'), false, 'a product without its own photo does not count');
assert.equal(await ready('zzqa-missing'), false, 'an unknown slug is not ready');

/* (٤) الفهرس العام: الجاهز بس، والباقي مش بيتشال منه حاجة تانية */
const idx = (await db.query(`select public.shop_index() as j`)).rows[0].j;
const listed = idx.map(r => r.handle).sort();
assert.deepEqual(listed, ['zzqa-arphone','zzqa-enaddr','zzqa-full','zzqa-tplconf'], 'only the ready shops are listed');
console.log('public index lists exactly: ' + JSON.stringify(listed));

/* (٥) قائمة التجهيز لصاحب المحل، ومحدش تاني */
const as = async (uid, email = '') => {
  await db.query(`select set_config('request.jwt.claim.sub',$1,false)`, [uid || '']);
  await db.query(`select set_config('request.jwt.claim.email',$1,false)`, [email]);
};
await as(OWNER);
const ob = await one(`select public.shop_onboarding('zzqa-noaddr') as j`);
assert.equal(ob.ok, true, 'the owner reads his own checklist');
assert.equal(ob.ready, false);
assert.deepEqual(ob.missing, ['address'], 'the only thing missing is the address');
const keys = ob.items.map(i => i.key);
assert.deepEqual(keys, ['phone','address','hours','product','payment'], 'five items, stable order');
assert.equal(ob.items.find(i => i.key === 'address').done, false, 'address is marked not done');

const full = await one(`select public.shop_onboarding('zzqa-full') as j`);
assert.equal(full.ready, true, 'the ready shop reads ready');
assert.deepEqual(full.missing, [], 'nothing missing');

await as(OTHER);
const denied = await one(`select public.shop_onboarding('zzqa-full') as j`);
assert.equal(denied.ok, false, 'a different user cannot read it');
assert.equal(denied.error, 'auth');

await db.exec(`insert into public.platform_admins(email) values ('admin@example.invalid')`);
await as(OTHER, 'admin@example.invalid');
const admin = await one(`select public.shop_onboarding('zzqa-full') as j`);
assert.equal(admin.ok, true, 'the platform admin can read any shop');

/* (٦) تعريف واحد: القائمة والفهرس مايختلفوش أبداً */
await as(OWNER);
for (const s of ['zzqa-full','zzqa-noaddr','zzqa-numaddr','zzqa-tpladdr','zzqa-tplconf','zzqa-badphone','zzqa-tmplprod','zzqa-noimg']) {
  const j = await one(`select public.shop_onboarding($1) as j`, [s]);
  const r = await ready(s);
  assert.equal(j.ready, r, 'checklist and shop_ready agree for ' + s);
  assert.equal(j.ready, listed.includes(s), 'checklist and the public index agree for ' + s);
}
console.log('shop_onboarding, shop_ready and shop_index agree on every fixture');

console.log('Shop onboarding: readiness lives in one function, the checklist tells the owner what is missing,');
console.log('placeholder phones and addresses keep a shop out of the public index, and nothing here gates whether a live shop can take an order.');
await db.close();
RUN.finish();
