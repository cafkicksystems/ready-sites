/* /site?shop=<handle> was the old shop URL: it still answered 200 with a generic title and no
   share tags, so every shop had a second, worse copy a crawler could find. Nothing links to it
   any more, so it goes permanently to the real shop URL. */
export async function onRequest(context) {
  const url = new URL(context.request.url);
  if (url.searchParams.get('starter') === '1') {
    const previewAsset = url.searchParams.get('trade') === 'studio' ? '/present.html' : '/site.html';
    const asset = await context.env.ASSETS.fetch(new URL(previewAsset, url));
    if (!asset.ok) return new Response('Preview unavailable', {status:503});
    return new Response(asset.body, {headers:{
      'content-type':'text/html; charset=utf-8', 'cache-control':'no-store',
      'x-robots-tag':'noindex, nofollow', 'x-frame-options':'SAMEORIGIN', 'x-content-type-options':'nosniff',
      'referrer-policy':'no-referrer',
      'content-security-policy':"default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; connect-src 'none'; frame-src 'none'; frame-ancestors 'self'; object-src 'none'; form-action 'none'; base-uri 'none'"
    }});
  }
  const handle = String(url.searchParams.get('shop') || url.searchParams.get('s') || '').trim();
  const target = handle
    ? url.origin + '/s/' + encodeURIComponent(handle)
    : url.origin + '/';
  return Response.redirect(target, 308);
}
