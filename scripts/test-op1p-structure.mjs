/* Structural TEXT checks on the OP-1P SQL file. These are not a parser and must never be
   described as one: they cannot tell you the file is valid PostgreSQL. They exist because a
   trailing comma before a closing parenthesis passed every other check we had and was caught
   only by a human review, so the one defect class that is cheap to detect from text is now
   detected from text, with a fixture proving it catches the exact defect that got through. */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

/* strip line comments but keep the newlines, so line numbers survive */
function codeLines(src) {
  return src.split('\n').map(l => l.replace(/--.*$/, ''));
}

export function checkOp1pStructure(root = process.cwd(), srcOverride = null) {
  const file = join(root, 'db/proposed/op1p-operator-pause.sql');
  const src = srcOverride === null ? readFileSync(file, 'utf8') : srcOverride;
  const lines = codeLines(src);
  const ok = [];
  const fail = [];

  /* 1 · a comma directly before a closing parenthesis, which no statement can accept */
  let trailing = null;
  for (let i = 0; i < lines.length; i++) {
    if (/,\s*$/.test(lines[i])) {
      for (let j = i + 1; j < Math.min(i + 6, lines.length); j++) {
        if (/^\s*\)/.test(lines[j])) { trailing = i + 1; break; }
        if (lines[j].trim() !== '') break;
      }
    }
    if (trailing) break;
  }
  trailing ? fail.push(`trailing-comma · line ${trailing}: comma before a closing parenthesis`)
           : ok.push('trailing-comma · no comma directly before a closing parenthesis');

  /* 2 · parenthesis balance outside comments and outside $$ bodies */
  let depth = 0, worst = 0, inDollar = false, dollarCount = 0;
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i];
    for (let k = 0; k < l.length; k++) {
      if (l.startsWith('$$', k)) { inDollar = !inDollar; dollarCount++; k++; continue; }
      if (inDollar) continue;
      const c = l[k];
      if (c === '(') depth++;
      else if (c === ')') { depth--; if (depth < 0) worst = Math.min(worst, depth); }
    }
  }
  if (depth !== 0 || worst < 0) fail.push(`paren-balance · parenthesis depth ends at ${depth} (lowest ${worst})`);
  else ok.push('paren-balance · parentheses balance to zero and never go negative');

  /* 3 · an even number of $$ delimiters, so no function body is left open */
  dollarCount % 2 === 0 ? ok.push('dollar-quotes · $$ delimiters are balanced')
                        : fail.push(`dollar-quotes · odd number of $$ delimiters (${dollarCount})`);

  return { ok, fail };
}

/* fixtures: each one reintroduces a defect and must be caught by its named code */
const fixtures = [
  {
    name: 'the trailing comma that got through review',
    expect: 'trailing-comma',
    mutate: s => s.replace('  revoked_at timestamptz\n', '  revoked_at timestamptz,\n'),
  },
  {
    name: 'a dropped closing parenthesis',
    expect: 'paren-balance',
    mutate: s => s.replace('alter table public.operators enable row level security;', 'alter table public.operators enable row level security ('),
  },
  {
    name: 'an unterminated dollar-quoted body',
    expect: 'dollar-quotes',
    mutate: s => s.replace('do $$\n', 'do\n'),
  },
];

if (import.meta.url === `file://${process.argv[1]}`) {
  const root = process.cwd();
  const src = readFileSync(join(root, 'db/proposed/op1p-operator-pause.sql'), 'utf8');
  let bad = 0;
  const base = checkOp1pStructure(root, src);
  for (const o of base.ok) console.log('ok   ' + o);
  for (const f of base.fail) console.log('FAIL ' + f);
  bad += base.fail.length;
  if (!base.fail.length) console.log(`ok   the file passes all ${base.ok.length} structural checks`);
  for (const f of fixtures) {
    let m;
    try { m = f.mutate(src); } catch (e) { console.log(`FAIL ${f.name}: could not build fixture`); bad++; continue; }
    if (m === src) { console.log(`FAIL ${f.name}: mutation changed nothing`); bad++; continue; }
    const r = checkOp1pStructure(root, m);
    const codes = r.fail.map(x => x.split(' · ')[0]);
    if (codes.includes(f.expect)) console.log(`ok   ${f.name} → caught by ${f.expect}` + (codes.length > 1 ? ` (also: ${codes.filter(c => c !== f.expect).join(', ')})` : ''));
    else { console.log(`FAIL ${f.name} → expected ${f.expect}, got ${codes.join(', ') || 'nothing'}`); bad++; }
  }
  console.log('\nThese are TEXT checks. They are not a PostgreSQL parser and do not prove the file parses.');
  process.exit(bad ? 1 : 0);
}
