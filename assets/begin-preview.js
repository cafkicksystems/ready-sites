(function(){
  const frame=document.getElementById('shopPreview'), name=document.getElementById('shopName');
  const trade=document.getElementById('shopTrade'), go=document.getElementById('goBuild');
  const error=document.getElementById('previewError'), screen=document.getElementById('previewScreen');
  const phone=document.getElementById('previewDevice');
  const motion=matchMedia('(prefers-reduced-motion: no-preference)');
  const fit=()=>screen.style.setProperty('--phone-scale',String(screen.clientWidth/390));
  if('ResizeObserver' in window) new ResizeObserver(fit).observe(screen);
  window.addEventListener('resize',fit); fit();
  let transition;
  const feedback=(keyframes,ms)=>{if(!motion.matches || !phone.animate) return; transition?.cancel(); transition=phone.animate(keyframes,{duration:ms,easing:'ease-out'});};
  if(!window.TEMPLATES) {error.hidden=false; return;}
  const enLabels=new Map(Object.entries(RS_DICT.ar).filter(([k])=>/^lp\.c\d+$/.test(k)).map(([k,v])=>[v, RS_DICT.en[k]]));
  const language=()=>window.RSLANG?.lang||'ar';
  function options(){
    const selected=trade.value || 'cafe';
    trade.replaceChildren(...Object.entries(TEMPLATES).map(([key,t])=>new Option(language()==='en'?(enLabels.get(t.label)||t.label):t.label,key)));
    trade.value=selected;
  }
  let ready=false, studio=false;
  let timeout;
  const wait=()=>{clearTimeout(timeout); timeout=setTimeout(()=>{if(!ready) error.hidden=false;},8000);};
  function sync(){
    const value=name.value.trim();
    const p=new URLSearchParams({trade:trade.value}); if(value) p.set('name',value);
    go.href='build.html?'+p+'#build';
    const useStudio=TEMPLATES[trade.value]?.siteType==='present';
    if(useStudio!==studio){studio=useStudio; ready=false; error.hidden=true; wait(); frame.src='/site?starter=1'+(studio?'&trade=studio':''); return;}
    frame.contentWindow?.postMessage({type:'rs:starter:update',name:value,trade:trade.value,lang:language()},location.origin);
  }
  window.addEventListener('message',e=>{
    if(e.source!==frame.contentWindow || e.origin!==location.origin) return;
    if(e.data?.type==='rs:starter:ready') sync();
    if(e.data?.type==='rs:starter:paint'){ready=true; error.hidden=true; clearTimeout(timeout);}
  });
  frame.addEventListener('load',sync);
  name.addEventListener('input',sync);
  trade.addEventListener('change',()=>{sync(); feedback([{opacity:.72},{opacity:1}],280);});
  document.addEventListener('rslang',()=>{options(); sync();});
  options(); sync();
  wait();
})();
