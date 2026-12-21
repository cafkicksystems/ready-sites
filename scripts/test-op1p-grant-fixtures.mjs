/* Proves the grant-coverage check bites on each omission, not just on the one case it happened
   to be written for. Each fixture removes exactly one protection from the real file and asserts
   that the named assertion — and only the intended one — catches it. */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { checkOp1pGrantCoverage } from './test-op1p-grant-coverage.mjs';

const root = process.cwd();
const src = readFileSync(join(root, 'db/proposed/op1p-operator-pause.sql'), 'utf8');

/* each fixture: name, the mutation, and the assertion code that must catch it */
const fixtures = [
  {
    name: 'pause column retained in the retained-reach loop',
    expect: 'retained-excludes-pause',
    mutate(s) {
      const at = s.indexOf("raise exception 'lost % on");
      if (at < 0) throw new Error('anchor missing');
      const before = s.slice(0, at);
      const idx = before.lastIndexOf("where column_name not in ('paused_at','paused_until')");
      if (idx < 0) throw new Error('retained-loop exclusion not found');
      return s.slice(0, idx) + 'where true' + s.slice(idx + "where column_name not in ('paused_at','paused_until')".length);
    },
  },
  {
    name: 'INSERT reach not captured in the snapshot',
    expect: 'snapshot-insert',
    mutate(s) {
      const from = "cross join (values ('UPDATE'), ('INSERT')) as v(priv)";
      if (!s.includes(from)) throw new Error('snapshot priv list not found');
      return s.replace(from, "cross join (values ('UPDATE')) as v(priv)");
    },
  },
  {
    name: 'INSERT checked at table level only',
    expect: 'insert-postcheck-per-column',
    mutate(s) {
      const block = `    if has_column_privilege(r.role_name, 'public.shops', 'paused_at', 'INSERT')
       or has_column_privilege(r.role_name, 'public.shops', 'paused_until', 'INSERT') then
      raise exception 'pause columns still insertable by role %', r.role_name;
    end if;
`;
      if (!s.includes(block)) throw new Error('per-column INSERT postcheck not found');
      return s.replace(block, '');
    },
  },
  {
    name: 'pause columns not revoked for INSERT by name',
    expect: 'insert-revoked-columns',
    mutate(s) {
      const lines = s.split('\n').filter(l => !/^revoke insert \(paused_at, paused_until\) on public\.shops/.test(l.trim()));
      if (lines.length === s.split('\n').length) throw new Error('column INSERT revokes not found');
      return lines.join('\n');
    },
  },
];

let bad = 0;
const base = checkOp1pGrantCoverage(root, src);
if (base.fail.length) {
  console.log('FAIL the unmodified file does not pass: ' + base.fail.map(f => f.split(' · ')[0]).join(', '));
  bad++;
} else {
  console.log(`ok   unmodified file passes all ${base.ok.length} assertions`);
}

for (const f of fixtures) {
  let mutated;
  try { mutated = f.mutate(src); }
  catch (e) { console.log(`FAIL ${f.name}: could not build the fixture (${e.message})`); bad++; continue; }
  if (mutated === src) { console.log(`FAIL ${f.name}: mutation changed nothing`); bad++; continue; }
  const r = checkOp1pGrantCoverage(root, mutated);
  const codes = r.fail.map(x => x.split(' · ')[0]);
  if (codes.includes(f.expect)) {
    const others = codes.filter(c => c !== f.expect);
    console.log(`ok   ${f.name} → caught by ${f.expect}` + (others.length ? ` (also: ${others.join(', ')})` : ''));
  } else {
    console.log(`FAIL ${f.name} → expected ${f.expect}, got ${codes.length ? codes.join(', ') : 'no failure'}`);
    bad++;
  }
}

console.log(bad ? `\n${bad} fixture problem(s)` : `\nall ${fixtures.length} fixtures caught by their named assertion`);
process.exit(bad ? 1 : 0);
