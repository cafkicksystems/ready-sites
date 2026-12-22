/* رفع إيصال التحويل: المكان الوحيد اللي بيعمل صف دفع.
   الصورة بتوصل هنا، البايتات اللي بنحسبها هي نفسها اللي بتتخزن، والبصمة والتوقيع
   بيتحسبوا في السيرفر. العميل ما يقدرش يعمل الصف بنفسه لأن الدالة بتطلب توقيع
   بالسر اللي في بيئة Pages ومش موجود في أي مكان تاني. */

const SB = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const ANON = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';
const BUCKET = 'billing';
const MAX_BYTES = 6 * 1024 * 1024;
const OK_TYPES = ['image/jpeg', 'image/png', 'image/webp'];

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });

const hex = (buf) => [...new Uint8Array(buf)].map(b => b.toString(16).padStart(2, '0')).join('');

async function sha256Hex(bytes) {
  return hex(await crypto.subtle.digest('SHA-256', bytes));
}

/* نفس صيغة private.proof_sig في القاعدة: hex(HMAC_SHA256(secret, slug|sha|ref|phone|ts)) */
async function proofSig(secretHex, slug, sha, ref, phone, ts) {
  const keyBytes = new Uint8Array(secretHex.match(/.{2}/g).map(h => parseInt(h, 16)));
  const key = await crypto.subtle.importKey('raw', keyBytes, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const msg = new TextEncoder().encode(`${slug}|${sha}|${ref}|${phone}|${ts}`);
  return hex(await crypto.subtle.sign('HMAC', key, msg));
}

export async function onRequestPost({ request, env }) {
  const secret = env.PROOF_SECRET || '';
  if (!/^[0-9a-f]{64}$/.test(secret)) return json({ ok: false, error: 'unconfigured' }, 500);
  const auth = request.headers.get('authorization') || '';
  const token = auth.replace(/^Bearer\s+/i, '').trim();
  if (!token) return json({ ok: false, error: 'auth' }, 401);

  let form;
  try { form = await request.formData(); } catch (e) { return json({ ok: false, error: 'form' }, 400); }
  const file = form.get('proof');
  const slug = String(form.get('slug') || '').trim();
  const ref = String(form.get('ref') || '').trim().toUpperCase().replace(/\s+/g, '');
  const phone = String(form.get('phone') || '').replace(/\D/g, '');
  const note = String(form.get('note') || '').slice(0, 300);
  const method = String(form.get('method') || 'instapay').slice(0, 20);
  if (!file || typeof file === 'string') return json({ ok: false, error: 'proof' }, 400);
  if (!slug) return json({ ok: false, error: 'slug' }, 400);
  if (file.size > MAX_BYTES) return json({ ok: false, error: 'big' }, 413);
  const type = (file.type || '').toLowerCase();
  if (!OK_TYPES.includes(type)) return json({ ok: false, error: 'type' }, 415);

  /* الصورة اللي بنحسب بصمتها هي نفسها اللي بتتخزن: بنقرا البايتات مرة واحدة */
  const bytes = new Uint8Array(await file.arrayBuffer());
  const sha = await sha256Hex(bytes);

  const ts = Math.floor(Date.now() / 1000);
  const ext = type === 'image/png' ? 'png' : (type === 'image/webp' ? 'webp' : 'jpg');
  const path = `${slug}/${ts}-${sha.slice(0, 12)}.${ext}`;

  const up = await fetch(`${SB}/storage/v1/object/${BUCKET}/${path}`, {
    method: 'POST',
    headers: { apikey: ANON, authorization: `Bearer ${token}`, 'content-type': type, 'x-upsert': 'false' },
    body: bytes
  });
  if (!up.ok) return json({ ok: false, error: 'upload', detail: (await up.text()).slice(0, 200) }, 502);

  const sig = await proofSig(secret, slug, sha, ref, phone, ts);
  const rpc = await fetch(`${SB}/rest/v1/rpc/shop_payment_create`, {
    method: 'POST',
    headers: { apikey: ANON, authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({
      p_slug: slug, p_method: method, p_proof_path: path, p_note: note,
      p_ref: ref, p_phone: phone, p_sha256: sha, p_bytes: bytes.length, p_ts: ts, p_sig: sig
    })
  });
  const out = await rpc.json().catch(() => ({ ok: false, error: 'rpc' }));
  return json(out, rpc.ok ? 200 : 502);
}

export async function onRequestGet() {
  return json({ ok: false, error: 'post_only' }, 405);
}
