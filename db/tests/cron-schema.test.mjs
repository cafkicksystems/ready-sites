/* الجدولة: مكان دالة pg_cron مش ثابت (pg_catalog في Supabase، وcron في تنصيبات
   تانية)، والنداء غير المؤهّل بيفشل في واحدة منهم — نفس غلطة pgcrypto.
   الاختبار بيعمل بديل لـschedule في السكيما التانية، وبيتأكد إن الملف بيلاقيه
   وبينادي عليه بالوسايط الصح؛ وبيتأكد إن غيابه بيدي فشل باسمه. */
import { PGlite } from '@electric-sql/pglite';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';

const TARGET = requireTarget();
const RUN = openRun(TARGET);
const CRON = readFileSync(new URL('../partner-money-cron.sql', import.meta.url), 'utf8');
const one = async (db, sql, args = []) => Object.values((await db.query(sql, args)).rows[0] || {})[0];

/* (أ) pg_cron في schema اسمه cron: الملف بيلاقيه وبينادي عليه */
{
  const db = new PGlite();
  await db.exec(`create role anon; create role authenticated;`);
  await db.exec(`
    create schema cron;
    create table cron.calls(name text, spec text, cmd text);
    create function cron.schedule(p_name text, p_spec text, p_cmd text) returns bigint language plpgsql as $$
    begin insert into cron.calls(name, spec, cmd) values (p_name, p_spec, p_cmd); return 1; end $$;
  `);
  await db.exec(CRON);
  const schema = await one(db, `select public.cron_schema()`);
  const call = (await db.query(`select name, spec, cmd from cron.calls`)).rows[0];
  console.log('pg_cron in the "cron" schema -> resolved "' + schema + '", scheduled ' + JSON.stringify(call));
  assert.equal(schema, 'cron', 'the schema was resolved at run time');
  assert.equal(call.name, 'plan-expiry-15m');
  assert.equal(call.spec, '*/15 * * * *');
  assert.match(call.cmd, /platform_apply_expiry/);
  await db.close();
}

/* (ب) مفيش pg_cron: فشل باسمه، مش رسالة عامة */
{
  const db = new PGlite();
  await db.exec(`create role anon; create role authenticated;`);
  let err = null;
  try { await db.exec(CRON); } catch (e) { err = String(e.message).split('\n')[0]; }
  console.log('without pg_cron -> ' + err);
  assert.ok(err && /preflight failed: pg_cron is not installed/.test(err), 'the failure names the missing extension');
  await db.close();
}

console.log('Cron: the scheduling file finds the schedule function wherever the extension installed it, calls it with the right arguments, and fails by name when it is missing.');
RUN.finish();
