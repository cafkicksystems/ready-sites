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
