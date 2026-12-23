/* /api/create-shop — the one anonymous endpoint that mints a shop, so it is the one
   worth farming. Turnstile is verified here, server-side, before shop_create is called
   with the caller's own token: a request with no token or a bad token never reaches the RPC.
   Needs one Cloudflare Pages environment variable: TURNSTILE_SECRET. */
const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';

export async function onRequestPost({ request, env }) {
  const secret = env && env.TURNSTILE_SECRET;
  if (!secret) return json({ ok: false, error: 'captcha_not_configured' }, 501);

  const auth = request.headers.get('Authorization') || '';
  if (!/^Bearer\s+\S+$/.test(auth.trim())) return json({ ok: false, error: 'auth_required' }, 401);

  let body;
  try { body = await request.json(); } catch (e) { return json({ ok: false, error: 'bad_body' }, 400); }
  const token = String(body.token || '').trim();
  if (!token) return json({ ok: false, error: 'captcha_required' }, 400);

  const form = new FormData();
  form.append('secret', secret);
  form.append('response', token);
  const ip = request.headers.get('CF-Connecting-IP');
  if (ip) form.append('remoteip', ip);

  let ok = false;
  try {
    const v = await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify', { method: 'POST', body: form });
    const vj = await v.json();
    ok = !!(vj && vj.success === true);
  } catch (e) { ok = false; }
  if (!ok) return json({ ok: false, error: 'captcha_failed' }, 403);

  const r = await fetch(SB_URL + '/rest/v1/rpc/shop_create', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', apikey: SB_KEY, Authorization: auth },
    /* الزرار اللي صاحب المحل اختاره: booking / order / cart. أي حاجة تانية بترجع للقالب */
    body: JSON.stringify({ p_template: body.template || '', p_name: body.name || '', p_theme: body.theme || {},
      p_action: (['booking','order','cart'].indexOf(String(body.action || '')) >= 0) ? String(body.action) : null })
  });
  const text = await r.text();
  return new Response(text, { status: r.status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
}

const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
