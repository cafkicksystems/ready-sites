/* Static checks that run on every push and pull request. No dependencies. */
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import vm from 'node:vm';

const root = process.cwd();
const errors = [];
const notes = [];

const pages = readdirSync(root).filter(f => f.endsWith('.html'));
for (const entry of readdirSync(root)) {
  const p = join(root, entry);
  if (statSync(p).isDirectory() && existsSync(join(p, 'index.html'))) pages.push(join(entry, 'index.html'));
}
if (!pages.length) errors.push('no html pages found');

const read = f => readFileSync(join(root, f), 'utf8');
const jsVersion = new Map(), cssVersion = new Map();

for (const page of pages) {
  const html = read(page);

  /* 1. every inline script must parse as a classic script */
  const blocks = [...html.matchAll(/<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/g)].map(m => m[1]);
  blocks.forEach((code, i) => {
    try { new vm.Script(code, { filename: page + '#script' + i }); }
    catch (e) { errors.push(page + ' inline script ' + i + ' does not parse: ' + e.message); }
  });
  if (!blocks.length) notes.push(page + ': no inline script');

  /* 2. shared asset versions must match across pages */
  const js = html.match(/app\.js\?v=(\d+)/);
  const css = html.match(/app\.css\?v=(\d+)/);
  if (js) jsVersion.set(page, js[1]);
  if (css) cssVersion.set(page, css[1]);

  /* 3. local assets referenced by the page must exist */
  for (const m of html.matchAll(/(?:href|src)="(\/[^"#?]+|[a-z0-9_-]+\.(?:css|js|png|jpg|svg|webmanifest))"/gi)) {
    const raw = m[1].split('?')[0];
    if (/^\/(s\/|api\/)/.test(raw)) continue;
    const rel = raw.replace(/^\//, '');
    if (!rel || rel.endsWith('/')) continue;
    /* clean URLs: /start resolves to start.html on Cloudflare Pages */
    const found = existsSync(join(root, rel)) || existsSync(join(root, rel + '.html')) || existsSync(join(root, rel, 'index.html'));
    if (!found) errors.push(page + ' references a missing file: ' + raw);
  }
}
const same = (map, label) => {
  const vals = [...new Set(map.values())];
  if (vals.length > 1) errors.push(label + ' version differs between pages: ' + [...map].map(([p, v]) => p + '=' + v).join(', '));
  else if (vals.length === 1) notes.push(label + ' version ' + vals[0] + ' on ' + map.size + ' page(s)');
};
same(jsVersion, 'app.js');
same(cssVersion, 'app.css');

/* 4. json files must parse */
const jsonFiles = ['status.json'];
for (const entry of readdirSync(root)) {
  const p = join(root, entry);
  if (statSync(p).isDirectory()) {
    for (const f of readdirSync(p)) if (f.endsWith('.json')) jsonFiles.push(join(entry, f));
  } else if (entry.endsWith('.json')) jsonFiles.push(entry);
}
for (const f of new Set(jsonFiles)) {
  if (!existsSync(join(root, f))) continue;
  try { JSON.parse(read(f)); } catch (e) { errors.push(f + ' is not valid JSON: ' + e.message); }
}

/* 5. nothing that looks like a secret, and no local addresses, in shipped files */
const shipped = [...pages, 'app.js', 'app.css', 'qr.js', 'fonts.css', 'robots.txt', '_headers', 'functions/sitemap.xml.js', 'functions/s/[handle].js'];
const secrets = [
  [/sb_secret_[A-Za-z0-9_-]{10,}/, 'a Supabase secret key'],
  [/service_role/, 'a service_role reference'],
  [/ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}/, 'a GitHub token'],
  [/-----BEGIN [A-Z ]*PRIVATE KEY-----/, 'a private key'],
  [/AKIA[0-9A-Z]{16}/, 'an AWS key']
];
for (const f of shipped) {
  if (!existsSync(join(root, f))) continue;
  const text = read(f);
  for (const [re, what] of secrets) if (re.test(text)) errors.push(f + ' looks like it contains ' + what);
  if (/https?:\/\/(localhost|127\.0\.0\.1)/.test(text)) errors.push(f + ' points at localhost');
}

/* 6. the business-type list in db/shop-kind-set.sql must match the templates app.js ships */
const kindSql = read('db/shop-kind-set.sql');
const kindMatch = kindSql.match(/not in \(([^)]*)\)/);
const sqlTpl = kindMatch ? [...kindMatch[1].matchAll(/'([a-z]+)'/g)].map(m => m[1]).sort() : [];
const appText = read('app.js');
const jsTpl = [...new Set([
  ...[...appText.matchAll(/\badd\("([a-z]+)"/g)].map(m => m[1]),
  ...[...appText.matchAll(/^ {4}([a-z]+): \{$/gm)].map(m => m[1])
])].sort();
if (!sqlTpl.length) errors.push('db/shop-kind-set.sql: business-type list not found');
else if (sqlTpl.join(',') !== jsTpl.join(',')) errors.push('business-type list differs: db/shop-kind-set.sql [' + sqlTpl.join(',') + '] vs app.js [' + jsTpl.join(',') + ']');
else notes.push('business-type list matches between db/shop-kind-set.sql and app.js (' + sqlTpl.length + ' types)');

/* 7. the menu-forced list in db/shop-menu-forced.sql must match window.RS_MENU_FORCED in app.js */
const mfSql = read('db/shop-menu-forced.sql');
const mfMatch = mfSql.match(/shop_menu_forced\(p_template text\)[\s\S]*?in \(([^)]*)\)/);
const mfList = mfMatch ? [...mfMatch[1].matchAll(/'([a-z]+)'/g)].map(m => m[1]).sort() : [];
const mfJsMatch = appText.match(/window\.RS_MENU_FORCED\s*=\s*\[([^\]]*)\]/);
const mfJs = mfJsMatch ? [...mfJsMatch[1].matchAll(/'([a-z]+)'/g)].map(m => m[1]).sort() : [];
if (!mfList.length) errors.push('db/shop-menu-forced.sql: menu-forced list not found');
else if (!mfJs.length) errors.push('app.js: window.RS_MENU_FORCED not found');
else if (mfList.join(',') !== mfJs.join(',')) errors.push('menu-forced list differs: db/shop-menu-forced.sql [' + mfList.join(',') + '] vs app.js [' + mfJs.join(',') + ']');
else notes.push('menu-forced list matches between db/shop-menu-forced.sql and app.js (' + mfList.length + ' kinds)');

console.log('pages checked: ' + pages.length);
for (const n of notes) console.log('  note: ' + n);
if (errors.length) {
  console.error('\nFAILED with ' + errors.length + ' problem(s):');
  for (const e of errors) console.error('  - ' + e);
  process.exit(1);
}
console.log('\nall checks passed');
