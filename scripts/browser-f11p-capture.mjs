/* F-11P browser capture: drives the real client files in headless Chrome against stubbed
   RPC responses, records the actual outgoing requests, and screenshots the strip and the
   storefront picker. A render with typed-in data on a fixture shop, not a live session. */
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { extname, join, normalize } from 'node:path';
import { tmpdir } from 'node:os';

const ROOT = process.cwd();
const OUT = '/downloads';
const PORT = 8099;
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg', '.svg': 'image/svg+xml', '.webp': 'image/webp', '.ico': 'image/x-icon' };

const PRODUCTS = [{ id: 101, name: 'قص شعر', name_en: 'Haircut', price: 120, category: 'قص', dur_min: 30, active: true, sort: 1, variants: [] }];
const HOURS = [
  { d: 0, o: '10:00', c: '19:00' }, { d: 1, o: '10:00', c: '19:00' },
  { d: 2, o: '10:00', c: '19:00' }, { d: 3, o: '10:00', c: '19:00' },
  { d: 4, o: '10:00', c: '19:00' }, { d: 5, o: '10:00', c: '19:00' },
  { d: 6, o: '10:00', c: '19:00' },
];
const SHOP = {
  slug: 'fixture-shop', handle: 'fixture-shop', name: 'محل تجربة', template: 'barber', kind: 'booking',
  currency: 'EGP', lang: 'ar', hours: '10 ص - 7 م', hours_en: '10am-7pm', hours_owner_set: true,
  hours_struct: HOURS, theme: {}, menu_confirmed: true, demo: true, address: 'شارع التجربة', phone: '01000000000', whatsapp: '',
};
/* booking.closed_days = [0]: Sunday is closed in the old settings and Sunday also has saved
   hours in the new screen. That is the exact case the rule has to resolve toward closed. */
const SETTINGS = { open: '10:00', close: '19:00', step: 30, capacity: 1, staff: [], closed_days: [0], breaks: [], horizon: 21, party_pricing: 'once' };

const STUB = `
(() => {
  const FIX = ${JSON.stringify({ shop: SHOP, products: PRODUCTS, settings: SETTINGS })};
  const orig = window.fetch.bind(window);
  window.__calls = [];
  window.__fail = {};
  const J = (v) => new Response(JSON.stringify(v === undefined ? null : v), { status: 200, headers: { 'Content-Type': 'application/json' } });
  try {
    localStorage.setItem('rs_session_v1', JSON.stringify({ access_token: 'fixture-token', refresh_token: 'fixture-refresh', expires_at: Math.floor(Date.now()/1000) + 3600, email: 'owner@fixture.test' }));
  } catch (e) {}
  window.fetch = async (input, opts) => {
    const url = String((input && input.url) || input);
    const body = (opts && opts.body) ? String(opts.body) : '';
    let args = {}; try { args = JSON.parse(body || '{}'); } catch (e) {}
    if (url.indexOf('/auth/v1/user') >= 0) return J({ id: 'u1', email: 'owner@fixture.test' });
    if (url.indexOf('/rest/v1/rpc/') >= 0) {
      const fn = url.split('/rest/v1/rpc/')[1].split('?')[0];
      window.__calls.push({ fn: fn, args: args });
      if (window.__fail[fn]) return new Response(JSON.stringify({ message: 'fixture failure' }), { status: 500 });
      if (fn === 'shop_admin') return J({ shop: FIX.shop, products: FIX.products, orders: [] });
      if (fn === 'shop_public') return J({ shop: FIX.shop, products: FIX.products });
      if (fn === 'booking_public') return J({ shop: FIX.shop, settings: FIX.settings, services: FIX.products, busy: [] });
      if (fn === 'booking_admin') return J({ bookings: [], settings: FIX.settings, services: FIX.products });
      if (fn === 'shop_save') return J({ ok: true });
      if (fn === 'booking_settings_save') return J({ ok: true, settings: Object.assign({}, FIX.settings, args.p_settings || {}) });
      if (fn === 'shop_hours_reopen') {
        const drop = (args.p_days || []).map(Number);
        FIX.settings.closed_days = (FIX.settings.closed_days || []).filter((d) => drop.indexOf(Number(d)) < 0);
        return J({ ok: true, closed_days: FIX.settings.closed_days });
      }
      if (fn === 'delivery_defaults') return J({});
      if (fn === 'shop_site_kind') return J('shop');
      if (fn === 'shop_pay') return J({ methods: [] });
      if (fn === 'shop_pay_queue') return J([]);
      return J(null);
    }
    return orig(input, opts);
  };
})();
`;

const server = createServer((req, res) => {
  const url = new URL(req.url, 'http://x');
  let p = decodeURIComponent(url.pathname);
  if (p === '/dashboard') p = '/dashboard.html';
  if (/^\/s\/[^/]+$/.test(p)) p = '/site.html';
  if (/^\/s\/[^/]+\/p\/[^/]+$/.test(p)) p = '/site.html';
  const file = normalize(join(ROOT, p));
  if (!file.startsWith(ROOT)) { res.writeHead(403); return res.end(); }
  try {
    const buf = readFileSync(file);
    res.writeHead(200, { 'Content-Type': MIME[extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
    res.end(buf);
  } catch (e) { res.writeHead(404); res.end('not found'); }
});

const chromeDir = mkdtempSync(join(tmpdir(), 'f11p-chrome-'));
let chrome;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function main() {
  await new Promise((r) => server.listen(PORT, '127.0.0.1', r));
  chrome = spawn('google-chrome', [
    '--headless=new', '--remote-debugging-port=9222', '--user-data-dir=' + chromeDir,
    '--no-first-run', '--no-default-browser-check', '--disable-gpu', '--hide-scrollbars',
    '--window-size=1280,1600', '--force-device-scale-factor=1', 'about:blank',
  ], { stdio: ['ignore', 'ignore', 'pipe'] });
  let ver = null;
  for (let i = 0; i < 60; i++) {
    try { ver = await (await fetch('http://127.0.0.1:9222/json/version')).json(); break; } catch (e) { await sleep(250); }
  }
  if (!ver) throw new Error('chrome did not start');

  const targets = await (await fetch('http://127.0.0.1:9222/json/list')).json();
  const page = targets.find((t) => t.type === 'page');
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((r) => { ws.onopen = r; });
  let id = 0; const pending = new Map();
  ws.onmessage = (m) => {
    const msg = JSON.parse(m.data);
    if (msg.id && pending.has(msg.id)) { const p = pending.get(msg.id); pending.delete(msg.id); msg.error ? p.rej(new Error(JSON.stringify(msg.error))) : p.res(msg.result); }
  };
  const send = (method, params = {}) => new Promise((res, rej) => { const i = ++id; pending.set(i, { res, rej }); ws.send(JSON.stringify({ id: i, method, params })); });

  await send('Page.enable');
  await send('Runtime.enable');
  await send('Page.addScriptToEvaluateOnNewDocument', { source: STUB });

  const ev = async (expr) => {
    const r = await send('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true });
    if (r.exceptionDetails) throw new Error('eval failed: ' + expr.slice(0, 80) + ' :: ' + JSON.stringify(r.exceptionDetails.exception && r.exceptionDetails.exception.description));
    return r.result.value;
  };
  const nav = async (url) => { await send('Page.navigate', { url }); await sleep(1200); };
  const waitFor = async (expr, ms = 20000) => {
    const t0 = Date.now();
    while (Date.now() - t0 < ms) { try { if (await ev(expr)) return true; } catch (e) {} await sleep(200); }
    throw new Error('timed out waiting for: ' + expr);
  };
  const shot = async (name, selector) => {
    const box = await ev(`(()=>{const e=document.querySelector(${JSON.stringify(selector)});if(!e)return null;const r=e.getBoundingClientRect();return {x:Math.max(0,r.x),y:Math.max(0,r.y+window.scrollY),w:r.width,h:Math.min(r.height,1400)};})()`);
    if (!box) throw new Error('no element for screenshot: ' + selector);
    const r = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true, clip: { x: box.x, y: box.y, width: box.w, height: box.h, scale: 1 } });
    writeFileSync(join(OUT, name), Buffer.from(r.data, 'base64'));
    return name;
  };
  const shotRange = async (name, selTop, selBottom) => {
    const box = await ev(`(()=>{const a=document.querySelector(${JSON.stringify(selTop)});const b=document.querySelector(${JSON.stringify(selBottom)});if(!a||!b)return null;const ra=a.getBoundingClientRect(),rb=b.getBoundingClientRect();return {x:Math.max(0,Math.min(ra.x,rb.x)-16),y:Math.max(0,ra.y+window.scrollY-16),w:Math.max(ra.width,rb.width)+32,h:Math.min(rb.bottom-ra.top+40,1500)};})()`);
    if (!box) throw new Error('no range for ' + name);
    const r = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true, clip: { x: box.x, y: box.y, width: box.w, height: box.h, scale: 1 } });
    writeFileSync(join(OUT, name), Buffer.from(r.data, 'base64'));
    return name;
  };
  const stripState = () => ev(`(()=>{const D=${JSON.stringify(['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'])};return Array.from(document.querySelectorAll('#hsRows .hs-row')).map(r=>({day:D[Number(r.dataset.d)],closed:r.querySelector('.hs-xc').checked,o:r.querySelector('.hs-o').value,c:r.querySelector('.hs-c').value}));})()`);
  const calls = () => ev(`window.__calls.map(c=>({fn:c.fn,keys:Object.keys(c.args||{}),closed_days:(c.args&&c.args.p_settings&&'closed_days' in c.args.p_settings)?c.args.p_settings.closed_days:'absent',settings_keys:(c.args&&c.args.p_settings)?Object.keys(c.args.p_settings):null,p_days:(c.args&&c.args.p_days)||null,closed:true}))`);

  const log = [];
  const push = (...x) => { log.push(x.join(' ')); console.log(x.join(' ')); };

  /* ---------- dashboard ---------- */
  await nav('http://127.0.0.1:' + PORT + '/dashboard?site=fixture-shop');
  await waitFor("!!document.querySelector('#hsRows .hs-row')");
  push('DASHBOARD boot ok; strip rows:', String((await stripState()).length));
  push('strip before any save: ' + JSON.stringify(await stripState()));
  await shotRange('f11p-b1-strip-before.png', '#hsRows', '#sSave');
  push('requests before any save: ' + JSON.stringify(await calls()));

  /* scenario A: unrelated save (duration only) */
  await ev(`(()=>{const i=document.querySelector('#hsDurs .duropt');i.value='45';i.dispatchEvent(new Event('input',{bubbles:true}));return i.value;})()`);
  await ev(`document.getElementById('sSave').click(); true`);
  await sleep(1500);
  push('--- scenario A: duration changed to 45, everything else untouched ---');
  push('requests: ' + JSON.stringify(await calls()));
  push('strip after the save: ' + JSON.stringify(await stripState()));
  await shotRange('f11p-b2-strip-after-unrelated-save.png', '#hsRows', '#sSave');

  /* scenario B: explicit reopen of Sunday */
  await nav('http://127.0.0.1:' + PORT + '/dashboard?site=fixture-shop');
  await waitFor("!!document.querySelector('#hsRows .hs-row')");
  await ev(`(()=>{const r=document.querySelector('#hsRows .hs-row[data-d="0"]');r.querySelector('.hs-xc').checked=false;r.querySelector('.hs-o').value='10:00';r.querySelector('.hs-c').value='19:00';return true;})()`);
  await ev(`document.getElementById('sSave').click(); true`);
  await sleep(1500);
  push('--- scenario B: the owner unchecks Sunday and saves ---');
  push('requests: ' + JSON.stringify(await calls()));
  push('strip after the save: ' + JSON.stringify(await stripState()));
  await shotRange('f11p-b3-strip-after-reopen.png', '#hsRows', '#sSave');

  /* scenario C: the hours save fails, so the reopen must not run */
  await nav('http://127.0.0.1:' + PORT + '/dashboard?site=fixture-shop');
  await waitFor("!!document.querySelector('#hsRows .hs-row')");
  await ev(`window.__fail.shop_save = true; (()=>{const r=document.querySelector('#hsRows .hs-row[data-d="0"]');r.querySelector('.hs-xc').checked=false;r.querySelector('.hs-o').value='10:00';r.querySelector('.hs-c').value='19:00';return true;})()`);
  await ev(`document.getElementById('sSave').click(); true`);
  await sleep(1500);
  push('--- scenario C: shop_save fails (stub returns 500) ---');
  push('requests: ' + JSON.stringify(await calls()));
  push('strip after the failed save: ' + JSON.stringify(await stripState()));
  await shotRange('f11p-b4-strip-after-failed-save.png', '#hsRows', '#sSave');

  /* ---------- storefront ---------- */
  await nav('http://127.0.0.1:' + PORT + '/s/fixture-shop');
  await waitFor("!!document.querySelector('.card, .prod, [data-p]') || typeof openBooking === 'function'");
  await ev(`openBooking(101); true`);
  await sleep(800);
  const dayInfo = await ev(`(()=>{const bs=Array.from(document.querySelectorAll('.bk-day'));return bs.map(b=>({d:b.dataset.d,off:b.disabled,txt:b.textContent.trim().slice(0,20)}));})()`);
  push('--- storefront: booking sheet day strip ---');
  push('days: ' + JSON.stringify(dayInfo));
  await ev(`(()=>{const b=Array.from(document.querySelectorAll('.bk-day')).find(x=>x.disabled);if(b)b.scrollIntoView({inline:'center',block:'center'});return true;})()`);
  await sleep(400);
  await shot('f11p-b5-storefront-days.png', '.bk-days');
  const closedDay = await ev(`(()=>{const b=Array.from(document.querySelectorAll('.bk-day')).find(x=>x.disabled);if(!b)return null;bDate=b.dataset.d;bTime='';renderBookSheet();return b.dataset.d;})()`);
  await sleep(600);
  const slots = await ev(`(()=>{const s=Array.from(document.querySelectorAll('.bk-slot'));return {count:s.length,text:(document.querySelector('.bk-slot')||{}).textContent||'',body:(document.querySelector('.bk-sec .empty, .bk-sec .tiny')||{}).textContent||''};})()`);
  push('closed day picked: ' + closedDay);
  push('slots offered on that day: ' + JSON.stringify(slots));
  await ev(`(()=>{const b=Array.from(document.querySelectorAll('.bk-day')).find(x=>x.disabled);if(b)b.scrollIntoView({inline:'center',block:'center'});return true;})()`);
  await sleep(400);
  await shotRange('f11p-b6-storefront-closed-day.png', '.bk-days', '.bk-sec .empty, .bk-sec .tiny');

  writeFileSync(join(OUT, 'f11p-browser-capture.txt'), log.join('\n') + '\n');
  ws.close();
}

main().then(() => { server.close(); if (chrome) chrome.kill('SIGKILL'); process.exit(0); })
  .catch((e) => { console.error('CAPTURE FAILED:', e.message); server.close(); if (chrome) chrome.kill('SIGKILL'); process.exit(1); });
