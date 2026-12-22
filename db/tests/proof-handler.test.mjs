/* معالج الرفع نفسه: بيتنفّذ هنا في Node بستَب على fetch، مش في بيئة Workers.
   اللي بيتأكد منه: لما القاعدة ترفض، الصورة بتتشال فعلاً من التخزين — والرد
   بيقول لو الشيل نجح؛ ولو الشيل نفسه فشل أو وقع، الرفض بيرجع ومعاه proof_deleted:false
   (يعني الملف فضل مكانه) بدل ما الكلام يبان كأنه اتشال.
   كمان: لما حد الرفع يرفض، البايتات ما بتتخزنش أصلاً. */
import assert from 'node:assert/strict';
import { onRequestPost } from '../../functions/api/proof.js';

const SECRET = 'ab'.repeat(32);
const calls = [];
const jsonRes = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } });

function stubFetch({ rpc = { ok: true, id: 1 }, del = 'ok', gate = { ok: true } } = {}) {
  calls.length = 0;
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    const method = (init.method || 'GET').toUpperCase();
    calls.push({ u, method });
    if (u.includes('/rpc/payment_upload_gate')) return jsonRes(gate);
    if (u.includes('/rpc/shop_payment_create')) return jsonRes(rpc);
    if (u.includes('/storage/v1/object/') && method === 'POST') return new Response('', { status: 200 });
    if (u.includes('/storage/v1/object/') && method === 'DELETE') {
      if (del === 'throw') throw new Error('storage unreachable');
      if (del === 'fail') return new Response('denied', { status: 403 });
      return new Response('', { status: 200 });
    }
    return jsonRes({ unexpected: u }, 500);
  };
}

const makeRequest = () => {
  const form = new FormData();
  form.set('proof', new File([new Uint8Array([1, 2, 3, 4, 5])], 'receipt.jpg', { type: 'image/jpeg' }));
  form.set('slug', 'zzqa-handler');
  form.set('ref', 'REF 12345');
  form.set('phone', '01000000000');
  form.set('note', 'qa');
  return new Request('https://example.invalid/api/proof', {
    method: 'POST', headers: { authorization: 'Bearer zzqa-token' }, body: form
  });
};
const env = { PROOF_SECRET: SECRET };

/* ١) نجاح: رفع مرة، من غير أي شيل */
stubFetch({ rpc: { ok: true, id: 7 } });
let res = await onRequestPost({ request: makeRequest(), env });
let body = await res.json();
assert.equal(body.ok, true, 'an accepted request succeeds');
assert.equal(calls.filter(c => c.method === 'POST' && c.u.includes('/storage/')).length, 1, 'the bytes are stored once');
assert.equal(calls.filter(c => c.method === 'DELETE').length, 0, 'nothing is deleted on success');
assert.equal(calls[0].u.includes('payment_upload_gate'), true, 'the upload gate is asked before anything is stored');

/* ٢) رفض والقاعدة رجّعت replay: الصورة بتتشال */
stubFetch({ rpc: { ok: false, error: 'replay' } });
res = await onRequestPost({ request: makeRequest(), env });
body = await res.json();
const del = calls.filter(c => c.method === 'DELETE');
assert.equal(body.error, 'replay', 'the refusal is passed back');
assert.equal(body.proof_deleted, true, 'and the object was deleted');
assert.equal(del.length, 1, 'one delete call');
const uploadPath = calls.find(c => c.method === 'POST' && c.u.includes('/storage/')).u.split('/object/billing/')[1];
const deletedPath = del[0].u.split('/object/billing/')[1];
assert.equal(deletedPath, uploadPath, 'the deleted object is the one that was just stored');
console.log('refused submission: object deleted, path matches the upload: ' + deletedPath);

/* ٣) الشيل نفسه رفض (403): الرفض بيرجع، والرد بيقول إن الملف فضل */
stubFetch({ rpc: { ok: false, error: 'ref_used' }, del: 'fail' });
res = await onRequestPost({ request: makeRequest(), env });
body = await res.json();
assert.equal(body.error, 'ref_used');
assert.equal(body.proof_deleted, false, 'a failed delete is reported as a leftover object, not hidden');
console.log('refused submission with a failing delete: proof_deleted=false (the object stays, and the reply says so)');

/* ٤) الشيل وقع (شبكة): الرفض لسه بيرجع، من غير ما الطلب يتفشّل */
stubFetch({ rpc: { ok: false, error: 'slow' }, del: 'throw' });
res = await onRequestPost({ request: makeRequest(), env });
body = await res.json();
assert.equal(body.error, 'slow', 'a throwing delete does not turn the refusal into a 500');
assert.equal(body.proof_deleted, false);
console.log('refused submission with a throwing delete: the refusal still returns, proof_deleted=false');

/* ٥) حد الرفع: البايتات ما تتخزنش أصلاً */
stubFetch({ gate: { ok: false, error: 'busy', retry_after: 600, window: '10 minutes', limit: 6 } });
res = await onRequestPost({ request: makeRequest(), env });
body = await res.json();
assert.equal(res.status, 429, 'the upload is refused with 429');
assert.equal(body.error, 'busy');
assert.equal(body.retry_after, 600, 'and the caller is told when to come back');
assert.equal(calls.filter(c => c.method === 'POST' && c.u.includes('/storage/')).length, 0, 'no bytes were stored');
console.log('upload limit hit: 429 with retry_after 600, and nothing was stored');

console.log('Proof handler (executed in Node with a stubbed fetch, not the Workers runtime): refusals delete the stored object and report whether the delete worked; a failed or throwing delete is reported, never hidden; a rate-limited upload stores nothing.');
