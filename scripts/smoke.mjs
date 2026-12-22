#!/usr/bin/env node
/* Customer smoke test — walks what a customer does, in a real browser, before a merge.
   open shop → add to cart → checkout form → order → /track.

   No dependencies: drives headless Chrome over the DevTools protocol with node's
   built-in WebSocket (node >= 22).

   Usage:
     node scripts/smoke.mjs --base http://localhost:8788 --shop zzqa-smoke-1
     node scripts/smoke.mjs --base https://readysites-eg.pages.dev --shop zzqa-smoke-1 --live
     node scripts/smoke.mjs --base http://localhost:8788 --shop zzqa-smoke-1 --keep

   There is no default target: --base is required, and the run refuses to start without it.
   The live site needs an explicit --live and a throwaway zzqa-* shop, because the run
   creates ONE real order (that is the point: the write path is what breaks). Shops we
   keep (the fixtures, the demos) are refused on the live site even with --live.
   Clean the order up with the code it prints:
     delete from orders where code = '<CODE>';
   Exit code 0 = all steps passed, 1 = something failed (prints which step), 2 = refused.
*/

import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync, mkdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { checkSmokeTarget } from './_guard.mjs';

const args = process.argv.slice(2);
const arg = (name, dflt) => {
  const i = args.indexOf('--' + name);
  return i >= 0 && args[i + 1] && !args[i + 1].startsWith('--') ? args[i + 1] : dflt;
};
/* مفيش هدف افتراضي: الفحص بيكتب طلب حقيقي، فلازم اللي بيشغّله يقول فين وبإذن مين. */
const BASE = arg('base', '');
/* The shop must be a real (non-demo) shop: a demo shop deliberately stops at the demo
   message instead of the checkout form, so a run against one can never pass and a red smoke
   means nothing. */
const SHOP = arg('shop', 'fixture-cafe');
const LIVE = args.includes('--live');
const KEEP = args.includes('--keep');
try {
  checkSmokeTarget({ base: BASE, shop: SHOP, live: LIVE });
} catch (e) {
  console.error(e.message);
  process.exit(2);
}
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
  let skipped = '';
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

    /* 1. the shop opens and has something to add. Start from an empty cart: clearing it through
       the UI depends on the cart bar, which is hidden whenever a sheet or the product modal is
       open, so a leftover item from probing used to survive and confuse every later assertion. */
    await navigate(cdp, sid, shopUrl);
    await evaluate(cdp, sid, `(function(){ try{ Object.keys(localStorage).filter(k=>/^rs_cart_/.test(k)).forEach(k=>localStorage.removeItem(k)); }catch(e){} return true; })();`);
    await navigate(cdp, sid, shopUrl);
    const adds = await waitFor(cdp, sid, "document.querySelectorAll('[data-add]').length", 15000, 'products');
    pass('open shop', `${adds} add buttons on ${shopUrl}`);
    await shot(cdp, sid, 'shop');

    /* 2. add to cart */
    await evaluate(cdp, sid, `
      const of = window.fetch;
      /* keep the answer, and also the refusal: a red run has to say why the order did not land */
      window.fetch = async (...a) => {
        const r = await of(...a);
        try {
          if (String(a[0]).includes('order_create')) {
            const body = await r.clone().text();
            window.__lastOrder = { status: r.status, body: body };
            try { window.__lastOrder.json = JSON.parse(body); } catch (e) {}
          }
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
        /* Only product cards ([data-open]) open the modal; [data-add] adds the plain product on
           the spot, which is how a leftover plain item used to end up in the cart. The option must
           be one that is not sold out: a disabled option swallows the click and the add then lands
           on the plain product at its base price. */
        const sleep = ms => new Promise(r => setTimeout(r, ms));
        const closePm = () => { const x = document.getElementById('pmX'); if (x) x.click(); };
        /* start from an empty cart: the add above left one plain item behind. The clear button is
           #clrTop now (it was #clr before the cart sheet was rebuilt), and the old code still asked
           for #clr, so it found nothing and cleared nothing. The bar is only reachable with no
           sheet or modal open, and the sheet takes a moment to draw, so both are waited for. */
        const until = async (fn, ms = 4000) => { const t = Date.now(); while (Date.now() - t < ms) { if (fn()) return true; await sleep(60); } return false; };
        if (document.querySelector('#pm.on')) closePm();
        if (document.querySelector('#sheet.on')) { const x = document.getElementById('closeSheet'); if (x) x.click(); }
        await until(() => !document.querySelector('#pm.on') && !document.querySelector('#sheet.on'));
        const bar0 = document.querySelector('#cartbar');
        if (bar0 && bar0.classList.contains('on')) {
          bar0.click();
          if (await until(() => !!document.getElementById('clrTop'))) {
            document.getElementById('clrTop').click();
            await until(() => { const b = document.querySelector('#cartbar'); return !b || !b.classList.contains('on'); });
          }
          const x2 = document.getElementById('closeSheet'); if (x2) x2.click();
          await until(() => !document.querySelector('#sheet.on'));
        }
        const bar1 = document.querySelector('#cartbar');
        const cartNow = Object.keys(localStorage).filter(k => /^rs_cart_/.test(k)).map(k => k + '=' + localStorage.getItem(k)).join(';');
        if (bar1 && bar1.classList.contains('on')) return 'cart not empty: bar=' + bar1.className + ' cart=' + cartNow;
        let target = null, optName = '', label = '';
        const cards = [...document.querySelectorAll('[data-open]')].slice(0, 24);
        for (const c of cards) {
          c.click(); await sleep(150);
          const pm = document.querySelector('#pm.on');
          if (!pm) continue;
          const opts = [...pm.querySelectorAll('[data-vr]')].filter(b => !b.disabled);
          if (opts.length) { target = c; break; }
          closePm(); await sleep(100);
        }
        if (!target) {
          const plain = document.querySelector('[data-add]');
          if (plain) { plain.click(); await sleep(150); }
          return '';
        }
        const opts = [...document.querySelectorAll('#pm.on [data-vr]')].filter(b => !b.disabled);
        const b = opts[0];
        optName = b.dataset.vr;
        b.click(); await sleep(150);
        const add = document.getElementById('pmAdd');
        label = (add.textContent || '').trim();
        add.click(); await sleep(250);
        return optName + ' | ' + label;
      `);
      if (variant === 'cart not empty') throw new Error('the cart would not clear before the variant add');
      if (variant) pass('pick option', variant);

      /* the cart bar is hidden while the product modal or the cart sheet is open, so close what
         the add left open before waiting for the bar */
      await evaluate(cdp, sid, `(function(){
        const pm=document.querySelector('#pm.on'); if(pm){ const x=document.getElementById('pmX'); if(x) x.click(); }
        const sh=document.querySelector('#sheet.on'); if(sh){ const x=document.getElementById('closeSheet'); if(x) x.click(); }
        return true; })();`);
      await sleep(300);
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
        const lines = await evaluate(cdp, sid,
          "return document.querySelectorAll('#sheetBody .ci').length;");
        if (lines !== 1) throw new Error('the cart holds ' + lines + ' lines after clearing and adding one variant, expected 1: ' + line.slice(0, 120));
        if (!line.includes(name)) throw new Error('cart line does not show the chosen option ' + name + ': ' + line.slice(0, 120));
        /* the price on the line must be the option's price, not the product's base price */
        const want = (variant.split('·')[1] || '').match(/[0-9]+(?:[.,][0-9]+)?/);
        if (want) {
          const got = (line.match(/[0-9]+(?:[.,][0-9]+)?/g) || []).map(x => Number(String(x).replace(',', '.')));
          if (!got.includes(Number(String(want[0]).replace(',', '.')))) {
            throw new Error('cart line shows ' + line.replace(/\s+/g, ' ').slice(0, 100) + ' but the option costs ' + want[0]);
          }
        }
        pass('option in cart', name + ' appears on the cart line at the option price');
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
      /* stop as soon as the server answers, whether that is a code or a refusal */
      for (let i = 0; i < 50 && !order; i++) {
        const state = await evaluate(cdp, sid,
          "return window.__lastOrder ? ((window.__lastOrder.json && window.__lastOrder.json.code) || 'answered') : '';");
        if (state === 'answered') break;
        order = state;
        if (!order) await new Promise(r => setTimeout(r, 400));
      }
      if (!order) {
        const why = await evaluate(cdp, sid, "return JSON.stringify(window.__lastOrder || {none:true}).slice(0, 400);");
        throw new Error('no order code; the last order answer was: ' + why);
      }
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
    /* A closed shop is not a defect: the server refuses the order with error "closed" and the
       next opening time. Say so and skip, so a red smoke keeps meaning something. */
    if (/"error"\s*:\s*"closed"/.test(String(e && e.message))) {
      skipped = String(e.message).slice(0, 200);
      results.push('SKIP walk — the shop is closed, so there is no order to place: ' + skipped);
    } else fail('walk', e.message);
  } finally {
    try { if (cdp) await cdp.send('Browser.close'); } catch (e) {}
    try { chrome.kill('SIGKILL'); } catch (e) {}
    try { rmSync(profile, { recursive: true, force: true }); } catch (e) {}
  }

  console.log('\n' + results.join('\n'));
  if (skipped) console.log('\nSMOKE SKIPPED (shop closed, not a defect)');
  else console.log(failed ? `\nSMOKE FAILED (${failed})` : '\nSMOKE OK');
  process.exit(failed ? 1 : 0);
}

main();
