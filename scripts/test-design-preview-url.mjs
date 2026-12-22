/* The Design tab's preview frame must load the shop itself, with the unsaved pv override.
   Runs the dashboard's own builder out of dashboard.html with stubbed globals. */
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const src = readFileSync(new URL('../dashboard.html', import.meta.url), 'utf8');
const start = src.indexOf('const previewUrl = (pvJson) => {');
assert.ok(start >= 0, 'previewUrl builder not found in dashboard.html');
const end = src.indexOf('\n};', start);
const builder = src.slice(start, end + 3);

function run({ handle, template = 'shop', preview = 'k3y', pv = '{"primary":"#ff0000"}' }) {
  const fn = new Function('location', 'SHOP', 'SLUG', 'PREVIEW_KEY', 'pv', builder + '\nreturn previewUrl(pv);');
  return fn({ origin: 'https://example.test' }, { handle, template }, 'fallback-slug', preview, pv);
}

const shop = run({ handle: 'my-shop' });
assert.ok(shop.startsWith('https://example.test/s/my-shop?'), shop);
assert.ok(shop.includes('preview=k3y'), shop);
assert.ok(shop.includes('pv=%7B%22primary%22'), shop);
assert.ok(!shop.includes('site.html'), 'the frame must not load site.html');
assert.ok(!shop.includes('site='), 'the old site= parameter must be gone');

const studio = run({ handle: 'atelier', template: 'studio' });
assert.ok(studio.startsWith('https://example.test/p/atelier?'), studio);

const noKey = run({ handle: 'my-shop', preview: '' });
assert.ok(!noKey.includes('preview='), noKey);

const noPv = run({ handle: 'my-shop', pv: '' });
assert.equal(noPv, 'https://example.test/s/my-shop?preview=k3y');

assert.ok(src.includes("$('prev').src=previewUrl("), 'the Design frame must use previewUrl');
assert.ok(!src.includes("new URL('site.html'"), 'nothing may point the frame at site.html');

console.log('design preview url: frame loads /s/<handle> (or /p/ for studio) with the preview key and the pv override as query parameters; no site.html and no site= anywhere; the builder omits parameters it does not have.');
