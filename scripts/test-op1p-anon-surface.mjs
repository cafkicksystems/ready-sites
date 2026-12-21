/* OP-1P — a STATIC read of the proposed SQL file.
 *
 * It answers one narrow question: given the grants and the output fields DECLARED in this file,
 * does any publicly reachable function declare a field it should not?
 *
 * It also models the Postgres default that is easy to forget: a new function is granted EXECUTE
 * to PUBLIC unless it is revoked, so a function with no `revoke ... from public` is treated here
 * as publicly reachable even if it only grants anon/authenticated explicitly.
 *
 * What this does NOT prove, and must never be quoted as proving:
 *   - that Postgres actually grants what the file says (no database was ever run),
 *   - that a function body cannot leak through an error message or a side channel,
 *   - that the reason is private at runtime.
 * Those need the isolated database step. Until it exists they are unproven.
 *
 *   node scripts/test-op1p-anon-surface.mjs [file]
 */
import { readFileSync } from 'node:fs';

const FILE = process.argv[2] || 'db/proposed/op1p-operator-pause.sql';
const sql = readFileSync(FILE, 'utf8');

const PUBLIC_ALLOWED = new Set(['paused']);
const PRIVATE_FIELDS = new Set(['reason', 'paused_reason', 'actor', 'actor_role', 'paused_by', 'owner_user', 'email']);

/* parentheses in these bodies nest, so a lazy regex reads the wrong close: scan properly */
function balanced(src, openIdx) {
  let depth = 0;
  for (let i = openIdx; i < src.length; i++) {
    if (src[i] === '(') depth++;
    else if (src[i] === ')') { depth--; if (depth === 0) return src.slice(openIdx + 1, i); }
  }
  return src.slice(openIdx + 1);
}

const fnRe = /create or replace function public\.([a-z_]+)\s*\(/g;
const fns = [];
const unparsed = [];
for (const m of sql.matchAll(fnRe)) {
  const name = m[1];
  const argOpen = m.index + m[0].length - 1;
  const args = balanced(sql, argOpen);
  const rest = sql.slice(argOpen + args.length + 2);
  const returnsM = rest.match(/^\s*\nreturns ([\s\S]*?)\nlanguage /);
  const returns = returnsM ? returnsM[1] : '';
  const bodyStart = rest.indexOf('$$');
  const bodyEnd = rest.indexOf('$$', bodyStart + 2);
  const body = bodyStart >= 0 && bodyEnd > bodyStart ? rest.slice(bodyStart + 2, bodyEnd) : '';
  const after = rest.slice(bodyEnd + 2);
  const grantBlock = after.split(/create or replace function/)[0];
  const roles = new Set();
  for (const g of grantBlock.matchAll(/grant execute on function public\.[a-z_]+\([\s\S]*?\)\s*to\s*([^;]+);/g)) {
    for (const r of g[1].split(',')) roles.add(r.trim().toLowerCase());
  }
  const whole = sql;
  const sig = name + '\\([^)]*\\)';
  const revokedFromPublic = new RegExp('revoke all on function public\\.' + sig + '\\s+from\\s+[^;]*public', 'i').test(whole);
  const grantedToPublic = roles.has('public');
  const fields = new Set();
  let idx = 0;
  while ((idx = body.indexOf('jsonb_build_object(', idx)) >= 0) {
    const inside = balanced(body, idx + 'jsonb_build_object'.length);
    for (const k of inside.matchAll(/'([a-z_]+)'\s*,/g)) fields.add(k[1]);
    idx += 1;
  }
  const rt = returns.match(/^\s*table\s*\(/);
  const declaresTable = /table\s*\(/.test(returns);
  if (rt) {
    const open = returns.indexOf('(', rt.index);
    for (const col of balanced(returns, open).split(',')) {
      const n = col.trim().split(/\s+/)[0];
      if (n) fields.add(n);
    }
  }
  if (declaresTable && !rt) unparsed.push(name);
  const checks = /is_operator\(\)/.test(body) || /not_owner/.test(body) || /auth\.uid\(\)/.test(body);
  const publicByDefault = !revokedFromPublic && !grantedToPublic;
  fns.push({
    name,
    grantedAnon: roles.has('anon'),
    grantedAuth: roles.has('authenticated'),
    revokedFromPublic,
    grantedToPublic,
    publicByDefault,
    /* effective reach: PUBLIC keeps its default grant unless revoked */
    exposedAnon: grantedToPublic || roles.has('anon') || publicByDefault,
    exposedAuth: roles.has('authenticated') || grantedToPublic || publicByDefault,
    fields: [...fields],
    checks
  });
}

let bad = 0;
const line = (ok, msg) => { if (!ok) bad++; console.log((ok ? 'PASS  ' : 'FAIL  ') + msg); };

console.log('OP-1P public surface — STATIC read of ' + FILE);
console.log('This reads the file only. It does not prove runtime privileges or privacy.\n');
for (const f of fns) {
  const where = f.exposedAnon ? 'public' : (f.exposedAuth ? 'auth only' : 'internal');
  console.log(f.name.padEnd(22) + where.padEnd(10) + 'publicGrant=' + String(f.publicByDefault || f.grantedToPublic).padEnd(6) + 'returns: ' + (f.fields.join(', ') || '(none)'));
  if (f.exposedAnon && !f.grantedAnon) {
    line(false, f.name + ' is reachable through the default PUBLIC grant and nobody revoked it');
  }
  if (f.exposedAnon) {
    const extra = f.fields.filter(k => !PUBLIC_ALLOWED.has(k));
    line(extra.length === 0, f.name + ' is reachable by anon and returns only ' + [...PUBLIC_ALLOWED].join('/') + (extra.length ? ' — LEAKS: ' + extra.join(', ') : ''));
  }
  if (f.exposedAuth && !f.exposedAnon && !f.checks) {
    const priv = f.fields.filter(k => PRIVATE_FIELDS.has(k));
    line(priv.length === 0, f.name + ' is authenticated with no permission check and returns no private field' + (priv.length ? ' — LEAKS: ' + priv.join(', ') : ''));
  }
}
/* the shop row itself is read by serializers this package does not own, so the check also
   reads the row shape: a reason or an operator identity as a COLUMN there would leak through
   any of them, whatever the function grants say */
const shopCols = [...sql.matchAll(/add column if not exists\s+([a-z_]+)/g)].map(m => m[1]);
const forbiddenCols = shopCols.filter(c => PRIVATE_FIELDS.has(c));
line(forbiddenCols.length === 0, 'the shops row gains no reason or operator column (found: ' + (shopCols.join(', ') || 'none') + ')' + (forbiddenCols.length ? ' — LEAKS: ' + forbiddenCols.join(', ') : ''));
line(/actor_name text not null/.test(sql), 'the audit row stores the actor name as a snapshot (actor_name not null)');
/* the pause columns at the privilege layer, as declared in the file */
const revokesUpdate = /revoke\s+update\s+on\s+public\.shops\s+from\s+[^;]*\banon\b/i.test(sql)
  && /revoke\s+update\s+on\s+public\.shops\s+from\s+[^;]*\bauthenticated\b/i.test(sql);
line(revokesUpdate, 'table-level UPDATE on shops is revoked from the application roles');
const grantsPause = /grant\s+update\s*\([^)]*paused_(at|until)[^)]*\)\s+on\s+public\.shops/i.test(sql);
line(!grantsPause, 'no statement grants UPDATE on paused_at or paused_until to an application role');
const generatesColumnGrants = /grant update \(%I\) on public\.shops to %I/i.test(sql);
line(generatesColumnGrants, 'the remaining columns are granted back one by one (DECLARED only: a file read cannot prove that ordinary shop saves still work)');
const revokesPublicUpdate = /revoke\s+update\s+on\s+public\.shops\s+from\s+public\s*;/i.test(sql);
line(revokesPublicUpdate, 'no PUBLIC grant on UPDATE survives on the shops table');

line(unparsed.length === 0, 'every function that returns a table had its columns read' + (unparsed.length ? ' — UNREAD: ' + unparsed.join(', ') : ''));
const anonFns = fns.filter(f => f.exposedAnon).map(f => f.name);
line(anonFns.length > 0, 'there is at least one public pause path (' + (anonFns.join(', ') || 'none') + ')');
line(!fns.some(f => f.name === 'shop_paused' && (f.exposedAnon || f.exposedAuth)), 'shop_paused itself is internal, not callable by anon or a plain signed-in user');
line(!fns.some(f => f.exposedAnon && f.fields.some(k => PRIVATE_FIELDS.has(k))), 'no publicly reachable function DECLARES a reason, an actor or an operator identity in its output');
line(fns.every(f => f.revokedFromPublic || f.grantedToPublic || f.exposedAnon === f.grantedAnon), 'every function either revokes the PUBLIC default or is deliberately public');
console.log('\n' + (bad ? 'FAILED: ' + bad + ' problem(s)' : 'all declared-surface checks pass (' + fns.length + ' functions)'));
console.log('Unproven here: Postgres privileges, error-text leakage, runtime behaviour. Those need the isolated database step.');
process.exit(bad ? 1 : 0);
