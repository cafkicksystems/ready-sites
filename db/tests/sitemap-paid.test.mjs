/* خريطة الموقع: نفس سؤال الصفحة — هل المحل منشور؟
   محل جاهز ولسه مستني مراجعة الدفع كان بيتفهرس، واللي يدوس على اللينك يلاقي ٤٠٤.
   الاختبار بيثبت إن الفلتر بقى shop_paid_ok، وإن الجاهز والمدفوع بس اللي بيظهر. */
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
  closed boolean default false, updated_at timestamptz default now(),
  phone text, hours_struct jsonb default '[]'::jsonb);
CREATE TABLE shop_payments(
  id bigserial primary key, shop_slug text, user_id uuid, method text, amount numeric, period_days int,
  approved_amount numeric, proof_path text, note text, state text default 'pending',
  created_at timestamptz default now(), reviewed_at timestamptz, reviewed_by text, review_note text,
  starts_at timestamptz, expires_at timestamptz);
CREATE TABLE products(
  id bigserial primary key, slug text, name text, active boolean default true,
  from_template boolean default false, image text, sort int default 0);
CREATE FUNCTION is_platform_admin() RETURNS boolean LANGUAGE sql STABLE AS $$select false$$;
/* الجاهزية بتحتاج ساعات كتبها صاحب المحل؛ التفصيل مش موضوع الاختبار ده */
CREATE FUNCTION hours_owner_set(h jsonb) RETURNS boolean LANGUAGE sql IMMUTABLE AS
  $$select coalesce(jsonb_array_length(coalesce(h,'[]'::jsonb)) > 0, false)$$;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
`);
await db.exec(readFileSync(new URL('../partner-money-path.sql', import.meta.url), 'utf8').split('-- (١٠) فحص الانتهاء كل ربع ساعة')[0]);
await db.exec(readFileSync(new URL('../sitemap-paid-only.sql', import.meta.url), 'utf8'));

const ready = (slug, phone) => `('${slug}','${slug}','QA ${slug}','11111111-1111-1111-1111-111111111111','shop',
  false,null,false,true,500,30,null,null,null,'',false,now(),'${phone}','[{"d":0,"o":"10:00","c":"18:00","x":false}]')`;
await db.exec(`insert into shops(slug,handle,name,owner_user,template,is_demo,retired_at,erase_pending,
  sub_required,sub_price,sub_period_days,sub_started_at,sub_expires_at,sub_suspended_at,sub_suspended_note,closed,updated_at,phone,hours_struct) values
  ${ready('zzqa-paid', '01012345678')},
  ${ready('zzqa-unpaid', '01098765432')},
  ${ready('zzqa-noready', '01000000000')}`);
await db.exec(`update shops set sub_started_at = now(), sub_expires_at = now() + interval '30 days' where slug='zzqa-paid'`);
await db.exec(`insert into products(slug,name,image) values
  ('zzqa-paid','قص','https://example.invalid/a.jpg'),
  ('zzqa-unpaid','قص','https://example.invalid/b.jpg'),
  ('zzqa-noready','قص','https://example.invalid/c.jpg')`);

const paid = await db.query(`select public.shop_paid_ok('zzqa-paid') as v`);
const unpaid = await db.query(`select public.shop_paid_ok('zzqa-unpaid') as v`);
assert.equal(paid.rows[0].v, true, 'the paid shop is published');
assert.equal(unpaid.rows[0].v, false, 'the shop waiting for review is not');

const idx = (await db.query(`select public.shop_index() as v`)).rows[0].v;
const handles = (Array.isArray(idx) ? idx : []).map(x => x.handle).sort();
console.log('shops in the sitemap: ' + JSON.stringify(handles));
assert.deepEqual(handles, ['zzqa-paid'], 'only the ready, paid shop is listed');
console.log('Sitemap: a ready shop still waiting for payment review is not listed; the paid one is. The filter is shop_paid_ok, the same function the storefront asks.');
await db.close();
RUN.finish();
