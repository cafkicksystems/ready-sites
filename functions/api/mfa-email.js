/* /api/mfa-email — the email code, the second way in next to the authenticator app.
   The code is made here, never in the browser, and only its hash reaches the database.
   Sending goes out through the project's own Gmail SMTP (the one Supabase Auth already uses),
   with the password in the MFA_SMTP_PASS environment variable. No paid provider.

   Two rules this endpoint keeps:
   - the caller must already be signed in with a password (a valid access token), so the email
     code is never a way in on its own;
   - the code lives 10 minutes, allows 5 attempts, and sending is rate limited in the database. */

import { connect } from 'cloudflare:sockets';

const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';
const FROM_NAME = 'Ready Sites';
const FROM_EMAIL = 'cafkicksystems@gmail.com';

export async function onRequestPost({ request, env }) {
  const auth = request.headers.get('Authorization') || '';
  if (!/^Bearer\s+\S+$/.test(auth.trim())) return json({ ok: false, error: 'auth_required' }, 401);

  let body;
  try { body = await request.json(); } catch (e) { return json({ ok: false, error: 'bad_body' }, 400); }
  const action = String(body.action || 'send');

  /* تشخيص مؤقت: أسماء المتغيرات الموجودة بس (مش قيمها)، وللمشرفين فقط —
     عشان نعرف إذا كان السر اتحفظ باسم تاني أو في بيئة تانية. بيتشال بعد ما يخلص. */
  if (action === 'diag') {
    const gate = await rpc('console_shop_logo', { p_slug: 'caf-f5ed2' }, auth);
    if (!gate || gate.ok !== true) return json({ ok: false, error: 'auth' }, 403);
    return json({ ok: true, keys: Object.keys(env || {}).sort() }, 200);
  }

  if (action === 'verify') {
    const hash = await sha256(String(body.code || '').trim());
    const r = await rpc('console_email_code_check', { p_hash: hash }, auth);
    if (!r) return json({ ok: false, error: 'server' }, 502);
    return json(r, r.ok ? 200 : 400);
  }

  const pass = env && env.MFA_SMTP_PASS;
  if (!pass) return json({ ok: false, error: 'mail_not_configured' }, 503);

  const code = String(Math.floor(100000 + Math.random() * 900000));
  const hash = await sha256(code);
  const store = await rpc('console_email_code_store', { p_hash: hash }, auth);
  if (!store || store.ok !== true) return json(store || { ok: false, error: 'server' }, 400);

  try {
    await sendMail(env, store.email || FROM_EMAIL, code);
  } catch (e) {
    return json({ ok: false, error: 'mail_failed', detail: String((e && e.message) || e).slice(0, 160) }, 502);
  }
  return json({ ok: true, email: store.email || FROM_EMAIL, expires_in: store.expires_in || 600 }, 200);
}

async function rpc(fn, body, auth) {
  const r = await fetch(SB_URL + '/rest/v1/rpc/' + fn, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', apikey: SB_KEY, Authorization: auth.trim() },
    body: JSON.stringify(body)
  });
  if (!r.ok) return null;
  try { return await r.json(); } catch (e) { return null; }
}

async function sha256(s) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map(b => b.toString(16).padStart(2, '0')).join('');
}

/* SMTP مباشر على 465 (TLS من أول اتصال). مفيش مكتبات: EHLO، AUTH LOGIN، ثم الرسالة. */
async function sendMail(env, to, code) {
  const host = env.MFA_SMTP_HOST || 'smtp.gmail.com';
  const port = Number(env.MFA_SMTP_PORT || 465);
  const user = env.MFA_SMTP_USER || FROM_EMAIL;
  const pass = env.MFA_SMTP_PASS;

  const sock = connect({ hostname: host, port: port, secureTransport: 'on' });
  const writer = sock.writable.getWriter();
  const reader = sock.readable.getReader();
  const enc = new TextEncoder();
  const dec = new TextDecoder();
  let buf = '';

  async function readReply() {
    for (;;) {
      const idx = buf.indexOf('\n');
      if (idx >= 0) {
        const lines = [];
        let line;
        do {
          const i2 = buf.indexOf('\n');
          if (i2 < 0) break;
          line = buf.slice(0, i2 + 1);
          buf = buf.slice(i2 + 1);
          lines.push(line.trim());
        } while (/^\d{3}-/.test(line));
        const last = lines[lines.length - 1] || '';
        return { code: Number(last.slice(0, 3)), text: lines.join(' ') };
      }
      const { value, done } = await reader.read();
      if (done) throw new Error('smtp closed');
      buf += dec.decode(value, { stream: true });
    }
  }
  async function send(line) { await writer.write(enc.encode(line + '\r\n')); }

  try {
    let r = await readReply();
    if (r.code !== 220) throw new Error('smtp greeting ' + r.code);
    await send('EHLO readysites-eg.pages.dev');
    r = await readReply();
    if (r.code !== 250) throw new Error('ehlo ' + r.code);
    await send('AUTH LOGIN');
    r = await readReply();
    if (r.code !== 334) throw new Error('auth ' + r.code);
    await send(b64(user));
    r = await readReply();
    if (r.code !== 334) throw new Error('auth user ' + r.code);
    await send(b64(pass));
    r = await readReply();
    if (r.code !== 235) throw new Error('auth failed ' + r.code);
    await send('MAIL FROM:<' + user + '>');
    r = await readReply();
    if (r.code !== 250) throw new Error('mail from ' + r.code);
    await send('RCPT TO:<' + to + '>');
    r = await readReply();
    if (r.code !== 250 && r.code !== 251) throw new Error('rcpt ' + r.code);
    await send('DATA');
    r = await readReply();
    if (r.code !== 354) throw new Error('data ' + r.code);

    const msg = [
      'From: "' + FROM_NAME + '" <' + user + '>',
      'To: <' + to + '>',
      'Subject: =?UTF-8?B?' + b64('كود الدخول — ReadySites') + '?=',
      'MIME-Version: 1.0',
      'Content-Type: text/plain; charset="UTF-8"',
      'Content-Transfer-Encoding: base64',
      'Date: ' + new Date().toUTCString(),
      '',
      b64('كود الدخول بتاعك: ' + code + '\r\n\r\nالكود صالح ١٠ دقايق وبيسأل عليه مرة واحدة. لو مش انت اللي طلبته، غيّر باسورد حسابك حالًا.\r\n\r\n— ReadySites')
    ].join('\r\n');
    await send(msg + '\r\n.');
    r = await readReply();
    if (r.code !== 250) throw new Error('send ' + r.code);
    await send('QUIT').catch(() => {});
    return true;
  } finally {
    try { reader.releaseLock(); } catch (e) {}
    try { await sock.close(); } catch (e) {}
  }
}

function b64(s) {
  const bytes = new TextEncoder().encode(s);
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}

const json = (o, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
