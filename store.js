// Storage adapter. Prototype = localStorage (same browser only).
// Production: replace these 3 functions with Supabase/Firebase free-tier calls; nothing else changes.
const Store = {
  getSite(id){ const s=localStorage.getItem('site:'+id); return s?JSON.parse(s):null; },
  saveSite(id,data){ localStorage.setItem('site:'+id, JSON.stringify(data)); },
  newSite(template){
    const id='s'+Math.random().toString(36).slice(2,8);
    const key=Math.random().toString(36).slice(2,12); // owner secret in dashboard link
    const base=TEMPLATES[template];
    Store.saveSite(id,{template,ownerKey:key,...JSON.parse(JSON.stringify(base)),orders:[]});
    return {id,key};
  }
};
const TEMPLATES={
  barber:{label:'حلاق',name:'صالون الأناقة',phone:'01000000000',hours:'10 ص - 11 م',color:'#1f6f5c',
    items:[{n:'قص شعر',p:100},{n:'حلاقة دقن',p:50},{n:'قص + دقن',p:140}],action:'احجز موعد'},
  cafe:{label:'كافيه / مطعم',name:'كافيه الركن',phone:'01000000000',hours:'8 ص - 1 ص',color:'#8a4b2a',
    items:[{n:'قهوة تركي',p:40},{n:'كابتشينو',p:65},{n:'ساندوتش جبنة',p:80}],action:'اطلب'},
  supermarket:{label:'سوبر ماركت',name:'سوبر ماركت البركة',phone:'01000000000',hours:'8 ص - 12 م',color:'#2a5f9e',
    items:[{n:'أرز 1 كجم',p:35},{n:'زيت 1 لتر',p:70},{n:'لبن 1 لتر',p:30}],action:'اطلب توصيل'}
};
