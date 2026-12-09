/* يولّد زوج مفاتيح Web Push (P-256) مرة واحدة للمشروع:
   node scripts/gen-vapid.mjs
   المفتاح العام يتحط في dashboard.html (VAPID_PUBLIC) والخاص في متغير بيئة
   على Cloudflare Pages باسم VAPID_JWK — الخاص مبيتحطش في الريبو أبدًا. */
import crypto from 'crypto';
const { publicKey, privateKey } = crypto.generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const pub = publicKey.export({ format: 'jwk' });
const priv = privateKey.export({ format: 'jwk' });
const raw = Buffer.concat([Buffer.from([4]), Buffer.from(pub.x, 'base64url'), Buffer.from(pub.y, 'base64url')]);
console.log('VAPID_PUBLIC=' + raw.toString('base64url'));
console.log('VAPID_JWK=' + JSON.stringify({ kty: 'EC', crv: 'P-256', x: pub.x, y: pub.y, d: priv.d }));
