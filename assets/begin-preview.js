(function(){
  const frame=document.getElementById('shopPreview'), name=document.getElementById('shopName');
  const trade=document.getElementById('shopTrade'), go=document.getElementById('goBuild');
  const error=document.getElementById('previewError');
  if(!window.TEMPLATES) {error.hidden=false; return;}
  const enLabels=new Map(Object.entries(RS_DICT.ar).filter(([k])=>/^lp\.c\d+$/.test(k)).map(([k,v])=>[v, RS_DICT.en[k]]));
  const language=()=>window.RSLANG?.lang||'ar';
  function options(){
    const selected=trade.value || 'cafe';
    trade.replaceChildren(...Object.entries(TEMPLATES).map(([key,t])=>new Option(language()==='en'?(enLabels.get(t.label)||t.label):t.label,key)));
    trade.value=selected;
  }
  let ready=false, studio=false;
  function sync(){
    const value=name.value.trim();
    const p=new URLSearchParams({trade:trade.value}); if(value) p.set('name',value);
    go.href='build.html?'+p+'#build';
    const useStudio=TEMPLATES[trade.value]?.siteType==='present';
    if(useStudio!==studio){studio=useStudio; ready=false; frame.src='/site?starter=1'+(studio?'&trade=studio':''); return;}
    frame.contentWindow?.postMessage({type:'rs:starter:update',name:value,trade:trade.value,lang:language()},location.origin);
  }
  window.addEventListener('message',e=>{
    if(e.source!==frame.contentWindow || e.origin!==location.origin || e.data?.type!=='rs:starter:ready') return;
    ready=true; error.hidden=true; sync();
  });
  frame.addEventListener('load',sync);
  name.addEventListener('input',sync); trade.addEventListener('change',sync);
  document.addEventListener('rslang',()=>{options(); sync();});
  options(); sync();
  setTimeout(()=>{if(!ready) error.hidden=false;},6500);
})();
