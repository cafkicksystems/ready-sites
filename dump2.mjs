import { PGlite } from '@electric-sql/pglite';
import { readFileSync, writeFileSync } from 'node:fs';
const db = new PGlite();
await db.exec(`
CREATE ROLE anon; CREATE ROLE authenticated; CREATE SCHEMA auth;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
CREATE TABLE shops(slug text primary key, handle text, name text, owner_user uuid, template text, kind text default 'order',
  hours text, hours_struct jsonb default '[]'::jsonb, booking jsonb default '{}'::jsonb, closed boolean default false,
  is_demo boolean default false, updated_at timestamptz default now());
CREATE TABLE products(id bigserial primary key, slug text, name text, price numeric, dur_min int, sort int default 0, active boolean default true);
CREATE TABLE bookings(id bigserial primary key, slug text, product_id bigint, service_name text, staff_id text, staff_name text,
  code text, customer text, phone text, notes text, b_date date, b_time text, dur_min int, total numeric, status text default 'new',
  items jsonb, party_size int default 1, created_at timestamptz default now());
CREATE FUNCTION public.booking_defaults(t text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$select '{}'::jsonb$$;
`);
await db.exec(readFileSync('/tmp/rs-hours2/db/booking-hours-from-shop.sql','utf8'));
for (const fn of ['booking_create_multi_ungated','booking_reschedule','shop_hours_for']) {
  const r = await db.query(`select pg_get_functiondef($1::regproc) as d`, ['public.'+fn]);
  writeFileSync(`/tmp/defs/new-${fn}.sql`, r.rows[0]?.d || 'MISSING');
  console.log(fn, (r.rows[0]?.d||'MISSING').length);
}
