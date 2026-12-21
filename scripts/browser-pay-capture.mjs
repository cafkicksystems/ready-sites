/* Payment fallback capture: drives the real storefront and dashboard in headless Chrome with
   stubbed RPCs, records the actual order payload, and screenshots the payment step in both
   languages. A render with typed-in data on a fixture shop, not a live session. */
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { extname, join, normalize } from 'node:path';
import { tmpdir } from 'node:os';

const ROOT = process.cwd();
const OUT = '/downloads';
const PORT = 8098;
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg', '.svg': 'image/svg+xml', '.webp': 'image/webp', '.ico': 'image/x-icon' };

const METHODS = { none: [], instapay: ['إنستاباي'], both: ['إنستاباي', 'كاش عند الاستلام'] };
const PRODUCTS = [{ id: 201, name: 'طقم أكواب', name_en: 'Mug set', price: 120, category: 'أدوات', active: true, sort: 1, variants: [] }];
const SHOP_BASE = {
  slug: 'pay-shop', handle: 'pay-shop', name: 'محل الدفع', template: 'shop', kind: 'order',
  currency: 'EGP', lang: 'ar', hours: '10 ص - 7 م', address: 'شارع التجربة', phone: '01000000000',
  whatsapp: '', theme: {}, demo: false, menu_confirmed: true, cod_fee: 0, delivery_fee: 0,
  delivery_areas: [], pickup_only: false,
};

const STUB = `
(() => {
  const mode = (location.search.match(/pay=(none|instapay|both|fee)/) || [,'none'])[1];
  const M = { none: [], instapay: ['إنستاباي'], both: ['إنستاباي','كاش عند الاستلام'], fee: [] }[mode];
  const FEE = mode === 'fee' ? 50 : 0;
  const SHOP = Object.assign(${JSON.stringify(SHOP_BASE)}, { cod_fee: FEE, pay: { methods: M, handle: '', note: '' } });
  const PRODUCTS = ${JSON.stringify(PRODUCTS)};
  const orig = window.fetch.bind(window);
  window.__mode = mode;
  window.__calls = [];
  const J = (v) => new Response(JSON.stringify(v === undefined ? null : v), { status: 200, headers: { 'Content-Type': 'application/json' } });
  try { localStorage.setItem('rs_session_v1', JSON.stringify({ access_token: 'fixture-token', refresh_token: 'r', expires_at: Math.floor(Date.now()/1000)+3600, email: 'owner@fixture.test' })); } catch (e) {}
  window.fetch = async (input, opts) => {
    const url = String((input && input.url) || input);
    const body = (opts && opts.body) ? String(opts.body) : '';
    let args = {}; try { args = JSON.parse(body || '{}'); } catch (e) {}
    if (url.indexOf('/auth/v1/user') >= 0) return J({ id: 'u1', email: 'owner@fixture.test' });
    if (url.indexOf('/rest/v1/rpc/') >= 0) {
      const fn = url.split('/rest/v1/rpc/')[1].split('?')[0];
      window.__calls.push({ fn: fn, args: args });
      if (fn === 'shop_admin') return J({ shop: SHOP, products: PRODUCTS, orders: [] });
      if (fn === 'shop_public') return J({ shop: SHOP, products: PRODUCTS });
      if (fn === 'booking_public') return J({ shop: SHOP, settings: {}, services: PRODUCTS, busy: [] });
      if (fn === 'shop_pay') return J({ methods: M, handle: '', note: '' });
      if (fn === 'shop_pay_queue') return J([]);
      if (fn === 'delivery_defaults') return J({ fee: 0, min: 0, areas: [] });
      if (fn === 'shop_site_kind') return J('shop');
      if (fn === 'settings_public') return J({});
      if (fn === 'shop_areas') return J([]);
      if (fn === 'order_create_attempt_v2' || fn === 'order_create_attempt' || fn === 'order_create')
        return J({ ok: true, code: 'FX-1', total: 120, status: 'new', pay_method: args.p_pay_method });
      if (fn === 'shop_save') return J({ ok: true });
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
  const file = normalize(join(ROOT, p));
  if (!file.startsWith(ROOT)) { res.writeHead(403); return res.end(); }
  try {
    const buf = readFileSync(file);
    res.writeHead(200, { 'Content-Type': MIME[extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
    res.end(buf);
  } catch (e) { res.writeHead(404); res.end('not found'); }
});

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const chromeDir = mkdtempSync(join(tmpdir(), 'pay-chrome-'));
let chrome, ws, send, ev, nav, waitFor, shot, shotRange;

async function boot() {
  await new Promise((r) => server.listen(PORT, '127.0.0.1', r));
  chrome = spawn('google-chrome', ['--headless=new', '--remote-debugging-port=9223', '--user-data-dir=' + chromeDir,
    '--no-first-run', '--no-default-browser-check', '--disable-gpu', '--hide-scrollbars', '--window-size=430,1400',
    '--force-device-scale-factor=1', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] });
  let ver = null;
  for (let i = 0; i < 60; i++) { try { ver = await (await fetch('http://127.0.0.1:9223/json/version')).json(); break; } catch (e) { await sleep(250); } }
  if (!ver) throw new Error('chrome did not start');
  const targets = await (await fetch('http://127.0.0.1:9223/json/list')).json();
  const page = targets.find((t) => t.type === 'page');
  ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((r) => { ws.onopen = r; });
  let id = 0; const pending = new Map();
  ws.onmessage = (m) => { const msg = JSON.parse(m.data); if (msg.id && pending.has(msg.id)) { const p = pending.get(msg.id); pending.delete(msg.id); msg.error ? p.rej(new Error(JSON.stringify(msg.error))) : p.res(msg.result); } };
  send = (method, params = {}) => new Promise((res, rej) => { const i = ++id; pending.set(i, { res, rej }); ws.send(JSON.stringify({ id: i, method, params })); });
  await send('Page.enable'); await send('Runtime.enable');
  await send('Page.addScriptToEvaluateOnNewDocument', { source: STUB });
  ev = async (expr) => {
    const r = await send('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true });
    if (r.exceptionDetails) throw new Error('eval: ' + expr.slice(0, 70) + ' :: ' + JSON.stringify(r.exceptionDetails.exception && r.exceptionDetails.exception.description));
    return r.result.value;
  };
  nav = async (url) => { await send('Page.navigate', { url }); await sleep(1200); };
  waitFor = async (expr, ms = 20000) => { const t0 = Date.now(); while (Date.now() - t0 < ms) { try { if (await ev(expr)) return true; } catch (e) {} await sleep(200); } throw new Error('timeout: ' + expr); };
  const clipOf = async (expr) => ev(`(()=>{const e=${expr};if(!e)return null;const r=e.getBoundingClientRect();return {x:Math.max(0,r.x),y:Math.max(0,r.y+window.scrollY),w:r.width,h:Math.min(r.height,1500)};})()`);
  shot = async (name, selector) => {
    const b = await clipOf(`document.querySelector(${JSON.stringify(selector)})`);
    if (!b) throw new Error('no element ' + selector);
    const r = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true, clip: { x: b.x, y: b.y, width: b.w, height: b.h, scale: 1 } });
    writeFileSync(join(OUT, name), Buffer.from(r.data, 'base64'));
  };
  shotRange = async (name, topSel, botSel) => {
    const b = await ev(`(()=>{const a=document.querySelector(${JSON.stringify(topSel)});const z=document.querySelector(${JSON.stringify(botSel)});if(!a||!z)return null;const ra=a.getBoundingClientRect(),rz=z.getBoundingClientRect();return {x:Math.max(0,Math.min(ra.x,rz.x)-14),y:Math.max(0,ra.y+window.scrollY-14),w:Math.max(ra.width,rz.width)+28,h:Math.min(rz.bottom-ra.top+30,1500)};})()`);
    if (!b) throw new Error('no range ' + name);
    const r = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true, clip: { x: b.x, y: b.y, width: b.w, height: b.h, scale: 1 } });
    writeFileSync(join(OUT, name), Buffer.from(r.data, 'base64'));
  };
}

const log = [];
const push = (...x) => { log.push(x.join(' ')); console.log(x.join(' ')); };

const payStep = () => ev(`(()=>{const l=document.getElementById('payLbl');if(!l)return null;const seg=l.nextElementSibling;const note=seg?seg.nextElementSibling:null;return {label:l.textContent.trim(),chips:seg?Array.from(seg.querySelectorAll('button')).map(b=>({text:b.textContent.trim(),on:b.classList.contains('on'),disabled:b.disabled})):[],line:(note&&note.tagName==='P')?note.textContent.trim():null};})()`);

async function orderRun(mode, tag) {
  await nav('http://127.0.0.1:' + PORT + '/s/pay-shop?pay=' + mode);
  await waitFor("typeof openSheet === 'function' && typeof add === 'function'");
  await waitFor("document.querySelectorAll('.card, .prod, [data-p]').length > 0 || (typeof products !== 'undefined' && products && products.length)");
  await ev(`cart = { '201': 1 }; saveCart(); true`);
  await ev(`openSheet()`);
  await sleep(600);
  await ev(`(()=>{const n=document.getElementById('next'); if(n) n.click(); return true;})()`);
  await sleep(700);
  const pay = await payStep();
  push('--- ' + tag + ' (' + mode + ') ---');
  push('payment step: ' + JSON.stringify(pay));
  return pay;
}

async function submitAndReadPay(tag) {
  await ev(`(()=>{const n=document.getElementById('fName');if(n)n.value='عميل تجربة';const p=document.getElementById('fPhone');if(p)p.value='01000000000';const a=document.getElementById('fAddr');if(a)a.value='شارع التجربة ١٢';readForm();return true;})()`);
  await ev(`(()=>{const s=document.getElementById('send'); if(s) s.click(); return !!s;})()`);
  await sleep(1800);
  const calls = await ev(`window.__calls.filter(c=>/^order_create/.test(c.fn)).map(c=>({fn:c.fn,pay_method:c.args.p_pay_method,total:c.args.p_items?c.args.p_items.length:null}))`);
  push('order request for ' + tag + ': ' + JSON.stringify(calls));
  return calls;
}

async function main() {
  await boot();

  /* A: every method off */
  await orderRun('none', 'all four off');
  await shot('pay-1-step-ar.png', '#sheetBody');
  await ev(`(()=>{const b=document.querySelector('.lang-b[data-lang="en"]'); if(b) b.click(); return true;})()`);
  await sleep(600);
  push('payment step after switching to EN: ' + JSON.stringify(await payStep()));
  await shot('pay-2-step-en.png', '#sheetBody');
  await ev(`(()=>{const b=document.querySelector('.lang-b[data-lang="ar"]'); if(b) b.click(); return true;})()`);
  await sleep(500);
  await submitAndReadPay('all four off');

  /* B: only InstaPay on */
  const b = await orderRun('instapay', 'InstaPay only');
  await shot('pay-3-step-instapay.png', '#sheetBody');
  await submitAndReadPay('InstaPay only');

  /* C: InstaPay and cash on delivery on */
  const c = await orderRun('both', 'InstaPay and cash on delivery');
  await shot('pay-4-step-both.png', '#sheetBody');
  await submitAndReadPay('InstaPay and cash on delivery');

  /* D: nothing configured but a cash-on-delivery fee set */
  await orderRun('fee', 'cash on delivery fee set, nothing else');
  await shot('pay-6-step-cod-fee.png', '#sheetBody');
  await submitAndReadPay('cash on delivery fee set');

  /* dashboard line, in each payment state and each language */
  for (const m of ['none','instapay','both']) {
    await nav('http://127.0.0.1:' + PORT + '/dashboard?site=pay-shop&pay=' + m);
    await waitFor('!!document.querySelector(\'.tab[data-t="info"]\')');
    await ev(`(()=>{const t=document.querySelector('.tab[data-t="info"]'); t.click(); return true;})()`);
    await sleep(800);
    await ev(`(()=>{try{localStorage.setItem('rs_lang','ar');}catch(e){} return true;})()`);
    await nav('http://127.0.0.1:' + PORT + '/dashboard?site=pay-shop&pay=' + m);
    await sleep(800);
    await waitFor('!!document.querySelector(\'.tab[data-t="info"]\')');
    await ev(`(()=>{const t=document.querySelector('.tab[data-t="info"]'); t.click(); return true;})()`);
    await sleep(700);
    const ar = await ev(`(()=>{const h=document.getElementById('payHelpNote');const n=document.getElementById('payFallbackNote');const boxes=Array.from(document.querySelectorAll('#payMethods input'));return {help:h?h.textContent.trim():null,fallback:n?n.textContent.trim():null,checked:boxes.filter(b=>b.checked).map(b=>b.value),payMethods:(typeof PAY!=='undefined'&&PAY&&PAY.methods)||null};})()`);
    await ev(`(()=>{const b=Array.from(document.querySelectorAll('button')).find(x=>x.textContent.trim()==='EN'); if(b) b.click(); return true;})()`);
    await sleep(1500);
    const en = await ev(`(()=>{const h=document.getElementById('payHelpNote');return h?h.textContent.trim():null;})()`);
    push('dashboard ' + m + ' ar: ' + JSON.stringify(ar));
    push('dashboard ' + m + ' en: ' + JSON.stringify(en));
    if (m !== 'none') await shotRange('pay-help-' + m + '.png', '#payMethods', '#payFallbackNote');
  }
  await nav('http://127.0.0.1:' + PORT + '/dashboard?site=pay-shop&pay=none');
  await waitFor('!!document.querySelector(\'.tab[data-t="info"]\')');
  await ev(`(()=>{const t=document.querySelector('.tab[data-t="info"]'); t.click(); return true;})()`);
  await sleep(900);
  const dash = await ev(`(()=>{const n=document.getElementById('payFallbackNote');return n?{text:n.textContent.trim(),visible:n.offsetHeight>0}:null;})()`);
  push('dashboard fallback line (ar): ' + JSON.stringify(dash));
  await shotRange('pay-5-dashboard-line.png', '#payMethods', '#payFallbackNote');
  await ev(`(()=>{const b=Array.from(document.querySelectorAll('button')).find(x=>x.textContent.trim()==='EN'); if(b) b.click(); return !!b;})()`);
  await sleep(900);
  const dashEn = await ev(`(()=>{const n=document.getElementById('payFallbackNote');return n?{text:n.textContent.trim(),visible:n.offsetHeight>0}:null;})()`);
  push('dashboard fallback line (en): ' + JSON.stringify(dashEn));
  await shotRange('pay-7-dashboard-line-en.png', '#payMethods', '#payFallbackNote');

  writeFileSync(join(OUT, 'pay-browser-capture.txt'), log.join('\n') + '\n');
}

main().then(() => { server.close(); if (chrome) chrome.kill('SIGKILL'); process.exit(0); })
  .catch((e) => { console.error('CAPTURE FAILED:', e.message); server.close(); if (chrome) chrome.kill('SIGKILL'); process.exit(1); });
