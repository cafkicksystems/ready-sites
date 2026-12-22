/* اللي العملية بتورثه من البيئة، بأسماء المتغيرات بس: القيم مش بتتطبع، الطول بس.
   والغرض: يبان إن مفيش نقطة إنتاج ولا مفتاح ولا سلسلة اتصال في اللي بيورثه الاختبار،
   وإن الهدف (لو احتاج قاعدة) بييجي من --db مش من البيئة. */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const NAME_SUSPECT = /(KEY|TOKEN|SECRET|PASS|PWD|CREDENTIAL|DATABASE|DSN|CONN|SUPABASE|AWS|CF_|CLOUDFLARE|PG[A-Z]*|SERVICE_ROLE)/i;
const VALUE_PROD = /(supabase\.co|pooler\.supabase|amazonaws\.com|\.rds\.|postgres(ql)?:\/\/|host=|password=|eyJ[A-Za-z0-9_-]{10,})/i;

const env = process.env;
const names = Object.keys(env).sort();
const valueClass = (v) => (v === '' ? 'empty' : v.length <= 8 ? 'short' : v.length <= 40 ? 'medium' : 'long');

console.log('environment inherited by the test process: ' + names.length + ' variables');
for (const n of names) console.log('  ' + n + '  [' + valueClass(env[n]) + ']');
const suspects = names.filter((n) => NAME_SUSPECT.test(n));
console.log('names that look like credentials or endpoints: ' + (suspects.length ? suspects.join(', ') : 'none'));

const allow = (env.RS_ALLOW_ENV || '').split(/\s+/).filter(Boolean);
if (allow.length) {
  const extra = names.filter((n) => !allow.includes(n));
  console.log('allowlist from the launcher: ' + allow.join(', '));
  console.log('names outside the allowlist: ' + (extra.length ? extra.join(', ') : 'none'));
  assert.equal(extra.length, 0, 'the run inherited nothing beyond the documented allowlist');
}
const leaking = names.filter((n) => VALUE_PROD.test(env[n] || ''));
console.log('variables whose value matches a production endpoint, connection string or key shape: ' + (leaking.length ? leaking.join(', ') : 'none'));
assert.equal(leaking.length, 0, 'no inherited value carries a production endpoint, connection string or key');

/* الحارس مش بيقرا البيئة أصلاً: الملف بيتأكد من الكود نفسه، مش من النية */
const guard = readFileSync(new URL('./_target.mjs', import.meta.url), 'utf8');
assert.equal(/process\.env/.test(guard), false, '_target.mjs never reads the environment');
assert.equal(/require\(|from 'pg'|from 'postgres'|PGlite/.test(guard), false, '_target.mjs imports no client');
console.log('the guard file reads no environment variable and imports no database client: target comes from --db only');
