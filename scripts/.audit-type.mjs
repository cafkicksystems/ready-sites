#!/usr/bin/env node
/* one-off typography audit: where do Western digits show up, what font actually renders, how heavy */
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
const args = process.argv.slice(2);
const many = n => args.reduce((a, x, i) => (x === '--' + n && args[i + 1] ? a.concat(args[i + 1]) : a), []);
const BASE = 'https://ready-sites.pages.dev';
const PATHS = many('path').length ? many('path') : ['/', '/s/hlwyat-alsaada'];
const WIDTH = Number((args.indexOf('--width') >= 0 && args[args.indexOf('--width') + 1]) || 390);
const PORT = 9621;
const sleep = ms => new Promise(r => setTimeout(r, ms));
const profile = mkdtempSync(join(tmpdir(), 'typeaudit-'));
const chrome = spawn('google-chrome', ['--headless=new', '--disable-gpu', '--no-sandbox', '--no-first-run',
  '--disable-dev-shm-usage', `--window-size=${WIDTH},844`, '--user-data-dir=' + profile,
  '--remote-debugging-port=' + PORT, 'about:blank'], { stdio: 'ignore' });
async function wsUrl() {
  for (let i = 0; i < 80; i++) {
    try { const r = await fetch(`http://127.0.0.1:${PORT}/json/version`); if (r.ok) { const j = await r.json(); if (j.webSocketDebuggerUrl) return j.webSocketDebuggerUrl; } } catch (e) {}
    await sleep(150);
  }
  throw new Error('chrome did not start');
}
const ws = new WebSocket(await wsUrl());
await new Promise((res, rej) => { ws.addEventListener('open', res, { once: true }); ws.addEventListener('error', rej, { once: true }); });
let id = 0; const pend = new Map();
ws.addEventListener('message', ev => { const m = JSON.parse(ev.data); if (m.id && pend.has(m.id)) { const p = pend.get(m.id); pend.delete(m.id); m.error ? p.rej(new Error(m.error.message)) : p.res(m.result); } });
const send = (method, params = {}, sessionId) => new Promise((res, rej) => { const i = ++id; pend.set(i, { res, rej }); ws.send(JSON.stringify({ id: i, method, params, ...(sessionId ? { sessionId } : {}) })); });
const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
const { sessionId: sid } = await send('Target.attachToTarget', { targetId, flatten: true });
await send('Page.enable', {}, sid); await send('Runtime.enable', {}, sid); await send('Network.enable', {}, sid); await send('Network.setCacheDisabled', { cacheDisabled: true }, sid);
await send('Emulation.setDeviceMetricsOverride', { width: WIDTH, height: 844, deviceScaleFactor: 2, mobile: WIDTH < 600 }, sid);
const ev = async expr => {
  const r = await send('Runtime.evaluate', { expression: `(async () => { ${expr} })()`, returnByValue: true, awaitPromise: true }, sid);
  if (r.exceptionDetails) throw new Error(JSON.stringify(r.exceptionDetails).slice(0, 300));
  return r.result && r.result.value;
};
for (const p of PATHS) {
  await send('Page.navigate', { url: BASE + p }, sid);
  for (let i = 0; i < 80; i++) { if (await ev("return document.readyState==='complete'")) break; await sleep(200); }
  await sleep(900);
  const out = await ev(`
    const re=/[0-9]/;
    const walker=document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    const hits=[]; let n;
    while((n=walker.nextNode())){
      const t=n.nodeValue; if(!t||!re.test(t)) continue;
      const el=n.parentElement; if(!el) continue;
      const st=getComputedStyle(el);
      if(st.display==='none'||st.visibility==='hidden') continue;
      const r=el.getBoundingClientRect(); if(!r.width&&!r.height) continue;
      hits.push((el.tagName.toLowerCase()+(el.className?'.'+String(el.className).split(' ')[0]:''))+' :: '+t.trim().slice(0,36));
    }
    const fonts=[...document.fonts].filter(f=>f.status==='loaded').map(f=>f.family+'/'+f.weight);
    const res=performance.getEntriesByType('resource');
    const by={}; let bytes=0;
    for(const r of res){ const b=r.transferSize||0; bytes+=b; const k=(r.name.match(/\\.(woff2|css|js|png|jpg|webp|svg|json)/)||[,'other'])[1]; by[k]=(by[k]||0)+b; }
    return JSON.stringify({ digits:hits.length, samples:hits.slice(0,10), bodyFont:getComputedStyle(document.body).fontFamily, fonts:[...new Set(fonts)], kb:Math.round(bytes/1024), by });
  `);
  const d = JSON.parse(out);
  console.log(`\n== ${p} @${WIDTH}  weight=${d.kb}KB  latinDigitNodes=${d.digits}`);
  console.log('   font:', d.bodyFont, '| loaded:', d.fonts.join(', ') || '(none)');
  console.log('   by type:', JSON.stringify(d.by));
  if (d.samples.length) console.log('   digits:', d.samples.join('\n           '));
}
try { await send('Browser.close'); } catch (e) {}
chrome.kill('SIGKILL');
try { rmSync(profile, { recursive: true, force: true }); } catch (e) {}
