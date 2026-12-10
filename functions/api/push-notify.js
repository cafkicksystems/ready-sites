/* /api/push-notify — a customer's browser calls this once, right after an order is created,
   and it wakes the owner's phone. Web Push, no gateway, no account.
   The caller must present the order code and the last four digits of the customer's phone,
   the same proof the tracking page asks for; push_targets() checks it and returns only the
   subscriptions of that order's shop.
   Needs one Cloudflare Pages environment variable: VAPID_JWK (the private P-256 JWK).
   Without it this endpoint answers 501 and nothing pretends to work. */
const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';
const SUBJECT = 'mailto:hello@ready-sites.pages.dev';

const enc = new TextEncoder();
const b64uDec = s => {
  const t = String(s).replace(/-/g, '+').replace(/_/g, '/');
  const bin = atob(t + '='.repeat((4 - (t.length % 4)) % 4));
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
};
const b64uEnc = buf => {
  const b = new Uint8Array(buf);
  let s = '';
  for (let i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};
const cat = (...arrs) => {
  const n = arrs.reduce((a, x) => a + x.length, 0);
  const out = new Uint8Array(n);
  let o = 0;
  for (const a of arrs) { out.set(a, o); o += a.length; }
  return out;
};

async function vapidHeader(endpoint, jwk) {
  const aud = new URL(endpoint).origin;
  const head = b64uEnc(enc.encode(JSON.stringify({ typ: 'JWT', alg: 'ES256' })));
  const body = b64uEnc(enc.encode(JSON.stringify({ aud, exp: Math.floor(Date.now() / 1000) + 6 * 3600, sub: SUBJECT })));
  const unsigned = head + '.' + body;
  const key = await crypto.subtle.importKey('jwk', { kty: 'EC', crv: 'P-256', x: jwk.x, y: jwk.y, d: jwk.d }, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, enc.encode(unsigned));
  const pubRaw = cat(new Uint8Array([4]), b64uDec(jwk.x), b64uDec(jwk.y));
  return 'vapid t=' + unsigned + '.' + b64uEnc(sig) + ', k=' + b64uEnc(pubRaw);
}

export async function encryptPayload(text, p256dhB64, authB64) {
  const uaPublic = b64uDec(p256dhB64);
  const authSecret = b64uDec(authB64);
  const as = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits']);
  const asPublic = new Uint8Array(await crypto.subtle.exportKey('raw', as.publicKey));
  const uaKey = await crypto.subtle.importKey('raw', uaPublic, { name: 'ECDH', namedCurve: 'P-256' }, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: 'ECDH', public: uaKey }, as.privateKey, 256));
  const ikm = await crypto.subtle.importKey('raw', shared, 'HKDF', false, ['deriveBits']);
  const info = cat(enc.encode('WebPush: info\u0000'), uaPublic, asPublic);
  const prkBits = await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt: authSecret, info }, ikm, 256);
  const prk = await crypto.subtle.importKey('raw', new Uint8Array(prkBits), 'HKDF', false, ['deriveBits']);
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const cekBits = await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('Content-Encoding: aes128gcm\u0000') }, prk, 128);
  const nonceBits = await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('Content-Encoding: nonce\u0000') }, prk, 96);
  const cek = await crypto.subtle.importKey('raw', new Uint8Array(cekBits), 'AES-GCM', false, ['encrypt']);
  const plain = cat(enc.encode(text), new Uint8Array([2]));
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: new Uint8Array(nonceBits), tagLength: 128 }, cek, plain));
  const rs = new Uint8Array(4);
  new DataView(rs.buffer).setUint32(0, 4096);
  return cat(salt, rs, new Uint8Array([asPublic.length]), asPublic, ct);
}

export async function onRequestGet({ env }) {
  return json({ configured: !!(env && env.VAPID_JWK) });
}

export async function onRequestPost({ request, env }) {
  const jwkRaw = env && env.VAPID_JWK;
  if (!jwkRaw) return json({ ok: false, error: 'push_not_configured' }, 501);
  let jwk;
  try { jwk = JSON.parse(jwkRaw); } catch (e) { return json({ ok: false, error: 'bad_key' }, 500); }

  let body;
  try { body = await request.json(); } catch (e) { return json({ ok: false, error: 'bad_body' }, 400); }
  const code = String(body.code || '').trim();
  const phone = String(body.phone || '').trim();
  if (code.length < 4 || phone.replace(/\D/g, '').length < 4) return json({ ok: false, error: 'invalid' }, 400);

  const r = await fetch(SB_URL + '/rest/v1/rpc/push_targets', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', apikey: SB_KEY, Authorization: 'Bearer ' + SB_KEY },
    body: JSON.stringify({ p_code: code, p_phone: phone })
  });
  if (!r.ok) return json({ ok: false, error: 'lookup' }, 502);
  const subs = await r.json();
  if (!Array.isArray(subs) || !subs.length) return json({ ok: true, sent: 0 });

  const payload = JSON.stringify({
    title: body.title || 'طلب جديد',
    body: body.text || ('طلب جديد #' + code),
    url: body.url || ('/dashboard?site=' + encodeURIComponent(body.slug || '')),
    tag: 'order-' + code
  });

  let sent = 0;
  const trace = [];
  for (const s of subs.slice(0, 10)) {
    try {
      const auth = await vapidHeader(s.endpoint, jwk);
      const data = await encryptPayload(payload, s.p256dh, s.auth);
      const res = await fetch(s.endpoint, {
        method: 'POST',
        headers: { Authorization: auth, 'Content-Encoding': 'aes128gcm', 'Content-Type': 'application/octet-stream', TTL: '86400', Urgency: 'high' },
        body: data
      });
      const okk = res.ok || res.status === 201;
      if (body.debug) { let t = ''; try { t = (await res.text()).slice(0, 400); } catch (e) {} trace.push({ status: res.status, body: t, endpoint: String(s.endpoint).slice(0, 48) }); }
      await mark(s.endpoint, okk);
      if (okk) sent++;
    } catch (e) {
      if (body.debug) trace.push({ error: String(e).slice(0, 200) });
      await mark(s.endpoint, false);
    }
  }
  return json(body.debug ? { ok: true, sent, trace } : { ok: true, sent });
}

async function mark(endpoint, ok) {
  try {
    await fetch(SB_URL + '/rest/v1/rpc/push_mark', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', apikey: SB_KEY, Authorization: 'Bearer ' + SB_KEY },
      body: JSON.stringify({ p_endpoint: endpoint, p_ok: !!ok })
    });
  } catch (e) {}
}
const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
