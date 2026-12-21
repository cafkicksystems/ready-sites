/* /confirm?token_hash=...&type=signup — the link a client clicks.
   The email link points at our own host, and this function does the exchange with
   Supabase on the server, so the browser never shows a supabase.co address. The
   function returns the same redirect the auth service would have sent, which lands
   on /welcome with the session in the fragment.
   If the auth service answers with anything but a redirect, we send the person to
   /welcome's expired state rather than to a raw error page. */
const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';

export async function onRequestGet({ request }) {
  const u = new URL(request.url);
  const token = u.searchParams.get('token_hash') || u.searchParams.get('token') || '';
  const type = u.searchParams.get('type') || 'signup';
  /* a signup confirmation lands back in the funnel, where his saved choices are waiting and the
     last step is one button; a password recovery still lands on /welcome, which owns that flow */
  const landing = (type === 'recovery') ? '/welcome' : '/start';
  const done = (hash) => Response.redirect(new URL(landing + (hash || ''), u.origin).toString(), 302);
  if (!token) return done('#error_code=missing_token');
  const target = SB_URL + '/auth/v1/verify?token=' + encodeURIComponent(token) +
    '&type=' + encodeURIComponent(type) +
    '&redirect_to=' + encodeURIComponent(u.origin + '/welcome');
  let r;
  try {
    r = await fetch(target, { redirect: 'manual', headers: { apikey: SB_KEY } });
  } catch (e) {
    return done('#error_code=network');
  }
  const loc = r.headers.get('location');
  if (loc) {
    /* the auth service points at our own /welcome; keep it there and never leak its host */
    try {
      const to = new URL(loc);
      return done(to.hash || '');
    } catch (e) {
      return done('#error_code=bad_redirect');
    }
  }
  return done('#error_code=otp_expired');
}
