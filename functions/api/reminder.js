/* /api/reminder: the booking-reminder sender. Its own entry point, its own credential, no
   browser path and no fallback. If it cannot act as itself it fails closed and records nothing
   as sent.

   POST  the scheduler asks for one booking's reminder to be sent. The sender claims the work
         in the database, sends every claimed subscription in pages, settles each page, and
         reports what the database confirmed. It never sends anything the database did not
         claim, and it never reports a send the database did not confirm.
   There is no operator surface on this route: no capability question, no cross-shop view, no
   shared operator key. A shop reads its own reminder state through the database, with the owner's
   own session; nothing here answers for a shop the caller does not own.

   Credentials, all server-side environment:
     REMINDER_KEY      what the scheduler presents to trigger a send
     REMINDER_IDENTITY what this sender presents to the database; a role with execute on the
                       reminder functions and no table privileges
     VAPID_JWK         the push key

   Order matters in POST: the sender is authenticated before anything about configuration is
   said, so an unauthenticated caller learns nothing about the deployment.

   EGRESS. A subscription endpoint comes from a stored row, so it is treated as untrusted. The
   approved destination is judged here, per subscription, on the exact string that will be fetched,
   by the same shared module the order sender uses; the writer carries the same rules at the
   storage boundary. An absent or unapproved policy is not a refusal: every claimed subscription is
   settled unknown in the durable rows, nothing is fetched, and the attempt keeps its lease. This
   code sets
   redirect: 'error', so a redirect is never followed. It does not attempt to resolve the
   hostname and check the address: a check followed by a fetch is a check-then-use race, and a
   control that a DNS answer can defeat is worse than no control because it looks enforced. The
   address itself is constrained by the platform:
   Cloudflare's edge blocks outbound fetch to IP literals and to hostnames resolving to private,
   loopback, link-local, broadcast or internal ranges, for every deployed Worker, regardless of
   compatibility flags (developers.cloudflare.com/workers/runtime-apis/fetch, "Outbound fetch()
   IP protections"). A refusal that is unambiguous, 530, is recorded as `blocked`, a distinct
   outcome never counted as a delivery failure; 403 and 409 are ambiguous between the platform
   and the provider, so they stay `unknown` rather than being classified from a body we do not
   trust. */

import { destinationVerdict, parsePolicy, APPROVED } from '../_shared/push-destination.js';

/* THE POLICY THIS ROUTE ENFORCES, AND WHERE IT COMES FROM.
   The reviewed destination set is compiled in, and the PUSH_ORIGINS binding can only confirm it:
     - binding missing or blank   -> the compiled set, source 'compiled'
     - binding present and exact -> the same set, source 'binding'
     - binding present, invalid or unreadable -> fail, no claim and no provider request
   Absent and blank are one case on purpose: neither says anything about destinations, and both are
   safe. A value that is present and wrong is loud instead of silent, and it can never widen the set. */
const COMPILED_POLICY = APPROVED.join(',');
function resolvePolicy(env) {
  const raw = env ? env.PUSH_ORIGINS : undefined;
  if (raw === undefined || raw === null || String(raw).trim() === '') {
    return { ok: true, source: 'compiled', policy: COMPILED_POLICY };
  }
  return parsePolicy(raw)
    ? { ok: true, source: 'binding', policy: String(raw) }
    : { ok: false, source: 'binding', reason: 'invalid' };
}

const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SUBJECT = 'mailto:hello@readysites-eg.pages.dev';
const PAGE = 20;

const enc = new TextEncoder();
const b64uDec = s => {
  const t = String(s).replace(/-/g, '+').replace(/_/g, '/');
  const bin = atob(t + '='.repeat((4 - (t.length % 4)) % 4));
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
};
const b64uEnc = buf => {
  const b = new Uint8Array(buf);
  let s = '';
  for (let i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};
const cat = (...arrs) => {
  const n = arrs.reduce((a, x) => a + x.length, 0);
  const out = new Uint8Array(n);
  let o = 0;
  for (const a of arrs) { out.set(a, o); o += a.length; }
  return out;
};
const json = (o, status = 200) => new Response(JSON.stringify(o), {
  status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }
});

async function vapidHeader(endpoint, jwk) {
  const aud = new URL(endpoint).origin;
  const head = b64uEnc(enc.encode(JSON.stringify({ typ: 'JWT', alg: 'ES256' })));
  const body = b64uEnc(enc.encode(JSON.stringify({ aud, exp: Math.floor(Date.now() / 1000) + 6 * 3600, sub: SUBJECT })));
  const unsigned = head + '.' + body;
  const key = await crypto.subtle.importKey('jwk', { kty: 'EC', crv: 'P-256', x: jwk.x, y: jwk.y, d: jwk.d }, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, enc.encode(unsigned));
  const pubRaw = cat(new Uint8Array([4]), b64uDec(jwk.x), b64uDec(jwk.y));
  return 'vapid t=' + unsigned + '.' + b64uEnc(sig) + ', k=' + b64uEnc(pubRaw);
}

async function encryptPayload(text, p256dhB64, authB64) {
  const uaPublic = b64uDec(p256dhB64);
  const authSecret = b64uDec(authB64);
  const as = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits']);
  const asPublic = new Uint8Array(await crypto.subtle.exportKey('raw', as.publicKey));
  const uaKey = await crypto.subtle.importKey('raw', uaPublic, { name: 'ECDH', namedCurve: 'P-256' }, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: 'ECDH', public: uaKey }, as.privateKey, 256));
  const ikm = await crypto.subtle.importKey('raw', shared, 'HKDF', false, ['deriveBits']);
  const info = cat(enc.encode('WebPush: info\u0000'), uaPublic, asPublic);
  const prkBits = await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt: authSecret, info }, ikm, 256);
  const prk = await crypto.subtle.importKey('raw', new Uint8Array(prkBits), 'HKDF', false, ['deriveBits']);
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const cekBits = await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('Content-Encoding: aes128gcm\u0000') }, prk, 128);
  const nonceBits = await crypto.subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info: enc.encode('Content-Encoding: nonce\u0000') }, prk, 96);
  const cek = await crypto.subtle.importKey('raw', new Uint8Array(cekBits), 'AES-GCM', false, ['encrypt']);
  const plain = cat(enc.encode(text), new Uint8Array([2]));
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: new Uint8Array(nonceBits), tagLength: 128 }, cek, plain));
  const rs = new Uint8Array(4);
  new DataView(rs.buffer).setUint32(0, 4096);
  return cat(salt, rs, new Uint8Array([asPublic.length]), asPublic, ct);
}

const senderAuthorized = (request, env) => {
  const key = String(request.headers.get('X-Reminder-Key') || '');
  return !!(env && env.REMINDER_KEY && key && key === env.REMINDER_KEY);
};
export async function onRequestPost({ request, env }) {
  /* authentication first: an unauthenticated caller learns nothing about configuration */
  if (!senderAuthorized(request, env)) return json({ ok: false, error: 'auth' }, 401);
  if (!(env && env.REMINDER_KEY && env.REMINDER_IDENTITY && env.VAPID_JWK)) {
    return json({ ok: false, error: 'not_configured' }, 503);
  }

  /* an invalid or unreadable binding is a hard failure: nothing is claimed, nothing is fetched and
     nothing is reported as sent. It never falls back to the compiled set. */
  const pol = resolvePolicy(env);
  if (!pol.ok) return json({ ok: false, error: 'bad_policy', policy_source: pol.source }, 500);

  let body;
  try { body = await request.json(); } catch (e) { return json({ ok: false, error: 'bad_body' }, 400); }
  /* the caller names a booking and nothing else: no attempt, no endpoint, no page size */
  if (!body || body.kind !== 'booking_reminder') return json({ ok: false, error: 'invalid' }, 400);
  const id = Number(body.id);
  if (!id) return json({ ok: false, error: 'invalid' }, 400);

  const rpc = async (fn, args) => fetch(SB_URL + '/rest/v1/rpc/' + fn, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + env.REMINDER_IDENTITY },
    body: JSON.stringify(args)
  });

  let jwk;
  try { jwk = JSON.parse(env.VAPID_JWK); } catch (e) { return json({ ok: false, error: 'bad_key' }, 500); }

  /* claim: the database validates, expires, decides and writes the pending rows itself */
  let claim;
  try {
    const t = await rpc('booking_reminder_claim', { p_booking_id: id });
    if (!t.ok) return json({ ok: false, error: 'claim' }, 502);
    claim = await t.json();
  } catch (e) {
    return json({ ok: false, error: 'claim' }, 502);
  }
  if (!claim || claim.ok !== true) return json({ ok: false, error: (claim && claim.error) || 'claim' }, 400);
  if (claim.claimed !== true) {
    return json({ ok: true, claimed: false, attempt: claim.attempt || null, reason: claim.reason || null,
                  summary: claim.summary || null, sent: 0, failed: 0, unknown: 0, blocked: 0,
                  disallowed: 0, withdrawn: 0, reported: false, policy_source: pol.source });
  }

  const targets = Array.isArray(claim.targets) ? claim.targets : [];
  const attemptNo = Number(claim.attempt);
  /* the claim reserves a set and hands back the subset it could resolve at its own read.
     Those are two different numbers and they are reported as two different numbers. */
  const reservedCount = Number(claim.claimed_count) || targets.length;
  const withdrawnCount = Number(claim.withdrawn) || 0;
  /* settled by the sender after the claim: a row that no longer resolves, and a row the resolution
     could not read at all. They are different facts and are reported as different numbers. */
  let withdrawnNow = 0, unverified = 0;
  if (!attemptNo) return json({ ok: false, error: 'claim' }, 502);

  /* every reserved endpoint was withdrawn before anything could be sent: the database has already
     settled those rows durably, so there is nothing to fetch, nothing to report, and no reason to
     fail. It is not a sent result either. */
  if (!targets.length) {
    if (!withdrawnCount) return json({ ok: false, error: 'claim' }, 502);
    const summary = await readSummary();
    return json({
      ok: true, claimed: true, attempt: attemptNo,
      reserved_count: reservedCount, resolved_targets: 0, withdrawn: withdrawnCount,
      claimed_count: reservedCount,
      pages: 0, sent: 0, failed: 0, unknown: 0, blocked: 0, disallowed: 0,
      applied: 0, reported: true, settlement: 'applied', expired: false, expiry_confirmed: null,
      unreached: 0, summary: summary || 'unknown', policy_source: pol.source
    });
  }

  const payload = JSON.stringify(claim.payload || {});
  /* the lease: the claim returns the instant past which this attempt must not be worked.
     Fail closed: a missing or unreadable deadline means no work is started at all. */
  const deadline = Date.parse(claim.expires_at);
  const leaseKnown = Number.isFinite(deadline);
  const pastLease = () => !leaseKnown || Date.now() >= deadline;
  let expiryConfirmed = false;
  const settleExpiry = async () => {
    expiryConfirmed = false;
    try {
      const r = await rpc('booking_reminder_expire_attempt', { p_booking_id: id, p_attempt: attemptNo });
      if (!r.ok) return;
      const v = await r.json();
      expiryConfirmed = Number.isFinite(Number(v));
    } catch (e) {
      expiryConfirmed = false;
    }
  };
  /* hoisted on purpose: the all-withdrawn path returns before the rest of the setup runs */
  async function readSummary() {
    try {
      const sr = await rpc('booking_reminder_summary', { p_booking_id: id });
      if (sr.ok) { const sv = await sr.json(); return typeof sv === 'string' ? sv : null; }
    } catch (e) { /* an unreadable summary is reported as unknown below */ }
    return null;
  }

  /* one page of judged results, persisted, with the database's answer rather than an assumption */
  const reportPage = async (results) => {
    try {
      const rr = await rpc('booking_reminder_report', { p_booking_id: id, p_attempt: attemptNo, p_results: results });
      if (!rr.ok) return { applied: 0, ok: false, expired: false };
      const rb = await rr.json();
      if (!rb || rb.ok !== true || rb.stale === true) return { applied: 0, ok: false, expired: false };
      const n = Number(rb.applied) || 0;
      return { applied: n, ok: n === results.length, expired: rb.expired === true };
    } catch (e) {
      return { applied: 0, ok: false, expired: false };
    }
  };

  /* an absent or unapproved policy settles every named subscription unknown in the durable rows,
     in pages, and never touches the lease: this is not a refusal and not an expiry */
  const settleUnknown = async (list) => {
    let appliedUnknown = 0, complete = true;
    for (let i = 0; i < list.length; i += PAGE) {
      const page = list.slice(i, i + PAGE);
      const results = page.map(s => ({ sub_id: s.id, endpoint: s.endpoint, result: 'unreadable' }));
      try {
        const rr = await rpc('booking_reminder_report', { p_booking_id: id, p_attempt: attemptNo, p_results: results });
        if (!rr.ok) { complete = false; continue; }
        const rb = await rr.json();
        if (!rb || rb.ok !== true || rb.stale === true || rb.expired === true) { complete = false; continue; }
        const n = Number(rb.applied) || 0;
        appliedUnknown += n;
        if (n !== page.length) complete = false;
      } catch (e) {
        complete = false;
      }
    }
    return { applied: appliedUnknown, complete: complete && appliedUnknown === list.length };
  };

  /* the claim settles a reserved subscription that is no longer resolvable at the claim-time read as
     withdrawn; it is not attempted here and it is counted, not dropped */
  let sent = 0, failed = 0, unknown = 0, blocked = 0, disallowed = 0, reached = 0, leaseExpired = false;
  /* every claimed subscription is processed and settled, page by page, even if an earlier
     page fails; the claimed set never grows or shrinks during the attempt */
  let reported = true, pages = 0, applied = 0;

  for (let i = 0; i < targets.length; i += PAGE) {
    if (pastLease()) { leaseExpired = true; await settleExpiry(); break; }
    const page = targets.slice(i, i + PAGE);
    const results = [];
    let stop = false;
    let policyLost = false;
    for (const s of page) {
      /* checked before every subscription, not once per page */
      if (pastLease()) { leaseExpired = true; stop = true; break; }

      /* THE ROW, NOT THE STRING. Resolve the claimed row id through the narrow server-only path,
         immediately before the request, and use only what comes back. Never an endpoint captured
         earlier, never a replacement row. A row that is missing, inactive or attached to another
         shop is withdrawn with no request; a resolution that cannot be read is unverified, which is
         a different fact and a different durable status. */
      let rv = null, rerr = false;
      try {
        const rr = await rpc('push_sub_resolve', { p_booking_id: id, p_attempt: attemptNo, p_sub_id: s.id, p_slug: s.slug });
        if (!rr || !rr.ok) rerr = true; else rv = await rr.json();
      } catch (e) { rerr = true; }
      if (rerr) { unverified++; results.push({ sub_id: s.id, endpoint: s.endpoint, result: 'unverified' }); continue; }
      if (!rv || !rv.ok) {
        /* a destination the rule refuses is a different fact from a row that is gone: one says the
           subscription is there and unusable, the other says it is not there. They settle apart. */
        const why = rv && typeof rv.reason === 'string' ? rv.reason : '';
        if (why === 'invalid') { disallowed++; results.push({ sub_id: s.id, endpoint: s.endpoint, result: 'disallowed' }); continue; }
        /* withdrawn means the row is gone, inactive or in another shop, and only those three. An
           unrecognised or missing reason is not evidence that the subscription is gone: it settles
           unverified, which is a different durable state and a different fact. */
        if (why === 'missing' || why === 'inactive' || why === 'wrong_shop') {
          withdrawnNow++; results.push({ sub_id: s.id, endpoint: s.endpoint, result: 'withdrawn' }); continue;
        }
        unverified++; results.push({ sub_id: s.id, endpoint: s.endpoint, result: 'unverified' }); continue;
      }
      /* FAIL CLOSED ON IDENTITY. A success that does not name the exact row we asked about is not a
         success: without the confirmed id there is nothing to settle against, and it is compared as
         a string because a bigint past 2^53 does not survive a float64 round trip. */
      if (rv.sub_id === undefined || rv.sub_id === null || String(rv.sub_id) !== String(s.id)) {
        unverified++; results.push({ sub_id: s.id, endpoint: s.endpoint, result: 'unverified' }); continue;
      }
      const dest = rv.endpoint, p256 = rv.p256dh, aut = rv.auth;

      /* the approved destination, judged on the exact string that will be fetched, by the same
         shared module the order sender uses */
      const verdict = destinationVerdict(dest, pol.policy);
      if (verdict !== 'allowed') {
        if (verdict === 'disallowed') {
          disallowed++; results.push({ sub_id: s.id, endpoint: dest, result: 'disallowed' });
          continue;
        }
        /* the policy went absent mid-attempt: nothing more is fetched and the lease is not
           touched. The remaining claimed subscriptions are settled unknown below. */
        policyLost = true;
        break;
      }

      /* signing and encryption take time, so the lease is checked again after them, at the fetch
         boundary, and it refuses rather than clamping */
      let auth, data;
      try {
        auth = await vapidHeader(dest, jwk);
        data = await encryptPayload(payload, p256, aut);
      } catch (e) {
        unknown++; results.push({ sub_id: s.id, endpoint: dest, result: 'unreadable' });
        continue;
      }

      const left = deadline - Date.now();
      if (!leaseKnown || left <= 0) { leaseExpired = true; stop = true; break; }

      const budget = Math.min(5000, left);

      const ctrl = new AbortController();
      const timer = setTimeout(() => ctrl.abort(), budget);
      try {
        const res = await fetch(dest, {
          method: 'POST',
          headers: { Authorization: auth, 'Content-Encoding': 'aes128gcm', 'Content-Type': 'application/octet-stream', TTL: '86400', Urgency: 'high' },
          body: data,
          redirect: 'error',
          signal: ctrl.signal
        });
        if (res.ok || res.status === 201) {
          sent++; results.push({ sub_id: s.id, endpoint: dest, result: 'accepted', status: res.status });
        } else if (res.status === 530) {
          /* the platform refused the destination itself: a refusal, not a delivery failure */
          blocked++; results.push({ sub_id: s.id, endpoint: dest, result: 'blocked', status: res.status });
        } else if (res.status === 403 || res.status === 409) {
          /* ambiguous: a platform refusal and a provider refusal look identical here, and the body
             is not a source we trust. Ambiguous stays unknown. */
          unknown++; results.push({ sub_id: s.id, endpoint: dest, result: 'unreadable', status: res.status });
        } else {
          failed++; results.push({ sub_id: s.id, endpoint: dest, result: 'refused', status: res.status });
        }
      } catch (e) {
        unknown++; results.push({ sub_id: s.id, endpoint: dest, result: 'unreadable' });
      } finally {
        clearTimeout(timer);
      }
    }
    if (policyLost) {
      /* settle what this page already judged, then the rest of the claimed set, all as unknown */
      if (results.length) {
        const pr = await reportPage(results);
        applied += pr.applied;
        if (!pr.ok) reported = false;
      }
      const rest = targets.slice(i + results.length);
      const st = await settleUnknown(rest);
      unknown += rest.length;
      applied += st.applied;
      if (!st.complete) reported = false;
      break;
    }
    if (stop) { await settleExpiry(); break; }
    pages++;
    reached += page.length;
    const pr = await reportPage(results);
    applied += pr.applied;
    if (pr.expired) {
      /* the attempt's lease is gone: this page cannot be settled, and the rest is not worked */
      reported = false; leaseExpired = true; await settleExpiry(); break;
    }
    if (!pr.ok) reported = false;
  }

  /* a lease that ran out means this attempt was not settled in full: never reported as confirmed */
  if (leaseExpired) reported = false;

  /* the booking's state is read back from the durable rows, never inferred from this response */
  let summary = null;
  try {
    const sr = await rpc('booking_reminder_summary', { p_booking_id: id });
    if (sr.ok) {
      const sv = await sr.json();
      summary = typeof sv === 'string' ? sv : null;
    }
  } catch (e) {
    summary = null;
  }

  /* every claimed subscription the sender never reached is unknown, not dropped, but only once the
     database has confirmed the expiration: an unconfirmed expiry is not an expiry */
  const unreached = targets.length - reached;
  if (leaseExpired && expiryConfirmed) unknown += unreached;

  return json({
    ok: true, claimed: true, attempt: attemptNo,
    reserved_count: reservedCount, resolved_targets: targets.length,
    withdrawn: withdrawnCount + withdrawnNow,
    unverified,
    /* kept for the callers that already read it: the number of recipients this attempt was asked
       to settle, which is the reserved total, not the resolved subset */
    claimed_count: reservedCount,
    pages, sent, failed, unknown, blocked, disallowed, applied, reported,
    settlement: reported ? 'applied' : (applied > 0 ? 'partial' : 'failed'),
    expired: leaseExpired, expiry_confirmed: leaseExpired ? expiryConfirmed : null,
    unreached: leaseExpired ? unreached : 0,
    summary: reported ? (summary || 'unknown') : 'unknown',
    policy_source: pol.source
  });
}
