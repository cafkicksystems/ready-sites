/* يثبت إن تشفير الإشعار مطابق للمعيار: بنولّد اشتراك وهمي بمفتاح المتصفح، بنشفّر بنفس دالة
   الدالة المنشورة، وبعدين بنفك التشفير بالمفتاح الخاص بجهاز المستخدم ونقارن النص.
   node scripts/test-push-crypto.mjs */
import crypto from 'crypto';
import { encryptPayload } from '../functions/api/push-notify.js';

const b64u = b => Buffer.from(b).toString('base64url');
const fromB64u = s => Buffer.from(s, 'base64url');

// جهاز "المستخدم": زوج مفاتيح P-256 + سر المصادقة
const ua = crypto.generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const uaPub = ua.publicKey.export({ format: 'jwk' });
const uaRaw = Buffer.concat([Buffer.from([4]), fromB64u(uaPub.x), fromB64u(uaPub.y)]);
const authSecret = crypto.randomBytes(16);

const text = JSON.stringify({ title: 'طلب جديد', body: 'طلب جديد #ABC123', url: '/dashboard?site=shop-1' });
const body = await encryptPayload(text, b64u(uaRaw), b64u(authSecret));

// فك التشفير زي ما المتصفح بيعمل
const salt = body.subarray(0, 16);
const idlen = body[20];
const asPublic = body.subarray(21, 21 + idlen);
const ct = body.subarray(21 + idlen);
const ecdh = crypto.createECDH('prime256v1');
ecdh.setPrivateKey(fromB64u(ua.privateKey.export({ format: 'jwk' }).d));
const shared = ecdh.computeSecret(asPublic);
const hkdf = (ikm, saltB, info, len) => Buffer.from(crypto.hkdfSync('sha256', ikm, saltB, info, len));
const prk = hkdf(shared, authSecret, Buffer.concat([Buffer.from('WebPush: info\u0000'), uaRaw, asPublic]), 32);
const cek = hkdf(prk, salt, Buffer.from('Content-Encoding: aes128gcm\u0000'), 16);
const nonce = hkdf(prk, salt, Buffer.from('Content-Encoding: nonce\u0000'), 12);
const decipher = crypto.createDecipheriv('aes-128-gcm', cek, nonce);
decipher.setAuthTag(ct.subarray(ct.length - 16));
const plain = Buffer.concat([decipher.update(ct.subarray(0, ct.length - 16)), decipher.final()]);
const out = plain.subarray(0, plain.length - 1).toString('utf8');
console.log(out === text ? 'PASS: the shipped encryption decrypts back to the exact payload' : 'FAIL: mismatch');
console.log('plaintext bytes:', plain.length, 'ciphertext bytes:', ct.length);
