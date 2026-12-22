/* كل اسم بتنده عليه الداشبورد لازم يكون موجود.
   الحادثة: paintReports كان بينده isCollected اللي مش معرّفة في أي ملف، فالاستثناء
   وقف باقي الشاشة — بيانات المحل وبطاقة التجهيز مكانوش بيرسموا أصلاً، ومحدش شاف
   ده لأن مفيش فحص بيمسك اسم مش موجود قبل ما الصفحة تفتح.
   الفحص هنا ثابت (مش محتاج قاعدة ولا متصفح): بيقرا dashboard.html، بيجمع كل
   الأسماء المعرّفة فيه، وبيدور على الأسماء اللي بتتبعت كـ callback لدوال المصفوفات
   (.filter(fn), .map(fn), …). أي اسم مش معرّف ولا من الـ builtins = فشل. */
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

/* الصفحة بتحمّل سكربتات تانية (app.js, i18n.js) وأسماء زي esc معرّفة هناك،
   فبنجمع المعرّفات من كل الملفات اللي الصفحة بتحمّلها فعلاً. */
const page = readFileSync(new URL('../../dashboard.html', import.meta.url), 'utf8');
const loaded = [...page.matchAll(/<script[^>]+src=["']([^"']+\.js)[^"']*["']/g)].map(m => m[1]);
const files = ['dashboard.html', ...loaded.filter(f => !/^https?:/.test(f))];
const src = files.map(f => { try { return readFileSync(new URL('../../' + f.replace(/^\//, ''), import.meta.url), 'utf8'); } catch (e) { return ''; } }).join('\n');
console.log('scanned: ' + files.join(', '));

/* (١) المعرّف: function x, function x(), const/let/var x, window.x=, x: function */
const declared = new Set();
for (const m of src.matchAll(/\bfunction\s+([A-Za-z_$][\w$]*)/g)) declared.add(m[1]);
for (const m of src.matchAll(/\b(?:const|let|var)\s+([A-Za-z_$][\w$]*)/g)) declared.add(m[1]);
for (const m of src.matchAll(/window\.([A-Za-z_$][\w$]*)\s*=/g)) declared.add(m[1]);
for (const m of src.matchAll(/^\s*([A-Za-z_$][\w$]*)\s*:\s*(?:async\s*)?function/gm)) declared.add(m[1]);
/* أسماء ظاهرة عالمياً في المتصفح، مسموح بيها */
const BUILTIN = new Set(['Number','String','Boolean','parseInt','parseFloat','isNaN','isFinite','encodeURIComponent',
  'decodeURIComponent','encodeURI','decodeURI','escape','unescape','Date','Math','JSON','Object','Array','RegExp',
  'Symbol','BigInt','Promise','Set','Map','Intl','console','window','document','undefined','null','true','false']);

/* (٢) كل اسم بيتبعت كـ callback لدالة مصفوفة، أو كوسيط أول لـ then/catch */
const refs = new Map();
const pats = [
  /\.(?:filter|map|some|every|forEach|find|findIndex|flatMap|reduce|reduceRight|sort|then|catch|finally)\(\s*([A-Za-z_$][\w$]*)\s*[,)]/g
];
for (const re of pats) for (const m of src.matchAll(re)) {
  if (!refs.has(m[1])) refs.set(m[1], m.index);
}
const missing = [...refs.keys()].filter(n => !declared.has(n) && !BUILTIN.has(n));

/* (٣) الدوال اللي سلسلة الرسم بتنادي عليها، واحدة واحدة */
const chain = ['paintStats','paintOrders','paintProducts','paintReports','paintCustomers','paintWeek','paintDesign','paintSiteRequests','paintInfo','paintChecklist','paintClosedBar','paintBars'];
const missingChain = chain.filter(n => !declared.has(n));

console.log('identifiers passed as callbacks: ' + refs.size);
if (missing.length) console.log('MISSING: ' + JSON.stringify(missing));
assert.deepEqual(missing, [], 'every identifier used as a callback must be defined in the page');
assert.deepEqual(missingChain, [], 'every function in the paint chain must be defined');
console.log('dashboard identifiers: every callback name and every paint-chain function exists');
