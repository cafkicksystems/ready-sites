import assert from 'node:assert/strict';
import net from 'node:net';
import dns from 'node:dns';
import { requireTarget, requireLocalPg } from './_target.mjs';

/* الحارس نفسه: يرفض قبل أي اتصال، والاختبار ده ما بيعملش أي اتصال بقاعدة.

   عيّنة «العنوان الحقيقي» في الاختبار ده ملفّقة من غير أي حاجة حقيقية:
   المضيف تحت .invalid (نطاق محفوظ في RFC 2606 وعمره ما بيتحلّ)، وكل حاجة فيه
   مكتوبة placeholder. مفيش أي سلسلة هنا متاخدة من مشروع أو مزوّد أو اتصال حقيقي. */
const FAKE_ENDPOINT = 'host=db.zzqa-placeholder.invalid port=5432 dbname=zzqa user=placeholder password=placeholder';
const FAKE_HOST = 'db.zzqa-placeholder.invalid';

const msg = (argv) => { try { requireTarget(argv); return null; } catch (e) { return e.message; } };

assert.match(msg([]), /^refused: no disposable target/, 'no target is refused');
assert.match(msg(['--db', '']), /^refused: no disposable target/, 'empty target is refused');
assert.match(msg(['--db', FAKE_ENDPOINT]), /^refused: the target looks like a real endpoint/, 'a production-shaped endpoint is refused');
assert.match(msg(['--db', 'pglite:mem:ok']), /^refused: target must be/, 'a malformed target is refused');
assert.equal(requireTarget(['--db', 'pglite:mem:zzqa-run-1']), 'zzqa-run-1', 'a disposable target is accepted');

/* العيّنة ملفّقة: نطاق محفوظ ما بيتحلّش أبداً */
assert.match(FAKE_HOST, /\.invalid$/, 'the sample host is under the reserved .invalid domain');
const resolved = await new Promise((done) => {
  const t = setTimeout(() => done('timeout'), 4000);
  dns.lookup(FAKE_HOST, (err, addr) => { clearTimeout(t); done(err ? err.code || err.message : addr); });
});
assert.ok(resolved !== 'timeout', 'the lookup finished');
assert.notEqual(typeof resolved === 'string' && /^\d+\.\d+\.\d+\.\d+$/.test(resolved), true, 'the sample host does not resolve to an address');
console.log('sample host lookup:', resolved);

/* ولا اتصال اتحاول: عدّاد على net.connect بيتأكد إن الرفض بيحصل قبل أي مقبس */
let sockets = 0;
const realConnect = net.connect;
net.connect = function (...a) { sockets++; return realConnect.apply(this, a); };
const refused = msg(['--db', FAKE_ENDPOINT]);
net.connect = realConnect;
assert.match(refused, /refused/);
assert.equal(sockets, 0, 'no socket was opened for the refused target');

/* ولا متغير بيئة بيغيّر الهدف: الهدف من argv بس */
process.env.DATABASE_URL = 'postgres://placeholder:placeholder@db.zzqa-placeholder.invalid:5432/zzqa';
process.env.PGHOST = FAKE_HOST;
assert.match(msg([]), /^refused: no disposable target/, 'env cannot supply a target');
assert.equal(requireTarget(['--db', 'pglite:mem:zzqa-run-2']), 'zzqa-run-2', 'env cannot change an accepted target');


/* ونفس الحارس للكلاستر المحلي: مفيش هدف، ولا حاجة بتشبه الإنتاج، والمنفذ محلي */
const pmsg = (argv) => { try { requireLocalPg(argv); return null; } catch (e) { return e.message; } };
assert.match(pmsg([]), /^refused: no local cluster/, 'no local cluster is refused');
assert.match(pmsg(['--pg', FAKE_ENDPOINT]), /^refused: the target looks like a real endpoint/, 'a production-shaped pg target is refused');
assert.match(pmsg(['--pg', 'pg:local:0']), /^refused: target must be pg:local/, 'a malformed pg target is refused');
assert.match(pmsg(['--pg', 'pg:local:99999']), /^refused: port out of range/, 'an out-of-range port is refused');
assert.equal(requireLocalPg(['--pg', 'pg:local:55440']), 55440, 'a disposable local port is accepted');
console.log('Local-cluster guard: refuses with no target, a production-shaped target, a malformed one and an out-of-range port; accepts pg:local:<port>.');

console.log('Target guard: refuses with no target, an empty target, a production-shaped (invented, non-resolving) endpoint and a malformed target, before any connection; opens no socket; env cannot supply or change the target; accepts only pglite:mem:<name>.');
