#!/usr/bin/env node
/* Customer smoke test — walks what a customer does, in a real browser, before a merge.
   open shop → add to cart → checkout form → order → /track.

   No dependencies: drives headless Chrome over the DevTools protocol with node's
   built-in WebSocket (node >= 22).

   Usage:
     node scripts/smoke.mjs                          # demo shop on the live site
     node scripts/smoke.mjs --base http://localhost:8788 --shop hlwyat-alsaada
     node scripts/smoke.mjs --keep                   # leave the order in place (debugging)

   It creates ONE real order on the demo shop (that is the point: the write path is
   what breaks). Clean it up with the code it prints:
     delete from orders where code = '<CODE>';
   Exit code 0 = all steps passed, 1 = something failed (prints which step).
*/

import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync, mkdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const args = process.argv.slice(2);
const arg = (name, dflt) => {
  const i = args.indexOf('--' + name);
  return i >= 0 && args[i + 1] && !args[i + 1].startsWith('--') ? args[i + 1] : dflt;
};
const BASE = arg('base', 'https://readysites-eg.pages.dev').replace(/\/$/, '');
const SHOP = arg('shop', 'hlwyat-alsaada');
const KEEP = args.includes('--keep');
const SHOTS = args.includes('--shots');
const PORT = 9333 + Math.floor(Math.random() * 200);
const NAME = 'عميل تجربة';
const PHONE = '01099998877';
const ADDR = 'شارع التحرير 15، الدور التاني';

const sleep = ms => new Promise(r => setTimeout(r, ms));
const results = [];
let failed = 0;

function pass(step, note) {
  results.push('PASS  ' + step + (note ? ' — ' + note : ''));
}
function fail(step, note) {
  failed++;
  results.push('FAIL  ' + step + (note ? ' — ' + note : ''));
}
function note(text) {
  results.push('NOTE  ' + text);
}

/* ---------- CDP plumbing ---------- */
async function versionWs() {
  for (let i = 0; i < 80; i++) {
    try {
      const r = await fetch(`http://127.0.0.1:${PORT}/json/version`);
      if (r.ok) {
        const j = await r.json();
        if (j.webSocketDebuggerUrl) return j.webSocketDebuggerUrl;
      }
    } catch (e) { /* not up yet */ }
    await sleep(150);
  }
  throw new Error('chrome did not start');
}

class CDP {
  constructor(ws) {
    this.ws = ws;
    this.id = 0;
    this.pending = new Map();
    this.exceptions = [];
    ws.addEventListener('message', ev => {
      let m;
      try { m = JSON.parse(ev.data); } catch (e) { return; }
      if (m.id && this.pending.has(m.id)) {
        const p = this.pending.get(m.id);
        this.pending.delete(m.id);
        m.error ? p.rej(new Error(m.error.message)) : p.res(m.result);
        return;
      }
      if (m.method === 'Runtime.exceptionThrown') {
        const d = m.params && m.params.exceptionDetails;
        this.exceptions.push((d && (d.text || (d.exception && d.exception.description))) || 'exception');
      }
    });
  }
  send(method, params = {}, sessionId) {
    const id = ++this.id;
    return new Promise((res, rej) => {
      this.pending.set(id, { res, rej });
      this.ws.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
    });
  }
}

async function evaluate(cdp, sid, expression) {
  const r = await cdp.send('Runtime.evaluate', {
    expression: `(async () => { ${expression} })()`,
    returnByValue: true,
    awaitPromise: true,
  }, sid);
  if (r.exceptionDetails) {
    const d = r.exceptionDetails;
    throw new Error((d.exception && d.exception.description) || d.text || 'eval failed');
  }
  return r.result ? r.result.value : undefined;
}

async function waitFor(cdp, sid, expression, timeout = 20000, label = expression) {
  const until = Date.now() + timeout;
  let last;
  while (Date.now() < until) {
    try {
      last = await evaluate(cdp, sid, 'return (' + expression + ');');
      if (last) return last;
    } catch (e) { last = e.message; }
    await sleep(200);
  }
  throw new Error('timeout waiting for ' + label + (last ? ' (last: ' + String(last).slice(0, 120) + ')' : ''));
}

async function shot(cdp, sid, name) {
  if (!SHOTS) return;
  try {
    mkdirSync('/downloads', { recursive: true });
    const { data } = await cdp.send('Page.captureScreenshot', { format: 'png' }, sid);
    const file = '/downloads/smoke-' + Date.now() + '-' + name + '.png';
    writeFileSync(file, Buffer.from(data, 'base64'));
    console.log('SHOT ' + file);
  } catch (e) { console.log('SHOT FAILED ' + name + ': ' + e.message); }
}

async function navigate(cdp, sid, url) {
  await cdp.send('Page.navigate', { url }, sid);
  await waitFor(cdp, sid, "document.readyState === 'complete'", 25000, 'page load ' + url);
}

/* ---------- the walk ---------- */
async function main() {
  const profile = mkdtempSync(join(tmpdir(), 'smoke-'));
  const chrome = spawn('google-chrome', [
    '--headless=new', '--disable-gpu', '--no-sandbox', '--no-first-run',
    '--disable-dev-shm-usage', '--window-size=390,844',
    '--user-data-dir=' + profile, '--remote-debugging-port=' + PORT, 'about:blank',
  ], { stdio: 'ignore' });

  let cdp;
  try {
    const ws = new WebSocket(await versionWs());
    await new Promise((res, rej) => {
      ws.addEventListener('open', res, { once: true });
      ws.addEventListener('error', () => rej(new Error('ws error')), { once: true });
    });
    cdp = new CDP(ws);
    const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank' });
    const { sessionId: sid } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
    await cdp.send('Page.enable', {}, sid);
    await cdp.send('Runtime.enable', {}, sid);
    await cdp.send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true }, sid);

    const shopUrl = `${BASE}/s/${SHOP}`;

    /* 1. the shop opens and has something to add */
    await navigate(cdp, sid, shopUrl);
    const adds = await waitFor(cdp, sid, "document.querySelectorAll('[data-add]').length", 15000, 'products');
    pass('open shop', `${adds} add buttons on ${shopUrl}`);
    await shot(cdp, sid, 'shop');

    /* 2. add to cart */
    await evaluate(cdp, sid, `
      const of = window.fetch;
      window.fetch = async (...a) => {
        const r = await of(...a);
        try {
          if (String(a[0]).includes('order_create')) window.__lastOrder = await r.clone().json();
        } catch (e) {}
        return r;
      };
      document.querySelector('[data-add]').click();
      return true;
    `);
    const isBooking = await evaluate(cdp, sid,
      "return !!(document.querySelector('#sheet.on') && document.querySelector('#sheet [data-svc]'));");

    let order = '';

    if (isBooking) {
      /* ---- booking shop: pick a service, a day and a 24-hour slot, then confirm ---- */
      const picked = await evaluate(cdp, sid, `
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        const chosen = document.querySelector('#sheet [data-svc].on');
        const svc = chosen || document.querySelector('#sheet [data-svc]');
        if (!svc) return 'no service';
        if (!chosen) { svc.click(); await sleep(350); }
        const svcName = (document.querySelector('#sheet [data-svc].on') || svc).innerText.trim().replace(/\s+/g, ' ');
        const day = [...document.querySelectorAll('.bk-day')].find(b => !b.disabled);
        if (!day) return 'no day';
        const dayLabel = (day.innerText || '').trim().replace(/\s+/g, ' ');
        day.click(); await sleep(350);
        const slot = [...document.querySelectorAll('.bk-slot')].find(b => !b.disabled);
        if (!slot) return 'no slot';
        const slotLabel = slot.dataset.t || (slot.innerText || '').trim();
        slot.click(); await sleep(300);
        const nx = document.getElementById('bkNext');
        if (!nx) return 'no next';
        if (nx.disabled) return 'next disabled';
        nx.click(); await sleep(350);
        return svcName + ' | ' + dayLabel + ' | ' + slotLabel;
      `);
      if (/^(no |next )/.test(String(picked || ''))) throw new Error('booking pick failed: ' + picked);
      pass('pick booking slot', picked);
      await shot(cdp, sid, 'booking-form');

      const filledB = await evaluate(cdp, sid, `
        const set = (id, v) => { const e = document.getElementById(id); if (!e) return false;
          e.value = v; e.dispatchEvent(new Event('input', { bubbles: true })); e.dispatchEvent(new Event('change', { bubbles: true })); return true; };
        const a = set('bName', ${JSON.stringify(NAME)});
        const b = set('bPhone', ${JSON.stringify(PHONE)});
        const go = document.getElementById('bkGo');
        if (!go) return 'no bkGo';
        go.click();
        return [a, b].join(',');
      `);
      if (filledB !== 'true,true') throw new Error('booking form fields missing: ' + filledB);
      order = await waitFor(cdp, sid,
        "(document.querySelector('.success .code')||{}).textContent || ''", 25000, 'booking confirmation');
      if (!order) throw new Error('no booking code on the confirmation');
      pass('place booking', 'code ' + order);
      await shot(cdp, sid, 'booking-done');
      console.log('BOOKING ' + order + (KEEP ? ' (kept)' : ''));
      note('a booking has no customer page: /track only reads orders, so the customer keeps the code and cannot check or cancel it');
    } else {
      /* 2b. if the shop has a product with options, exercise that path too:
         find the card that opens the options sheet, clear what the search added,
         then pick the last option and add it. */
      const variant = await evaluate(cdp, sid, `
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        const pmOn = () => { const pm = document.querySelector('#pm'); return !!(pm && pm.classList.contains('on')); };
        const cards = [...document.querySelectorAll('[data-open],[data-add]')].slice(0, 20);
        let target = null;
        for (const c of cards) {
          c.click();
          await sleep(80);
          if (pmOn()) {
            if (document.querySelectorAll('#pm [data-vr]').length) { target = c; break; }
            const x = document.getElementById('pmX'); if (x) x.click();
            await sleep(60);
          }
        }
        const clearCart = async () => {
          if (pmOn()) document.getElementById('pmX').click();
          const bar = document.querySelector('#cartbar');
          if (bar && bar.classList.contains('on')) {
            bar.click(); await sleep(200);
            const clr = document.getElementById('clr'); if (clr) clr.click();
            const x = document.getElementById('closeSheet'); if (x) x.click();
            await sleep(200);
          }
        };
        await clearCart();
        if (!target) {
          const plain = document.querySelector('[data-add]');
          if (plain) { plain.click(); await sleep(120); }
          return '';
        }
        target.click();
        await sleep(150);
        const opts = [...document.querySelectorAll('#pm [data-vr]')];
        const b = opts[opts.length - 1];
        if (!b) return '';
        const name = b.dataset.vr;
        b.click();
        await sleep(80);
        const add = document.getElementById('pmAdd');
        const label = (add.textContent || '').trim();
        add.click();
        await sleep(150);
        return name + ' | ' + label;
      `);
      if (variant) pass('pick option', variant);

      const cartOn = await waitFor(cdp, sid,
        "document.querySelector('#cartbar') && document.querySelector('#cartbar').classList.contains('on')",
        8000, 'cart bar');
      if (!cartOn) throw new Error('cart bar did not appear');
      pass('add to cart', 'cart bar visible with the item');

      /* 3. cart sheet → checkout form */
      await evaluate(cdp, sid, "document.querySelector('#cartbar').click(); return true;");
      await waitFor(cdp, sid, "!!document.querySelector('#next')", 8000, 'cart sheet');
      const total = await evaluate(cdp, sid, "return (document.querySelector('#sheetFoot .total')||{}).innerText || '';");
      if (variant) {
        const name = variant.split(' | ')[0];
        const line = await evaluate(cdp, sid,
          "return [...document.querySelectorAll('#sheetBody .ci')].map(e => e.innerText).join(' ~ ');");
        if (!line.includes(name)) throw new Error('cart line does not show the chosen option ' + name + ': ' + line.slice(0, 120));
        pass('option in cart', name + ' appears on the cart line');
      }
      await evaluate(cdp, sid, "document.querySelector('#next').click(); return true;");
      await waitFor(cdp, sid, "!!document.querySelector('#fName')", 8000, 'checkout form');
      pass('cart → checkout', (total || '').replace(/\s+/g, ' ').trim().slice(0, 40));
      await shot(cdp, sid, 'cart');

      /* 4. fill and send */
      const filled = await evaluate(cdp, sid, `
        const set = (id, v) => { const e = document.getElementById(id); if (!e) return false;
          e.value = v; e.dispatchEvent(new Event('input', { bubbles: true })); e.dispatchEvent(new Event('change', { bubbles: true })); return true; };
        const okName = set('fName', ${JSON.stringify(NAME)});
        const okPhone = set('fPhone', ${JSON.stringify(PHONE)});
        const okAddr = set('fAddr', ${JSON.stringify(ADDR)});
        const send = document.getElementById('send');
        if (!send) return 'no send button';
        send.click();
        return [okName, okPhone, okAddr].join(',');
      `);
      if (filled !== 'true,true,true') throw new Error('form fields missing: ' + filled);
      order = await waitFor(cdp, sid, "window.__lastOrder && window.__lastOrder.code", 25000, 'order response');
      if (!order) throw new Error('no order code');
      pass('place order', 'code ' + order + ' on ' + SHOP);
      await shot(cdp, sid, 'done');

      /* 5. the customer can track it */
      const trackUrl = `${BASE}/track?code=${encodeURIComponent(order)}&phone=${encodeURIComponent(PHONE)}`;
      await navigate(cdp, sid, trackUrl);
      const shown = await waitFor(cdp, sid,
        "document.body.innerText.includes(" + JSON.stringify(order) + ")", 15000, 'order on track page');
      if (!shown) throw new Error('order not shown on track page');
      const status = await evaluate(cdp, sid, "return (document.body.innerText||'').replace(/\\s+/g,' ').slice(0,160);");
      pass('track order', status.slice(0, 80));
      await shot(cdp, sid, 'track');
    }

    /* 6. no uncaught exceptions anywhere */
    if (cdp.exceptions.length) fail('no page errors', cdp.exceptions.slice(0, 2).join(' | '));
    else pass('no page errors');

    if (order && !isBooking) console.log('ORDER ' + order + (KEEP ? ' (kept)' : ''));
  } catch (e) {
    fail('walk', e.message);
  } finally {
    try { if (cdp) await cdp.send('Browser.close'); } catch (e) {}
    try { chrome.kill('SIGKILL'); } catch (e) {}
    try { rmSync(profile, { recursive: true, force: true }); } catch (e) {}
  }

  console.log('\n' + results.join('\n'));
  console.log(failed ? `\nSMOKE FAILED (${failed})` : '\nSMOKE OK');
  process.exit(failed ? 1 : 0);
}

main();
