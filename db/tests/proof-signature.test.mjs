import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { requireTarget, openRun } from './_target.mjs';
/* مفيش تشغيل من غير هدف مؤقت: الحارس بيتنادى قبل أي اتصال */
const TARGET = requireTarget();
const RUN = openRun(TARGET);
const db = new PGlite({ dataDir: RUN.dir, extensions: { pgcrypto } });

await db.exec('create extension if not exists pgcrypto; create role anon; create role authenticated;');
let file = readFileSync(new URL('../partner-money-path.sql', import.meta.url),'utf8').split('-- (١٠) فحص الانتهاء كل ربع ساعة')[0];
// نبني الجزء الخاص بالسر والتوقيع بس (الباقي محتاج جداول)
const sigPart = file.split('-- (٩ب)')[1].split('-- نفس الدالة، بس لازم تيجي موقعة من السيرفر')[0];
await db.exec('-- (٩ب)'+sigPart);
const secret='ab'.repeat(32);
await db.exec(`delete from private.secrets where name='proof_hmac'; insert into private.secrets(name,value) values('proof_hmac','${secret}')`);
const args=['zzqa-pay','c'.repeat(64),'TRX12345','01099990000',1797898210];
const sqlSig=(await db.query('select private.proof_sig($1,$2,$3,$4,$5) s',args)).rows[0].s;
// نفس الحساب بالـ Web Crypto زي ما الـ Worker بيعمل
const hex=b=>[...new Uint8Array(b)].map(x=>x.toString(16).padStart(2,'0')).join('');
const keyBytes=new Uint8Array(secret.match(/.{2}/g).map(h=>parseInt(h,16)));
const key=await crypto.subtle.importKey('raw',keyBytes,{name:'HMAC',hash:'SHA-256'},false,['sign']);
const msg=new TextEncoder().encode(args.join('|'));
const workerSig=hex(await crypto.subtle.sign('HMAC',key,msg));
assert.equal(workerSig, sqlSig);
console.log('Worker HMAC and private.proof_sig agree:', sqlSig.slice(0,16)+'…');
await db.close();
RUN.finish();
