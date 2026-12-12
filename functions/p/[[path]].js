/* /p/<handle> — صفحة العرض العامة. الرابط النضيف ده هو اللي بيتبعت للعميل،
   والصفحة نفسها هي present.html، وبتقرا الهاندل من المسار. */
const SEC = {
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'strict-origin-when-cross-origin',
  'strict-transport-security': 'max-age=31536000; includeSubDomains',
  'permissions-policy': 'geolocation=(), microphone=(), camera=(), payment=()',
  'content-security-policy': "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; font-src 'self'; img-src 'self' data: blob: https:; connect-src 'self' https://*.supabase.co; frame-ancestors 'self'; base-uri 'self'; object-src 'none'; form-action 'self'"
};

export async function onRequest(context) {
  const { request, env } = context;
  const url = new URL(request.url);
  const handle = decodeURIComponent(url.pathname.replace(/^\/p\/?/, '').split('/')[0] || '');
  if (!handle) return new Response('Not found', { status: 404, headers: SEC });
  const assetUrl = new URL('/present.html', url);
  const res = await env.ASSETS.fetch(new Request(assetUrl.toString(), { method: 'GET' }));
  if (!res.ok) return new Response('Not found', { status: 404, headers: SEC });
  const html = await res.text();
  return new Response(html, {
    status: 200,
    headers: Object.assign({ 'content-type': 'text/html; charset=utf-8', 'cache-control': 'public, max-age=0, must-revalidate' }, SEC)
  });
}
