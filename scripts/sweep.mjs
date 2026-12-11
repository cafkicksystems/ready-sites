#!/usr/bin/env node
/* Template sweep — opens each shop at phone width and reports layout problems.
   Read-only: it never adds to a cart or creates anything.

   Usage:
     node scripts/sweep.mjs                      # every demo shop on the live site
     node scripts/sweep.mjs --base http://localhost:8788 --shop a --shop b
     node scripts/sweep.mjs --width 390 --shots  # save a screenshot per shop

   For each shop it reports: horizontal overflow (page wider than the viewport),
   elements sticking out past the right edge, uncaught page errors, and the
   heading it found. Exit code 1 if any shop has overflow or a page error.
*/

import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const args = process.argv.slice(2);
const arg = (name, dflt) => {
  const i = args.indexOf('--' + name);
  return i >= 0 && args[i + 1] && !args[i + 1].startsWith('--') ? args[i + 1] : dflt;
};
const many = name => args.reduce((acc, a, i) => (a === '--' + name && args[i + 1] ? acc.concat(args[i + 1]) : acc), []);
const BASE = arg('base', 'https://readysites-eg.pages.dev').replace(/\/$/, '');
const WIDTH = Number(arg('width', 390));
const SHOTS = args.includes('--shots');
const SHOPS = many('shop').length ? many('shop') : [
  'hlwyat-alsaada', 'wrd-alyasmyn', 'sydlya-alsfa', 'mrkz-lmsa-jmal',
  'jym-alqwa', 'ayada-d-ahmd-llasnan',
];
const PORT = 9611;
const sleep = ms => new Promise(r => setTimeout(r, ms));

const profile = mkdtempSync(join(tmpdir(), 'sweep-'));
const chrome = spawn('google-chrome', ['--headless=new', '--disable-gpu', '--no-sandbox', '--no-first-run',
  '--disable-dev-shm-usage', `--window-size=${WIDTH},844`, '--user-data-dir=' + profile,
  '--remote-debugging-port=' + PORT, 'about:blank'], { stdio: 'ignore' });

async function wsUrl() {
  for (let i = 0; i < 80; i++) {
    try {
      const r = await fetch(`http://127.0.0.1:${PORT}/json/version`);
      if (r.ok) { const j = await r.json(); if (j.webSocketDebuggerUrl) return j.webSocketDebuggerUrl; }
    } catch (e) {}
    await sleep(150);
  }
  throw new Error('chrome did not start');
}

const ws = new WebSocket(await wsUrl());
await new Promise((res, rej) => { ws.addEventListener('open', res, { once: true }); ws.addEventListener('error', rej, { once: true }); });
let id = 0; const pend = new Map(); const exceptions = [];
ws.addEventListener('message', ev => {
  const m = JSON.parse(ev.data);
  if (m.id && pend.has(m.id)) { const p = pend.get(m.id); pend.delete(m.id); m.error ? p.rej(new Error(m.error.message)) : p.res(m.result); return; }
  if (m.method === 'Runtime.exceptionThrown') {
    const d = m.params && m.params.exceptionDetails;
    exceptions.push((d && (d.text || (d.exception && d.exception.description))) || 'exception');
  }
});
const send = (method, params = {}, sessionId) => new Promise((res, rej) => { const i = ++id; pend.set(i, { res, rej }); ws.send(JSON.stringify({ id: i, method, params, ...(sessionId ? { sessionId } : {}) })); });
const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
const { sessionId: sid } = await send('Target.attachToTarget', { targetId, flatten: true });
await send('Page.enable', {}, sid); await send('Runtime.enable', {}, sid);
await send('Emulation.setDeviceMetricsOverride', { width: WIDTH, height: 844, deviceScaleFactor: 2, mobile: true }, sid);
const ev = async expr => {
  const r = await send('Runtime.evaluate', { expression: `(async () => { ${expr} })()`, returnByValue: true, awaitPromise: true }, sid);
  if (r.exceptionDetails) throw new Error(JSON.stringify(r.exceptionDetails).slice(0, 200));
  return r.result && r.result.value;
};

let bad = 0;
const rows = [];
for (const handle of SHOPS) {
  exceptions.length = 0;
  await send('Page.navigate', { url: `${BASE}/s/${handle}` }, sid);
  let ready = false;
  for (let i = 0; i < 80; i++) {
    if (await ev("return document.readyState === 'complete' && !!document.querySelector('main, .wrap, h1')")) { ready = true; break; }
    await sleep(200);
  }
  await sleep(700);
  const info = await ev(`
    const de = document.documentElement;
    const overflow = Math.max(0, de.scrollWidth - innerWidth);
    const out = [...document.querySelectorAll('body *')].filter(e => {
      const r = e.getBoundingClientRect();
      return r.width > 4 && r.height > 4 && r.right > innerWidth + 1.5;
    }).slice(0, 5).map(e => (e.tagName.toLowerCase() + '.' + String(e.className || '').split(' ')[0] + ' right=' + Math.round(e.getBoundingClientRect().right)));
    const small = [...document.querySelectorAll('button, a, [role=button], input, select, textarea')].filter(e => {
      const r = e.getBoundingClientRect();
      if (!r.width || !r.height) return false;
      const st = getComputedStyle(e);
      if (st.visibility === 'hidden' || st.display === 'none') return false;
      if (e.closest('.sr, [aria-hidden=true]')) return false;
      return r.width < 34 || r.height < 34;
    }).map(e => {
      const r = e.getBoundingClientRect();
      return (e.tagName.toLowerCase() + (e.className ? '.' + String(e.className).split(' ')[0] : '')) +
        ' ' + Math.round(r.width) + 'x' + Math.round(r.height) +
        ' "' + (e.textContent || e.getAttribute('aria-label') || '').trim().slice(0, 18) + '"';
    });
    return JSON.stringify({
      overflow, out,
      vw: innerWidth, sw: de.scrollWidth,
      h1: (document.querySelector('h1') || {}).textContent || '',
      adds: document.querySelectorAll('[data-add],[data-open]').length,
      sheet: !!document.querySelector('#sheet'),
      smallCount: small.length,
      small: small.slice(0, 4)
    });
  `);
  const d = JSON.parse(info);
  const errs = exceptions.slice(0, 2);
  const problem = d.overflow > 1 || errs.length > 0;
  if (problem) bad++;
  rows.push(`${problem ? 'BAD ' : 'OK  '} ${handle.padEnd(22)} vw=${d.vw} sw=${d.sw} overflow=${d.overflow} cards=${d.adds} smallTaps=${d.smallCount}${errs.length ? ' errors=' + errs.join(' | ').slice(0, 120) : ''}${d.out.length ? '\n      sticking out: ' + d.out.join(', ') : ''}${d.small.length ? '\n      small: ' + d.small.join(' | ') : ''}`);
  if (SHOTS) {
    const { data } = await send('Page.captureScreenshot', { format: 'png' }, sid);
    const file = '/downloads/sweep-' + handle + '.png';
    writeFileSync(file, Buffer.from(data, 'base64'));
    rows.push('      shot ' + file);
  }
}

console.log(rows.join('\n'));
console.log(bad ? `\nSWEEP: ${bad} shop(s) with problems` : '\nSWEEP OK');
try { await send('Browser.close'); } catch (e) {}
chrome.kill('SIGKILL');
try { rmSync(profile, { recursive: true, force: true }); } catch (e) {}
process.exit(bad ? 1 : 0);
