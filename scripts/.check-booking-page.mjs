/* one-off: the booking view on /track — renders, cancels, and repaints */
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const CODE = process.argv[2];
const PHONE = process.argv[3] || '01099998877';
const PORT = 9663;
const sleep = ms => new Promise(r => setTimeout(r, ms));
const profile = mkdtempSync(join(tmpdir(), 'bkt-'));
const chrome = spawn('google-chrome', ['--headless=new', '--disable-gpu', '--no-sandbox', '--no-first-run',
  '--disable-dev-shm-usage', '--window-size=390,844', '--user-data-dir=' + profile,
  '--remote-debugging-port=' + PORT, 'about:blank'], { stdio: 'ignore' });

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
ws.addEventListener('message', ev => {
  const m = JSON.parse(ev.data);
  if (m.id && pend.has(m.id)) { const p = pend.get(m.id); pend.delete(m.id); m.error ? p.rej(new Error(m.error.message)) : p.res(m.result); return; }
  if (m.method === 'Page.javascriptDialogOpening') send('Page.handleJavaScriptDialog', { accept: true }, sid).catch(() => {});
});
const send = (method, params = {}, sessionId) => new Promise((res, rej) => { const i = ++id; pend.set(i, { res, rej }); ws.send(JSON.stringify({ id: i, method, params, ...(sessionId ? { sessionId } : {}) })); });
const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
const { sessionId: sid } = await send('Target.attachToTarget', { targetId, flatten: true });
await send('Page.enable', {}, sid); await send('Runtime.enable', {}, sid);
await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 2, mobile: true }, sid);
const ev = async expr => {
  const r = await send('Runtime.evaluate', { expression: `(async () => { ${expr} })()`, returnByValue: true, awaitPromise: true }, sid);
  if (r.exceptionDetails) throw new Error(JSON.stringify(r.exceptionDetails).slice(0, 300));
  return r.result && r.result.value;
};

await send('Page.navigate', { url: `https://ready-sites.pages.dev/track?code=${CODE}&phone=${PHONE}` }, sid);
for (let i = 0; i < 100; i++) { if (await ev("return !!(document.querySelector('#res') && !document.querySelector('#res').classList.contains('t-hide'))")) break; await sleep(200); }
await sleep(600);
const before = await ev(`return JSON.stringify({
  code: (document.getElementById('code')||{}).textContent,
  pill: (document.getElementById('pill')||{}).textContent,
  items: (document.getElementById('items')||{}).innerText.replace(/\\n/g,' | ').slice(0,200),
  hasCancel: !!document.getElementById('bkCancel'),
  title: document.title,
  steps: document.querySelectorAll('#steps li').length
});`);
const { data } = await send('Page.captureScreenshot', { format: 'png' }, sid);
writeFileSync('/downloads/booking-page.png', Buffer.from(data, 'base64'));

await ev("document.getElementById('bkCancel').click(); return true;");
await sleep(2500);
const after = await ev(`return JSON.stringify({
  pill: (document.getElementById('pill')||{}).textContent,
  hasCancel: !!document.getElementById('bkCancel'),
  note: !document.getElementById('cancelNote').classList.contains('t-hide'),
  msg: (document.getElementById('items')||{}).innerText.replace(/\\n/g,' | ').slice(0,80)
});`);
const shot2 = await send('Page.captureScreenshot', { format: 'png' }, sid);
writeFileSync('/downloads/booking-page-cancelled.png', Buffer.from(shot2.data, 'base64'));

console.log('BEFORE ' + before);
console.log('AFTER  ' + after);
console.log('SHOTS /downloads/booking-page.png /downloads/booking-page-cancelled.png');
try { await send('Browser.close'); } catch (e) {}
chrome.kill('SIGKILL');
try { rmSync(profile, { recursive: true, force: true }); } catch (e) {}
process.exit(0);
