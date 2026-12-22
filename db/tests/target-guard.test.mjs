import assert from 'node:assert/strict';
import { requireTarget } from './_target.mjs';

/* الحارس نفسه: يرفض قبل أي اتصال، والاختبار ده ما بيعملش أي اتصال بقاعدة */
const noTarget = (() => { try { requireTarget([]); return null; } catch (e) { return e.message; } })();
assert.match(noTarget, /^refused: no disposable target/, 'no target is refused');
assert.match((() => { try { requireTarget(['--db', '']); } catch (e) { return e.message; } })(), /^refused: no disposable target/, 'empty target is refused');
assert.match((() => { try { requireTarget(['--db', 'host=aws-1-eu-west-1.pooler.supabase.com dbname=postgres']); } catch (e) { return e.message; } })(), /^refused: the target looks like a real endpoint/, 'a real-looking endpoint is refused');
assert.match((() => { try { requireTarget(['--db', 'pglite:mem:ok']); } catch (e) { return e.message; } })(), /^refused: target must be/, 'a malformed target is refused');
assert.equal(requireTarget(['--db', 'pglite:mem:zzqa-run-1']), 'zzqa-run-1', 'a disposable target is accepted');
console.log('Target guard: refuses with no target, an empty target, a real-looking endpoint and a malformed target, before any connection; accepts only pglite:mem:<name>.');
