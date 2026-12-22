import { PGlite } from '@electric-sql/pglite';
import { readFileSync, writeFileSync } from 'node:fs';
const REPO='/tmp/rs-hours2';
const db = new PGlite();
await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated;
CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE TABLE shops(slug text primary key, handle text, name text, owner_user uuid, template text, kind text default 'order',
  hours text, hours_struct jsonb default '[]'::jsonb, booking jsonb default '{}'::jsonb,
  closed boolean default false, is_demo boolean default false, updated_at timestamptz default now());
CREATE TABLE products(id bigserial primary key, slug text, name text, name_en text, price numeric, dur_min int, sort int default 0, active boolean default true);
CREATE TABLE bookings(id bigserial primary key, slug text, product_id bigint, service_name text, service_name_en text,
  staff_id text, staff_name text, code text, customer text, phone text, notes text, b_date date, b_time text, dur_min int,
  total numeric, status text default 'new', items jsonb, party_size int default 1, created_at timestamptz default now());
`);
await db.exec(readFileSync(REPO+'/db/hours-single-source.sql','utf8'));
await db.exec(readFileSync(REPO+'/db/party-pricing-per-head.sql','utf8'));
const get = async (fn) => (await db.query(`select pg_get_functiondef($1::regproc) as d`, [fn])).rows[0]?.d || 'MISSING';
const names = ['public.booking_create_multi_ungated','public.booking_reschedule','public.site_request_create'];
const base = {};
for (const n of names) base[n] = await get(n);
await db.exec(readFileSync(REPO+'/db/booking-hours-from-shop.sql','utf8'));
const after = {};
for (const n of names) after[n] = await get(n);
for (const n of names) {
  const f = n.split('.').pop();
  writeFileSync(`/tmp/defs/base-${f}.sql`, base[n]);
  writeFileSync(`/tmp/defs/new-${f}.sql`, after[n]);
}
console.log('dumped', names.map(n=>n.split('.')[1]+':'+(base[n]==='MISSING'?'base=MISSING':'base ok')+','+(after[n]==='MISSING'?'new=MISSING':'new ok')).join(' | '));
