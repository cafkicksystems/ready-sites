/* فحص مفاتيح القاموس: كل مفتاح مرة واحدة، ومفيش مفتاح في العربي من غير مقابل في الإنجليزي.
   المفتاح المكرر مش بيبان وقت التشغيل — آخر واحد بيكسب وبس، فالترجمة بتضيع بصمت.
   الاستخدام: node scripts/check-i18n-keys.mjs   (وبيتشغّل كمان جوّه scripts/ci.mjs) */
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

export function checkI18nKeys(root) {
  const src = readFileSync(join(root, 'i18n.js'), 'utf8');
  const lines = src.split('\n');

  /* القاموس جوّه var DICT = { ar: { ... }, en: { ... } } — بنقطع على سطور بداية كل لغة */
  const startAr = lines.findIndex(l => /^\s*ar:\s*\{/.test(l));
  const startEn = lines.findIndex(l => /^\s*en:\s*\{/.test(l));
  if (startAr < 0 || startEn < 0 || startEn < startAr) {
    return { error: 'could not find the ar/en blocks in i18n.js', dups: [], missingEn: [], extraEn: [], ar: 0, en: 0 };
  }
  const endEn = lines.findIndex((l, i) => i > startEn && /^\s*\}\s*;?\s*$/.test(l));
  const blocks = [
    { lang: 'ar', from: startAr, to: startEn - 1 },
    { lang: 'en', from: startEn, to: endEn < 0 ? lines.length - 1 : endEn },
  ];

  const KEY = /['"]([A-Za-z0-9_.]+)['"]\s*:/g;
  const seen = { ar: new Map(), en: new Map() };
  const dups = [];
  for (const b of blocks) {
    for (let i = b.from; i <= b.to; i++) {
      KEY.lastIndex = 0;
      let m;
      while ((m = KEY.exec(lines[i]))) {
        const k = m[1];
        if (seen[b.lang].has(k)) dups.push({ lang: b.lang, key: k, first: seen[b.lang].get(k), again: i + 1 });
        else seen[b.lang].set(k, i + 1);
      }
    }
  }

  /* مفتاح في العربي من غير مقابل إنجليزي بيرجع عربي في الصفحة الإنجليزية */
  const missingEn = [...seen.ar.keys()].filter(k => !seen.en.has(k)).map(k => ({ key: k, line: seen.ar.get(k) }));
  const extraEn = [...seen.en.keys()].filter(k => !seen.ar.has(k)).map(k => ({ key: k, line: seen.en.get(k) }));
  return { dups, missingEn, extraEn, ar: seen.ar.size, en: seen.en.size };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const root = join(dirname(fileURLToPath(import.meta.url)), '..');
  const r = checkI18nKeys(root);
  if (r.error) { console.error(r.error); process.exit(2); }
  console.log(`ar keys: ${r.ar}, en keys: ${r.en}`);
  if (r.dups.length) {
    console.log(`\nDUPLICATE KEYS (${r.dups.length}) — the last one silently wins:`);
    for (const d of r.dups) console.log(`  ${d.lang}  ${d.key}  (line ${d.first} and line ${d.again})`);
  }
  if (r.missingEn.length) {
    console.log(`\nNO ENGLISH ENTRY (${r.missingEn.length}):`);
    for (const m of r.missingEn) console.log(`  ${m.key}  (line ${m.line})`);
  }
  if (r.extraEn.length) {
    console.log(`\nENGLISH-ONLY KEYS (${r.extraEn.length}):`);
    for (const m of r.extraEn) console.log(`  ${m.key}  (line ${m.line})`);
  }
  if (!r.dups.length && !r.missingEn.length && !r.extraEn.length) console.log('\nall good: no duplicates, both languages in step');
  process.exit(r.dups.length || r.missingEn.length ? 1 : 0);
}
