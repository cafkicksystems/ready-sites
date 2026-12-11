#!/usr/bin/env node
/* Head smoke — after every deploy, prove the served shop pages still carry a real head.
   The shop head is injected by functions/s/[[path]].js when it replaces the emptied
   <title></title> in site.html, so a markup change can silently leave every shop page
   with no title, no social tags and no schema. Three pages only, so it stays fast:
   one English shop, one Arabic shop, and one product page from that shop's feed.

   node scripts/smoke-head.mjs [baseUrl]
   exits 0 when every check passes, 1 with the failures listed. */
const BASE = (process.argv[2] || process.env.SMOKE_BASE || 'https://preview-tpl.readysites-eg.pages.dev').replace(/\/$/, '');
const EN_SHOP = process.env.SMOKE_EN_SHOP || 'corner-cafe-en';
const AR_SHOP = process.env.SMOKE_AR_SHOP || 'bwtyk-lmsa';

const bust = () => '?cb=' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);

async function grab(url) {
  const r = await fetch(url, { headers: { 'cache-control': 'no-cache' }, redirect: 'follow' });
  return { status: r.status, html: await r.text() };
}

function attr(html, re) {
  const m = html.match(re);
  return m ? (m[1] || '').trim() : '';
}

function checkPage(name, html) {
  const fails = [];
  const title = attr(html, /<title[^>]*>([\s\S]*?)<\/title>/i);
  if (!title) fails.push('title is empty');
  const ogTitle = attr(html, /<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']*)["']/i)
    || attr(html, /<meta[^>]+content=["']([^"']*)["'][^>]+property=["']og:title["']/i);
  if (!ogTitle) fails.push('og:title missing');
  const ogDesc = attr(html, /<meta[^>]+property=["']og:description["'][^>]+content=["']([^"']*)["']/i)
    || attr(html, /<meta[^>]+content=["']([^"']*)["'][^>]+property=["']og:description["']/i);
  if (!ogDesc) fails.push('og:description missing');
  const canon = attr(html, /<link[^>]+rel=["']canonical["'][^>]+href=["']([^"']*)["']/i)
    || attr(html, /<link[^>]+href=["']([^"']*)["'][^>]+rel=["']canonical["']/i);
  if (!canon) fails.push('canonical missing');
  const ld = html.match(/<script[^>]+type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi) || [];
  let schemaOk = false;
  for (const block of ld) {
    const body = block.replace(/^[\s\S]*?>/, '').replace(/<\/script>$/i, '');
    try {
      const parsed = JSON.parse(body);
      const nodes = Array.isArray(parsed) ? parsed : [parsed];
      for (const n of nodes) {
        const types = [].concat(n['@type'] || []).map(String);
        if (types.some(t => t === 'LocalBusiness' || t === 'Product' || types.some(x => /Store|Salon|Restaurant|Cafe|Bakery|Pharmacy|Gym|Clinic|Business/.test(x)))) schemaOk = true;
      }
    } catch { /* an unparseable block is a failure below */ }
  }
  if (!schemaOk) fails.push('no LocalBusiness/Product JSON-LD schema');
  return { name, fails, title };
}

const results = [];
async function run(name, url) {
  const { status, html } = await grab(url);
  if (status !== 200) { results.push({ name, fails: ['HTTP ' + status], title: '' }); return; }
  results.push(checkPage(name, html));
}

const en = await run('EN shop', `${BASE}/s/${EN_SHOP}${bust()}`);
const ar = await run('AR shop', `${BASE}/s/${AR_SHOP}${bust()}`);

let productUrl = `${BASE}/s/${AR_SHOP}/feed.xml${bust()}`;
try {
  const feed = await grab(productUrl);
  const firstItem = (feed.html.match(/<item>[\s\S]*?<\/item>/) || [''])[0];
  const link = (firstItem.match(/<link>([^<]+)<\/link>/) || [])[1];
  if (link) await run('Product page', link + bust());
  else results.push({ name: 'Product page', fails: ['no product link in the feed to test'], title: '' });
} catch (e) {
  results.push({ name: 'Product page', fails: ['feed fetch failed: ' + e.message], title: '' });
}

let bad = 0;
for (const r of results) {
  if (r.fails.length) {
    bad++;
    console.log(`FAIL ${r.name}: ${r.fails.join(', ')}`);
  } else {
    console.log(`ok   ${r.name}: ${r.title.slice(0, 70)}`);
  }
}
if (bad) {
  console.log(`\n${bad} of ${results.length} pages failed the head smoke on ${BASE}`);
  process.exit(1);
}
console.log(`\nhead smoke passed on ${BASE}`);
