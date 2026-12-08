import puppeteer from 'puppeteer';
const B='https://ready-sites.pages.dev';
const b=await puppeteer.launch({args:['--no-sandbox','--disable-dev-shm-usage']});
const p=await b.newPage();
await p.setViewport({width:390,height:844,deviceScaleFactor:2});
const out={};
await p.goto(B+'/s/caf',{waitUntil:'networkidle2'});
await p.waitForSelector('.p-card');
out.shopUrl=await p.evaluate(()=>location.pathname);
// click the product name link -> navigates to the product URL and opens the modal
const href=await p.evaluate(()=>document.querySelector('.p-card .nm').getAttribute('href'));
out.cardHref=href;
await Promise.all([p.waitForNavigation({waitUntil:'networkidle2'}).catch(()=>{}), p.click('.p-card .nm')]);
await new Promise(r=>setTimeout(r,1200));
out.afterClickUrl=await p.evaluate(()=>location.pathname);
out.afterClickTitle=await p.title();
out.modalOpen=await p.evaluate(()=>document.getElementById('pm').classList.contains('on'));
out.modalName=await p.evaluate(()=>{const h=document.querySelector('#pm h2');return h?h.textContent:'';});
// open a second product from the shop page in-page (client-side) and check the address
await p.goto(B+'/s/caf',{waitUntil:'networkidle2'});
await p.evaluate(()=>openProduct(byId(shop_products_probe||0))).catch(()=>{});
out.backUrl=await p.evaluate(()=>location.pathname);
await b.close();
console.log(JSON.stringify(out,null,1));
