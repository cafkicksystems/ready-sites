/* Cache-busting versions are derived from the asset's own bytes, never typed by hand.
   A page that pins a stale ?v= asks the CDN for the old file, so a deployed fix looks
   like it did nothing. The version is the first 8 hex of the file's sha256: change the
   file and the version changes with it, and ci.mjs fails any page that disagrees.

   node scripts/assets-version.mjs          report mismatches, exit 1
   node scripts/assets-version.mjs --write  rewrite the pages to the current hashes */
import { readFileSync, writeFileSync, readdirSync, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join } from 'node:path';

export const ASSETS = ['app.js', 'app.css', 'site.css', 'i18n.js', 'qr.js', 'pause.js', 'fonts.css'];

const refRe = new RegExp('(/?(' + ASSETS.map(a => a.replace('.', '\\.')).join('|') + '))\\?v=([0-9a-z]+)', 'g');
const bareRe = new RegExp('(?:href|src)="(/?(' + ASSETS.map(a => a.replace('.', '\\.')).join('|') + '))(?!\\?v=)"', 'g');

export function assetHashes(root) {
  const map = new Map();
  for (const a of ASSETS) if (existsSync(join(root, a))) map.set(a, createHash('sha256').update(readFileSync(join(root, a))).digest('hex').slice(0, 8));
  return map;
}

export function checkAssetVersions(root) {
  const want = assetHashes(root);
  const pages = readdirSync(root).filter(f => f.endsWith('.html'));
  const errors = [], notes = [];
  for (const page of pages) {
    const html = readFileSync(join(root, page), 'utf8');
    for (const m of html.matchAll(refRe)) {
      const name = m[2], got = m[3], expect = want.get(name);
      if (expect && got !== expect) errors.push(page + ': ' + m[1] + '?v=' + got + ' but the file hashes to ' + expect);
    }
    for (const m of html.matchAll(bareRe)) errors.push(page + ': ' + m[1] + ' is loaded with no ?v=, so a cached copy can outlive the fix');
  }
  if (!errors.length) notes.push('asset versions match their content hashes on ' + pages.length + ' page(s)');
  return { errors, notes };
}

export function writeAssetVersions(root) {
  const want = assetHashes(root);
  const changed = [];
  for (const page of readdirSync(root).filter(f => f.endsWith('.html'))) {
    const p = join(root, page);
    const html = readFileSync(p, 'utf8');
    const next = html.replace(refRe, (m, path, name) => {
      const v = want.get(name);
      return v ? path + '?v=' + v : m;
    });
    if (next !== html) { writeFileSync(p, next); changed.push(page); }
  }
  return changed;
}

if (import.meta.url === 'file://' + process.argv[1]) {
  const root = process.cwd();
  if (process.argv.includes('--write')) {
    const changed = writeAssetVersions(root);
    console.log(changed.length ? 'rewrote ' + changed.join(', ') : 'every page already matches');
  } else {
    const { errors, notes } = checkAssetVersions(root);
    for (const n of notes) console.log('ok: ' + n);
    for (const e of errors) console.log('FAIL: ' + e);
    process.exit(errors.length ? 1 : 0);
  }
}
