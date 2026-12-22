/* حارس هدف الاختبار: مفيش تشغيل من غير هدف مؤقت يسلّمه اللي بيشغّل،
   ومفيش هدف حقيقي يعدي. الحارس بيتنادى قبل أي اتصال، والملف ده ما بيعرفش
   أي بيانات اعتماد ولا بيقرا متغيرات بيئة. */
const REAL = /supabase|pooler|amazonaws|rds\.|\.supabase\.|postgres(ql)?:\/\/|host=|password=/i;

export function requireTarget(argv = process.argv.slice(2)) {
  const i = argv.indexOf('--db');
  const target = i >= 0 ? String(argv[i + 1] || '').trim() : '';
  if (!target) {
    throw new Error('refused: no disposable target was handed to this run; pass --db pglite:mem:<name>');
  }
  if (REAL.test(target)) {
    throw new Error('refused: the target looks like a real endpoint; this runner only runs on a disposable local instance');
  }
  if (!/^pglite:mem:[a-z0-9-]{4,}$/.test(target)) {
    throw new Error('refused: target must be pglite:mem:<name>, a disposable local instance');
  }
  return target.replace(/^pglite:mem:/, '');
}

export const refuseBeforeConnect = (fn) => {
  let touched = false;
  const probe = { get touched() { return touched; } };
  try { fn(); } catch (e) { return { refused: true, message: e.message, touched }; }
  touched = true;
  return { refused: false, message: 'guard did not refuse', touched };
};

import { mkdtempSync, rmSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

/* قاعدة مؤقتة على القرص: بتتعمل قبل التشغيل وبتتشال في الآخر،
   في النجاح وفي الفشل، والسطرين بيطبعوا عشان التمحي بيبان مش يتقال. */
export function openRun(name) {
  const dir = mkdtempSync(join(tmpdir(), 'rs-test-' + name + '-'));
  console.log('target created: ' + dir);
  let done = false;
  const finish = () => {
    if (done) return;
    done = true;
    try { rmSync(dir, { recursive: true, force: true }); } catch (e) {}
    console.log('target removed: ' + dir + (existsSync(dir) ? ' (STILL THERE)' : ''));
    if (existsSync(dir)) process.exitCode = 1;
  };
  process.on('exit', finish);
  process.on('uncaughtException', (e) => { finish(); console.error(e); process.exit(1); });
  process.on('unhandledRejection', (e) => { finish(); console.error(e); process.exit(1); });
  return { dir, finish };
}

/* هدف حقيقي محلي (جلسات متعددة) — للاختبار اللي محتاج تزامن فعلي.
   نفس الحارس: لازم يتسلّمه اللي بيشغّل، وممنوع أي حاجة بتشبه الإنتاج، والمنفذ محلي. */
export function requireLocalPg(argv = process.argv.slice(2)) {
  const i = argv.indexOf('--pg');
  const target = i >= 0 ? String(argv[i + 1] || '').trim() : '';
  if (!target) {
    throw new Error('refused: no local cluster was handed to this run; pass --pg pg:local:<port>');
  }
  if (REAL.test(target)) {
    throw new Error('refused: the target looks like a real endpoint; this runner only runs on a disposable local instance');
  }
  const m = /^pg:local:(\d{4,5})$/.exec(target);
  if (!m) throw new Error('refused: target must be pg:local:<port>, a disposable local cluster');
  const port = Number(m[1]);
  if (port < 1024 || port > 65535) throw new Error('refused: port out of range for a local cluster');
  return port;
}
