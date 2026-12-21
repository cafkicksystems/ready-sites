/* The product feed Google reads. Two defects reached production because nothing tested the file
   itself: a sold-out item was dropped (so it vanished from Shopping and lost its listing), and an
   item with no photo shipped with no g:image_link (so Google rejected that entry on every read).
   These assertions fail the build if either comes back. No network: feedXml is called directly. */
import { pathToFileURL } from 'node:url';
import { join } from 'node:path';

const ORIGIN = 'https://shop.example';
const IMG = 'https://cdn.example/a.jpg';

export async function checkFeed(root) {
  const mod = await import(pathToFileURL(join(root, 'functions', 's', '[[path]].js')).href);
  const feedXml = mod.feedXml;
  if (typeof feedXml !== 'function') return { fail: ['functions/s/[[path]].js no longer exports feedXml'], ok: [] };

  const shop = { lang: 'ar', name: 'محل تجربة', currency: 'ج.م', tagline: '' };
  const products = [
    { id: 1, name: 'قهوة', price: 30, image: IMG, active: true },
    { id: 2, name: 'تشيز كيك', price: 45, image: IMG, active: true, sold_out: true },
    { id: 3, name: 'عصير', price: 25, image: '', active: true },
    { id: 4, name: 'قديم', price: 10, image: IMG, active: false },
    { id: 5, name: 'بمقاسات', price: 100, image: IMG, active: true, variants: [{ name: 'S', price: 100, sold: true }, { name: 'M', price: 110, sold: true }] },
    { id: 6, name: 'صورة غير آمنة', price: 20, image: 'http://insecure.example/a.jpg', active: true },
  ];
  const xml = feedXml({ shop, products }, 'test-shop', ORIGIN);
  const items = [...xml.matchAll(/<item>[\s\S]*?<\/item>/g)].map(m => m[0]);
  const fail = [], ok = [];
  const check = (cond, msg) => cond ? ok.push(msg) : fail.push(msg);

  check(items.length === 3, 'feed lists the three products that can be listed (got ' + items.length + ')');
  check(/<g:id>2<\/g:id>/.test(xml), 'a sold-out product stays in the feed');
  check(/<g:id>2<\/g:id>[\s\S]*?<g:availability>out_of_stock<\/g:availability>/.test(xml), 'the sold-out product is marked out_of_stock');
  check(/<g:id>1<\/g:id>[\s\S]*?<g:availability>in_stock<\/g:availability>/.test(xml), 'a normal product is in_stock');
  check(!/<g:id>3<\/g:id>/.test(xml), 'a product with no photo is left out');
  check(!/<g:id>6<\/g:id>/.test(xml), 'a product whose photo is not https is left out');
  check(!/<g:id>4<\/g:id>/.test(xml), 'an inactive product is left out');
  check(/<g:id>5<\/g:id>[\s\S]*?<g:availability>out_of_stock<\/g:availability>/.test(xml), 'a product whose variants are all sold is out_of_stock');
  check(items.every(i => /<g:image_link>https:\/\/[^<]+<\/g:image_link>/.test(i)), 'every item carries an https g:image_link');
  const avails = [...xml.matchAll(/<g:availability>([^<]*)<\/g:availability>/g)].map(m => m[1]);
  check(avails.length === items.length && avails.every(a => a === 'in_stock' || a === 'out_of_stock'), 'availability is only ever in_stock or out_of_stock');
  check(/<g:price>30\.00 EGP<\/g:price>/.test(xml), 'the price keeps its currency code');

  const empty = feedXml({ shop, products: [{ id: 9, name: 'بلا صورة', price: 5, image: '', active: true }] }, 'test-shop', ORIGIN);
  check(!/<item>/.test(empty), 'a shop whose only product has no photo yields a feed with no items, not an empty image_link');

  return { fail, ok };
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const root = process.cwd();
  const { fail, ok } = await checkFeed(root);
  for (const f of fail) console.log('FAIL ' + f);
  if (fail.length) process.exit(1);
  console.log('ok: ' + ok.length + ' feed assertions pass');
}
