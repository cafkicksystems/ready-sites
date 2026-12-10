/* /site?shop=<handle> was the old shop URL: it still answered 200 with a generic title and no
   share tags, so every shop had a second, worse copy a crawler could find. Nothing links to it
   any more, so it goes permanently to the real shop URL. */
export async function onRequest(context) {
  const url = new URL(context.request.url);
  const handle = String(url.searchParams.get('shop') || url.searchParams.get('s') || '').trim();
  const target = handle
    ? url.origin + '/s/' + encodeURIComponent(handle)
    : url.origin + '/';
  return Response.redirect(target, 308);
}
