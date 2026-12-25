/* Static checks that run on every push and pull request. No dependencies. */
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import vm from 'node:vm';
import { checkI18nKeys } from './check-i18n-keys.mjs';
import { checkAssetVersions } from './assets-version.mjs';
import { checkWeeklyReport } from './check-weekly-report.mjs';
import { checkOp1pGrantCoverage } from './test-op1p-grant-coverage.mjs';
import { checkOp1pStructure } from './test-op1p-structure.mjs';
import { checkF11pServer } from './test-f11p-server.mjs';
import { execFileSync } from 'node:child_process';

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

for (const page of pages) {
  const html = read(page);

  /* 1. every inline script must parse as a classic script */
  const blocks = [...html.matchAll(/<script(?![^>]*\bsrc=)[^>]*>([\s\S]*?)<\/script>/g)].map(m => m[1]);
  blocks.forEach((code, i) => {
    try { new vm.Script(code, { filename: page + '#script' + i }); }
    catch (e) { errors.push(page + ' inline script ' + i + ' does not parse: ' + e.message); }
  });
  if (!blocks.length) notes.push(page + ': no inline script');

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
/* 2. every external script a page loads must parse.
   البلوك اللي فوق بيفحص السكربت المكتوب جوّه الصفحة بس. i18n.js و app.js وأصول assets/
   كانوا بيتفحصوا بالمفاتيح بس، فملف قاموس فيه علامة تنصيص مكسورة عدّى الـ CI ووصل للإنتاج.
   الفحص هنا بيقرا الملف نفسه ويحاول يفسّره كسكربت عادي. */
const jsSeen = new Set();
for (const page of pages) {
  const html = read(page);
  for (const m of html.matchAll(/<script[^>]*\bsrc="(\/[^"#?]+|[a-z0-9_-]+\.js)[^"]*"/gi)) {
    const rel = m[1].split('?')[0].replace(/^\//, '');
    if (!rel.endsWith('.js') || jsSeen.has(rel)) continue;
    jsSeen.add(rel);
    if (!existsSync(join(root, rel))) continue;
    const code = read(rel);
    try { new vm.Script(code, { filename: rel }); }
    catch (e) { errors.push(rel + ' does not parse as a script: ' + e.message); }
  }
}
if (!jsSeen.size) errors.push('no external scripts found to check');

/* Shared assets: the ?v= on every shared asset is the hash of that asset's bytes, so a page can never
   pin a stale URL and quietly serve an old file after a fix is deployed */
const av = checkAssetVersions(root);
av.errors.forEach(e => errors.push(e));
av.notes.forEach(n => notes.push(n));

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
/* كل ملف بيتقدّم للزائر: الصفحات + الأصول + كل دوال الـ Functions.
   القايمة كانت قديمة: فيها functions/s/[handle].js اللي اتحوّل لـ [[path]].js، ومفيهاش
   functions/confirm.js ولا welcome.html ولا sw.js — يعني الفحص كان بيعدّي على ملفات
   مش متفحوصة من غير ما حد ياخد باله. */
const shipped = [...pages, 'app.js', 'app.css', 'qr.js', 'fonts.css', 'robots.txt', '_headers', 'sw.js',
  'functions/sitemap.xml.js', 'functions/s/[[path]].js', 'functions/confirm.js', 'functions/api/push-notify.js',
  'functions/site.js'];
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

/* 7. nothing may force the menu any more: the SQL function must be the constant-false form and the
   app.js list must be empty (owner decision 2026-12-09: every kind gets the cart and the order flow) */
const mfSql = read('db/shop-menu-orders.sql');
const mfConst = /shop_menu_forced\(p_template text\)[\s\S]*?\$f\$\s*select\s+false\s*\$f\$/.test(mfSql);
const mfJsMatch = appText.match(/window\.RS_MENU_FORCED\s*=\s*\[([^\]]*)\]/);
const mfJs = mfJsMatch ? [...mfJsMatch[1].matchAll(/'([a-z]+)'/g)].map(m => m[1]) : null;
if (!mfConst) errors.push('db/shop-menu-orders.sql: shop_menu_forced is not the constant-false form');
else if (!mfJsMatch) errors.push('app.js: window.RS_MENU_FORCED not found');
else if (mfJs === null || mfJs.length) errors.push('app.js: window.RS_MENU_FORCED must be empty, found [' + (mfJs||[]).join(',') + ']');
else notes.push('no kind forces the menu: shop_menu_forced is constant false and RS_MENU_FORCED is empty');

/* 8. the dictionary itself: a key that appears twice is silently overwritten, so the second value wins
   and the translation quietly disappears. Every key once, and both languages in step. */
const i18n = checkI18nKeys(root);
if (i18n.error) errors.push('i18n.js: ' + i18n.error);
else {
  for (const d of i18n.dups) errors.push('i18n.js duplicate key ' + d.key + ' in ' + d.lang + ' (line ' + d.first + ' and line ' + d.again + ') — the later one wins and the earlier one is lost');
  for (const m of i18n.missingEn) errors.push('i18n.js key ' + m.key + ' has no English entry (line ' + m.line + ')');
  if (!i18n.dups.length && !i18n.missingEn.length) notes.push('i18n dictionary: ' + i18n.ar + ' keys, no duplicates, both languages in step');
}

/* 9. English starter copy: app.js calls window.RS_starter* helpers that live in
   assets/starter-en.js. If the data file stops exporting one of them, every English
   preview silently falls back to Arabic and nothing else notices. */
try {
  const starterFile = join(root, 'assets/starter-en.js');
  const starterText = existsSync(starterFile) ? readFileSync(starterFile, 'utf8') : '';
  if (!starterText) errors.push('assets/starter-en.js: missing');
  else {
    const used = [...new Set([...appText.matchAll(/window\.(RS_starter[A-Za-z]+)/g)].map(m => m[1]))];
    const missing = used.filter(name => !new RegExp('window\\.' + name + '\\s*=\\s*function').test(starterText));
    for (const name of missing) errors.push('assets/starter-en.js does not export ' + name + ', which app.js calls');
    const trades = [...starterText.matchAll(/^  ([a-z]+): \{/gm)].map(m => m[1]);
    const noTag = trades.filter(t => !new RegExp('\\n  ' + t + ': \\{[\\s\\S]*?tagline_en: \'[^\']').test(starterText));
    for (const t of noTag) notes.push('starter-en: ' + t + ' has no English tagline yet');
    if (!missing.length) notes.push('starter-en: exports ' + used.join(', ') + ' for ' + trades.length + ' trades');
  }
} catch (e) { errors.push('starter-en check: ' + e.message); }

try {
  checkWeeklyReport(root);
  notes.push('weekly rental and appointment collections stay separate from lifetime totals');
} catch (e) { errors.push('weekly report: ' + e.message); }

/* Draft SQL that is deliberately not on main yet: the operator-pause and owner-hours drafts are
   still under review. Their checks skip with one line naming what was skipped and why, so a red
   build always means a real failure. Nothing is switched off permanently — the moment the file is
   on disk the same checks run unchanged. */
const DRAFTS = {
  op1p: { file: 'db/proposed/op1p-operator-pause.sql', checks: 'op1p grant coverage, op1p structure, op1p structure fixtures, op1p grant fixtures' },
  f11p: { file: 'db/proposed/f11p-owner-hours.sql', checks: 'f11p server, f11p server fixtures, f11p parse, f11p reschedule fit' }
};
const draftOnDisk = k => existsSync(join(root, DRAFTS[k].file));
const draftNoted = new Set();
const skipDraft = k => { if (!draftNoted.has(k)) { draftNoted.add(k); notes.push(DRAFTS[k].checks + ': skipped — ' + DRAFTS[k].file + ' is a draft under review and is not on main'); } };

if (!draftOnDisk('op1p')) skipDraft('op1p');
else try {
  const g = checkOp1pGrantCoverage(root);
  for (const f of g.fail) errors.push('op1p grant coverage: ' + f);
  if (!g.fail.length) notes.push('op1p grants: ' + g.ok.length + ' assertions pass; insert reach captured and restored per column; pause columns excluded from the retained-reach loop');
} catch (e) { errors.push('op1p grant coverage: ' + e.message); }
if (!draftOnDisk('f11p')) skipDraft('f11p');
else try {
  const f11 = checkF11pServer(root);
  for (const f of f11.fail) errors.push('f11p server: ' + f);
  if (!f11.fail.length) notes.push('f11p server: ' + f11.ok.length + ' assertions pass; no duration default survives in the file');
} catch (e) { errors.push('f11p server: ' + e.message); }
if (!draftOnDisk('f11p')) skipDraft('f11p');
else try {
  execFileSync(process.execPath, ['scripts/test-f11p-server.mjs'], { cwd: root, stdio: 'pipe' });
  notes.push('f11p server fixtures: every removal is caught by its named assertion');
} catch (e) {
  errors.push('f11p server fixtures: ' + String((e.stdout || e.stderr || e.message)).split('\n').filter(l => l.startsWith('FAIL')).join(' | '));
}
if (!draftOnDisk('f11p')) skipDraft('f11p');
else try {
  execFileSync('python3', ['scripts/parse-f11p.py'], { cwd: root, stdio: 'pipe' });
  notes.push('f11p parse: outer statements and all four PL/pgSQL bodies parse (pglast/libpg_query)');
} catch (e) {
  if (e.status === 3) notes.push('f11p parse: skipped, pglast is not installed here');
  else errors.push('f11p parse: ' + String((e.stdout || e.stderr || e.message)).split('\n').filter(l => /FAILED|RESULT|control/.test(l)).join(' | '));
}
if (!draftOnDisk('f11p')) skipDraft('f11p');
else try {
  execFileSync('python3', ['scripts/test-f11p-reschedule-fit.py'], { cwd: root, stdio: 'pipe' });
  notes.push('f11p reschedule fit: two scenarios, and the single-service rule is shown to disagree');
} catch (e) {
  if (e.status === 3) notes.push('f11p reschedule fit: skipped, python3 unavailable');
  else errors.push('f11p reschedule fit: ' + String((e.stdout || e.stderr || e.message)).split('\n').filter(l => l.startsWith('FAIL')).join(' | '));
}
if (!draftOnDisk('op1p')) skipDraft('op1p');
else try {
  /* structural TEXT checks — not a parser; they catch the defect class a human review caught */
  const st = checkOp1pStructure(root);
  for (const f of st.fail) errors.push('op1p structure: ' + f);
  if (!st.fail.length) notes.push('op1p structure: no comma before a closing paren, parens balance, dollar quotes balanced');
} catch (e) { errors.push('op1p structure: ' + e.message); }
if (!draftOnDisk('op1p')) skipDraft('op1p');
else try {
  execFileSync(process.execPath, ['scripts/test-op1p-structure.mjs'], { cwd: root, stdio: 'pipe' });
  notes.push('op1p structure fixtures: three defects, each caught by its named text check');
} catch (e) {
  errors.push('op1p structure fixtures: ' + String((e.stdout || e.stderr || e.message)).split('\n').filter(l => l.startsWith('FAIL')).join(' | '));
}
if (!draftOnDisk('op1p')) skipDraft('op1p');
else try {
  /* the fixtures prove each assertion bites on the omission it names */
  execFileSync(process.execPath, ['scripts/test-op1p-grant-fixtures.mjs'], { cwd: root, stdio: 'pipe' });
  notes.push('op1p grant fixtures: four omissions, each caught by its named assertion');
} catch (e) {
  errors.push('op1p grant fixtures: ' + String((e.stdout || e.stderr || e.message)).split('\n').filter(l => l.startsWith('FAIL')).join(' | '));
}

/* 8. the dashboard's language switch must repaint every data tab.
   A tab left out of the repaint list keeps the HTML it was drawn with, and the page's text
   translator only swaps whole nodes that match a dictionary entry — so a composed line
   ("2 orders", "19 Dec 2026") stays in the old language beside English labels. That is the
   half-translated English seen on 21 Dec 2026 on the customers tab, which was not in the list.
   Form tabs are exempt on purpose: repainting them would wipe the owner's unsaved typing. */
try {
  const dash = read('dashboard.html');
  const tabs = [...dash.matchAll(/class="tab[^"]*" data-t="([a-z]+)"/g)].map(m => m[1]);
  const map = (dash.match(/var REPAINT=\{([\s\S]*?)\};/) || [])[1] || '';
  const repainted = [...map.matchAll(/([a-z]+):'paint/g)].map(m => m[1]);
  const keepTyping = ['design', 'info'];
  const missing = tabs.filter(t => !repainted.includes(t) && !keepTyping.includes(t));
  if (!tabs.length) errors.push('dashboard.html: no tabs found to check against the language repaint list');
  else if (missing.length) errors.push('dashboard.html: tab(s) missing from the language repaint list: ' + missing.join(', '));
  else notes.push('language switch repaints every data tab (' + repainted.length + '), form tabs keep typing');
} catch (e) { errors.push('language repaint list: ' + e.message); }

/* the product feed Google reads: a sold-out item used to be dropped and an imageless item used to
   ship with no g:image_link, so Google rejected it on every read */
try {
  execFileSync(process.execPath, ['scripts/test-feed.mjs'], { cwd: root, stdio: 'pipe' });
  notes.push('product feed: sold-out items stay marked out_of_stock, imageless items are left out, every item has an image');
} catch (e) {
  errors.push('product feed: ' + String((e.stdout || e.stderr || e.message)).split('\n').filter(l => l.startsWith('FAIL')).join(' | '));
}

/* نوع المحل في شاشة السجل: الحقل اللي كان بيتسجل وبيتخبّى ورا رسالة عامة. الفيكستشر
   بيشغّل hRow على صف بنفس شكل اللي جاي من السيرفر، وبيثبّت إن السطر بيظهر لما السلوك
   يفضل زي ما هو، وما يتكررش لما النوع نفسه يتغيّر معاه، وما فيه قيمة خام على الشاشة. */
try {
  execFileSync(process.execPath, ['scripts/test-history-template.mjs'], { cwd: root, stdio: 'pipe' });
  notes.push('history: a same-behaviour business-type change names both types from the approved labels; a change with the behaviour prints once, not twice');
} catch (e) {
  errors.push('history template field: ' + String((e.stdout || e.stderr || e.message)).split('\n').filter(l => /AssertionError|Error:|must /.test(l)).join(' | '));
}

notes.push('live security gates: run "node scripts/security-check.mjs" (network; proves create-shop and the auth layer on the deployed site)');
console.log('pages checked: ' + pages.length);
for (const n of notes) console.log('  note: ' + n);
if (errors.length) {
  console.error('\nFAILED with ' + errors.length + ' problem(s):');
  for (const e of errors) console.error('  - ' + e);
  process.exit(1);
}
console.log('\nall checks passed');
