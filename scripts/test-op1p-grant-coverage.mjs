/* Static guard on the OP-1P privilege block. It cannot see the live database, so it checks the
   failure modes that live in the file itself. Every assertion carries a stable code so the
   fixture script can prove that each omission is caught by the assertion meant to catch it. */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

const PAUSE = /paused_at|paused_until/;

export function checkOp1pGrantCoverage(root = process.cwd(), srcOverride = null) {
  const file = join(root, 'db/proposed/op1p-operator-pause.sql');
  const src = srcOverride === null ? readFileSync(file, 'utf8') : srcOverride;
  const code = src.split('\n').map(l => l.replace(/--.*$/, ''));
  const text = code.join('\n');
  const ok = [];
  const fail = [];
  const pass = (id, msg) => ok.push(`${id} · ${msg}`);
  const bad = (id, msg) => fail.push(`${id} · ${msg}`);

  // A1 · no table-wide grant to an application role
  let wide = null;
  for (const role of ['public', 'anon', 'authenticated']) {
    const re = new RegExp(`^\\s*grant\\s+(update|insert)\\s+on\\s+public\\.shops\\s+to\\s+${role}\\b`, 'i');
    if (code.some(l => re.test(l))) wide = role;
  }
  wide ? bad('no-table-wide-grant', `table-wide grant to ${wide}`)
       : pass('no-table-wide-grant', 'no table-wide UPDATE/INSERT grant to public, anon or authenticated');

  // A2 · the pause columns are never named inside a grant
  const granted = code.findIndex(l => /^\s*grant\b/i.test(l) && PAUSE.test(l));
  granted >= 0 ? bad('pause-not-granted', `line ${granted + 1}: pause column named in a grant`)
               : pass('pause-not-granted', 'pause columns never appear in a grant statement');

  // A3 · the snapshot precedes every revoke
  const snap = text.search(/insert into _ops_priv_snapshot/i);
  const firstRevoke = text.search(/^\s*revoke\s+(update|insert)\s+on\s+public\.shops/im);
  if (snap < 0) bad('snapshot-first', 'no privilege snapshot');
  else if (firstRevoke >= 0 && snap > firstRevoke) bad('snapshot-first', 'snapshot taken after the first revoke');
  else pass('snapshot-first', 'snapshot taken before the first revoke');

  // A4 · the snapshot asks the effective question
  const snapBlock = snap >= 0 ? text.slice(snap, snap + 900) : '';
  /has_column_privilege/.test(snapBlock) ? pass('snapshot-effective', 'snapshot uses has_column_privilege (effective)')
    : bad('snapshot-effective', 'snapshot does not use has_column_privilege (direct grants only)');

  // A5 · the snapshot captures INSERT as well as UPDATE
  const snapPrivs = snapBlock.match(/values\s*\(([^)]*)\)/i);
  const hasInsertInSnapshot = /'INSERT'/.test(snapBlock);
  hasInsertInSnapshot ? pass('snapshot-insert', 'snapshot captures INSERT per column as well as UPDATE')
    : bad('snapshot-insert', 'snapshot does not capture INSERT reach');

  // A6 · the retained-reach loop excludes the pause columns (the migration must not demand that
  // a revocation it just performed be undone)
  const retainedIdx = text.search(/lost % on/);
  const retainedBlock = retainedIdx > 0 ? text.slice(Math.max(0, retainedIdx - 700), retainedIdx) : '';
  if (retainedIdx < 0) bad('retained-excludes-pause', 'no retained-reach check found');
  else if (/column_name not in \('paused_at','paused_until'\)/.test(retainedBlock))
    pass('retained-excludes-pause', 'retained-reach loop excludes the pause columns');
  else bad('retained-excludes-pause', 'retained-reach loop includes the pause columns: it would raise when the revoke succeeds');

  // A7 · INSERT is revoked at table level
  /revoke\s+insert\s+on\s+public\.shops\s+from\s+authenticated/i.test(text)
    ? pass('insert-revoked-table', 'table-level INSERT revoked from authenticated')
    : bad('insert-revoked-table', 'authenticated keeps table-level INSERT');

  // A8 · INSERT is revoked on the pause columns by name
  /revoke\s+insert\s*\(\s*paused_at\s*,\s*paused_until\s*\)\s*on\s+public\.shops/i.test(text)
    ? pass('insert-revoked-columns', 'INSERT revoked on the pause columns by name')
    : bad('insert-revoked-columns', 'pause columns are not revoked for INSERT by name');

  // A9 · the INSERT postcheck asks per column, not only at table level
  const insertColCheck = /has_column_privilege\([^)]*'paused_at'[^)]*'INSERT'\)/.test(text);
  insertColCheck ? pass('insert-postcheck-per-column', 'INSERT postcheck asks per column on the pause columns')
    : bad('insert-postcheck-per-column', 'INSERT postcheck asks only at table level, which cannot see a column grant');

  // A10 · INSERT reach is restored per column for the columns the role had
  /grant insert \(%I\) on public\.shops to %I/i.test(text)
    ? pass('insert-restored', 'INSERT restored per column from the snapshot')
    : bad('insert-restored', 'INSERT reach is not restored per column');

  // A11 · PUBLIC asserted from the ACLs, table level and pause-column level
  const aclTable = /aclexplode\(coalesce\(cl\.relacl/.test(text);
  const aclCols = /aclexplode\(coalesce\(att\.attacl/.test(text);
  aclTable && aclCols ? pass('public-acl', 'PUBLIC asserted from the table ACL and the pause columns\u2019 ACLs')
    : bad('public-acl', `PUBLIC ACL assertion incomplete (table:${aclTable} columns:${aclCols})`);

  // A12 · the intended scope is stored, per privilege, and not "every column must be granted"
  const baseline = /create table if not exists public\.ops_grant_baseline/.test(text)
    && /primary key \(role_name, priv, column_name\)/.test(text);
  baseline ? pass('baseline-stored', 'intended scope stored in ops_grant_baseline with the privilege dimension')
    : bad('baseline-stored', 'no stored intended scope per privilege');

  // A13 · the operator-run verification query diffs against the stored scope, two-way
  const verify = src.slice(src.indexOf('Run this after any migration'));
  const twoWay = /widened/.test(verify) && /lost/.test(verify) && /ops_grant_baseline/.test(verify);
  twoWay ? pass('verify-two-way', 'verification query diffs live privileges against the stored scope (widened/lost)')
    : bad('verify-two-way', 'verification query is not a two-way diff against the stored scope');
  /information_schema\.column_privileges/.test(verify)
    ? bad('verify-effective', 'verification query reads column_privileges by grantee')
    : pass('verify-effective', 'verification query asks has_column_privilege');

  // A14 · the boundary caveat is accurate: BYPASSRLS does not escape grants
  if (/BYPASSRLS/.test(src) && !/still bound by/i.test(src))
    bad('bypassrls-accurate', 'BYPASSRLS described as escaping the grant boundary');
  else pass('bypassrls-accurate', 'BYPASSRLS described as still bound by grants');

  // A15 · one transaction
  const begins = code.filter(l => /^\s*begin\s*;/i.test(l)).length;
  const commits = code.filter(l => /^\s*commit\s*;/i.test(l)).length;
  begins === 1 && commits === 1 ? pass('single-transaction', 'one begin, one commit')
    : bad('single-transaction', `expected one begin/commit, found ${begins}/${commits}`);

  // A16 · the ordering constraint is stated where the reviewer of the grants reads it
  /ORDERING CONSTRAINT/.test(src) ? pass('ordering-constraint', 'ordering constraint stated in the grant block')
    : bad('ordering-constraint', 'ordering constraint not stated in the grant block');

  // A17 · the row-level guard on insert exists alongside the grants
  /before insert on public\.shops/i.test(text) ? pass('insert-guard', 'row-level guard on insert present')
    : bad('insert-guard', 'no row-level guard on insert');

  return { ok, fail };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const { ok, fail } = checkOp1pGrantCoverage(process.cwd());
  for (const o of ok) console.log('ok   ' + o);
  for (const f of fail) console.log('FAIL ' + f);
  console.log(fail.length ? `\n${fail.length} failure(s)` : `\nall ${ok.length} grant-coverage assertions pass`);
  console.log('Static only: this proves what the file declares. It cannot prove the live database holds no');
  console.log('effective table-wide grant, because it never sees the live database.');
  process.exit(fail.length ? 1 : 0);
}
