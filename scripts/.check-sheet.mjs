/* one-off check: toast lives inside the sheet, and the checkout sheet is tall enough */
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const PORT = 9555;
const BASE = process.argv[2] || 'https://ready-sites.pages.dev';
const SHOP = process.argv[3] || 'hlwyat-alsaada';
const sleep = ms => new Promise(r => setTimeout(r, ms));

const profile = mkdtempSync(join(tmpdir(), 'chk-'));
const chrome = spawn('google-chrome', ['--headless=new','--disable-gpu','--no-sandbox','--no-first-run',
  '--disable-dev-shm-usage','--window-size=390,844','--user-data-dir='+profile,
  '--remote-debugging-port='+PORT,'about:blank'], { stdio: 'ignore' });

async function wsUrl() {
  for (let i = 0; i < 80; i++) {
    try { const r = await fetch(`http://127.0.0.1:${PORT}/json/version`); if (r.ok) { const j = await r.json(); if (j.webSocketDebuggerUrl) return j.webSocketDebuggerUrl; } } catch (e) {}
    await sleep(150);
  }
  throw new Error('no chrome');
}

const ws = new WebSocket(await wsUrl());
await new Promise((res, rej) => { ws.addEventListener('open', res, { once: true }); ws.addEventListener('error', rej, { once: true }); });
let id = 0; const pend = new Map();
ws.addEventListener('message', ev => { const m = JSON.parse(ev.data); if (m.id && pend.has(m.id)) { const p = pend.get(m.id); pend.delete(m.id); m.error ? p.rej(new Error(m.error.message)) : p.res(m.result); } });
const send = (method, params = {}, sessionId) => new Promise((res, rej) => { const i = ++id; pend.set(i, { res, rej }); ws.send(JSON.stringify({ id: i, method, params, ...(sessionId ? { sessionId } : {}) })); });
const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
const { sessionId: sid } = await send('Target.attachToTarget', { targetId, flatten: true });
await send('Page.enable', {}, sid); await send('Runtime.enable', {}, sid);
await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true }, sid);
const ev = async expr => { const r = await send('Runtime.evaluate', { expression: `(async () => { ${expr} })()`, returnByValue: true, awaitPromise: true }, sid); if (r.exceptionDetails) throw new Error(JSON.stringify(r.exceptionDetails).slice(0,200)); return r.result && r.result.value; };

await send('Page.navigate', { url: `${BASE}/s/${SHOP}` }, sid);
for (let i = 0; i < 100; i++) { if (await ev("return document.querySelectorAll('[data-add]').length > 0")) break; await sleep(200); }

const out = await ev(`
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  document.querySelector('[data-add]').click();
  await sleep(300);
  const bar = document.querySelector('#cartbar');
  if (bar && bar.classList.contains('on')) bar.click();
  await sleep(400);
  const next = document.getElementById('next');
  if (next) next.click();
  await sleep(500);
  const sheet = document.getElementById('sheet');
  const send2 = document.getElementById('send');
  if (send2) send2.click();           // empty form -> an in-sheet toast
  await sleep(300);
  const t = document.getElementById('toast');
  const sr = sheet.getBoundingClientRect();
  const tr = t.getBoundingClientRect();
  const hdr = document.querySelector('.topbar') ? document.querySelector('.topbar').getBoundingClientRect() : null;
  const br = send2 ? send2.getBoundingClientRect() : null;
  return JSON.stringify({
    toastParent: t.parentElement.id || t.parentElement.tagName,
    toastInsideSheet: sheet.contains(t),
    toastTop: Math.round(tr.top), toastBottom: Math.round(tr.bottom),
    sheetTop: Math.round(sr.top), sheetH: Math.round(sr.height), vh: innerHeight,
    toastOverHeader: hdr ? (tr.top < hdr.bottom && tr.bottom > hdr.top) : null,
    toastOverSheet: tr.top >= sr.top - 2 && tr.bottom <= sr.bottom + 2,
    confirmVisible: br ? (br.top >= 0 && br.bottom <= innerHeight) : null,
    confirmBottom: br ? Math.round(br.bottom) : null,
    toastText: (t.textContent || '').slice(0, 40)
  });
`);
console.log(out);
const { data } = await send('Page.captureScreenshot', { format: 'png' }, sid);
writeFileSync('/downloads/sheet-check.png', Buffer.from(data, 'base64'));
console.log('SHOT /downloads/sheet-check.png');
try { await send('Browser.close'); } catch (e) {}
chrome.kill('SIGKILL'); try { rmSync(profile, { recursive: true, force: true }); } catch (e) {}
process.exit(0);
