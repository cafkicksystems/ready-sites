/* الحارس: الفحص مايبتديش من غير هدف، ومايكتبش على الموقع الحقيقي غير بمحل مؤقت وبإقرار. */
import assert from 'node:assert/strict';
import { checkSmokeTarget } from '../_guard.mjs';

const refuses = (opts, why) => assert.throws(() => checkSmokeTarget(opts), /refused/, why);
const allows = (opts, why) => assert.deepEqual(checkSmokeTarget(opts).ok, true, why);

refuses({ shop: 'zzqa-smoke-1' }, 'no base at all');
refuses({ base: '', shop: 'zzqa-smoke-1' }, 'empty base');
refuses({ base: 'http://localhost:8788' }, 'no shop');
refuses({ base: 'https://readysites-eg.pages.dev', shop: 'zzqa-smoke-1' }, 'live without --live');
refuses({ base: 'https://readysites-eg.pages.dev', shop: 'fixture-cafe', live: true }, 'a shop we keep, even with --live');
refuses({ base: 'https://readysites-eg.pages.dev', shop: 'hlwyat-alsaada', live: true }, 'a real shop is not a smoke target');
allows({ base: 'http://localhost:8788', shop: 'zzqa-smoke-1' }, 'local run needs no --live');
allows({ base: 'http://127.0.0.1:8788', shop: 'hlwyat-alsaada' }, 'local run may use any shop');
assert.equal(checkSmokeTarget({ base: 'https://readysites-eg.pages.dev', shop: 'zzqa-smoke-1', live: true }).live, true,
  'live is recognised');
assert.equal(checkSmokeTarget({ base: 'http://localhost:8788', shop: 'zzqa-smoke-1' }).live, false, 'local is not live');
console.log('smoke guard: all checks passed');
