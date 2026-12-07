/* /sitemap.xml — the public shop pages plus the home page. Only shops with an owner. */
const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';

export async function onRequestGet({ request }) {
  const origin = new URL(request.url).origin;
  let rows = [];
  try {
    const r = await fetch(SB_URL + '/rest/v1/rpc/shop_index', {
      method: 'POST',
      headers: { apikey: SB_KEY, Authorization: 'Bearer ' + SB_KEY, 'Content-Type': 'application/json' },
      body: '{}'
    });
    if (r.ok) rows = (await r.json()) || [];
  } catch (e) {}
  const urls = (Array.isArray(rows) ? rows : []).filter(x => x && x.handle).map(x => {
    const last = x.updated_at ? String(x.updated_at).slice(0, 10) : '';
    return '  <url>\n    <loc>' + origin + '/s/' + encodeURIComponent(x.handle) + '</loc>' +
      (last ? '\n    <lastmod>' + last + '</lastmod>' : '') +
      '\n    <changefreq>weekly</changefreq>\n    <priority>0.8</priority>\n  </url>';
  }).join('\n');
  const xml = '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' +
    '  <url>\n    <loc>' + origin + '/</loc>\n    <changefreq>monthly</changefreq>\n    <priority>1.0</priority>\n  </url>\n' +
    '  <url>\n    <loc>' + origin + '/start</loc>\n    <changefreq>monthly</changefreq>\n    <priority>0.9</priority>\n  </url>\n' +
    urls + '\n</urlset>\n';
  return new Response(xml, { headers: { 'content-type': 'application/xml; charset=utf-8', 'cache-control': 'public, max-age=0, s-maxage=600' } });
}
