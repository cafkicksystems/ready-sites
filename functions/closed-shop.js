const esc = s => String(s ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const colour=(s,fallback)=>/^#[0-9a-f]{6}$/i.test(s||'')?s:fallback;
const luminance=s=>{const a=s.slice(1).match(/../g).map(x=>parseInt(x,16)/255).map(x=>x<=.04045?x/12.92:((x+.055)/1.055)**2.4);return a[0]*.2126+a[1]*.7152+a[2]*.0722;};
function contrast(a,b){const x=luminance(a),y=luminance(b);return (Math.max(x,y)+.05)/(Math.min(x,y)+.05);}
function whatsapp(s){const n=String(s||'');return /^0\d{9,10}$/.test(n)?'2'+n:/^[1-9]\d{7,14}$/.test(n)?n:'';}
export function closedShop(shop, security={}) {
  const en=shop.lang==='en', t=shop.theme||{};
  const name=(en&&shop.name_en)||shop.name||'';
  const title=en?'This shop is closed':'المحل مقفول';
  const message=String(shop.message||'').trim();
  const number=whatsapp(shop.contact);
  const dark=t.dark===true, bg=colour(t.bg,dark?'#171613':'#faf7f0');
  let ink=colour(t.text,dark?'#f4efe6':'#211c16'), accent=colour(t.primary,'#675126');
  if(contrast(ink,bg)<4.5) ink=contrast('#ffffff',bg)>=4.5?'#ffffff':'#171613';
  if(contrast(accent,bg)<4.5) accent=ink;
  const shell=`<!doctype html><html lang="${en?'en':'ar'}" dir="${en?'ltr':'rtl'}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
  <title>${esc(name||title)}${name?' | '+title:''}</title><meta name="robots" content="noindex, nofollow"><meta name="description" content="${esc(message||title)}">
  <link rel="stylesheet" href="/fonts.css?v=45119eed"><style>
  :root{--bg:${bg};--ink:${ink};--accent:${accent}}*{box-sizing:border-box}
  body{margin:0;min-height:100svh;display:grid;place-items:center;padding:32px 22px;background:var(--bg);color:var(--ink);font:16px/1.8 Cairo,system-ui,sans-serif}
  main{width:min(100%,660px);border-block:1px solid color-mix(in srgb,var(--ink) 23%,transparent);padding:clamp(28px,6vw,62px) 0}
  .kicker{display:flex;align-items:center;gap:9px;color:var(--accent);font-size:.87rem;font-weight:750}.dot{width:7px;height:7px;border-radius:50%;background:currentColor}
  h1{font:700 clamp(2rem,6vw,3.45rem)/1.32 Cairo,system-ui,sans-serif;letter-spacing:-.025em;margin:.45em 0 .26em;overflow-wrap:anywhere}
  p{margin:.65rem 0 0;max-width:56ch;white-space:pre-line;overflow-wrap:anywhere}.acts{margin-top:1.45rem;display:flex;flex-wrap:wrap;gap:.75rem}
  a{font:750 .93rem Cairo,system-ui,sans-serif;color:var(--accent);text-decoration:none;border:1px solid currentColor;border-radius:999px;padding:.5rem 1.1rem}
  a:hover{color:var(--ink)}a:focus-visible{outline:2px solid currentColor;outline-offset:4px}</style></head><body><main>
  ${name?`<div class="kicker"><span class="dot" aria-hidden="true"></span>${title}</div>`:''}
  <h1 dir="auto">${esc(name||title)}</h1>
  <p dir="auto">${esc(message||(en?'This shop is not taking new orders or bookings.':'المحل مش بيستقبل طلبات أو حجوزات جديدة دلوقتي.'))}</p>
  ${(number||!shop.erased)?`<div class="acts">${number?`<a href="https://wa.me/${number}" rel="noopener noreferrer">${en?'Contact the shop on WhatsApp':'كلم المحل على واتساب'}</a>`:''}${!shop.erased?`<a href="/track${shop.handle?'?s='+encodeURIComponent(shop.handle):''}">${en?'Track an existing order or booking':'تابع طلب أو حجز موجود'}</a>`:''}</div>`:''}
  </main></body></html>`;
  return new Response(shell,{status:200,headers:{...security,'content-type':'text/html; charset=utf-8','cache-control':'no-store','x-robots-tag':'noindex, nofollow'}});
}
export function unknownShop(security={}){
  return new Response(`<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex"><title>لينك المحل مش موجود</title><link rel="stylesheet" href="/fonts.css?v=45119eed"><style>body{margin:0;min-height:100svh;display:grid;place-items:center;background:#faf7f0;color:#211c16;font:16px Cairo,sans-serif;padding:24px}main{max-width:34rem}h1{font-size:2rem}p{line-height:1.8}</style></head><body><main><h1>لينك المحل مش موجود</h1><p>اتأكد من اللينك أو اطلبه من صاحب المحل. مفيش معلومات كفاية عشان نعرف إذا كان المحل قفل.</p></main></body></html>`,{status:404,headers:{...security,'content-type':'text/html; charset=utf-8','cache-control':'no-store','x-robots-tag':'noindex'}});
}
