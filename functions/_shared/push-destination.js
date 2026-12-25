/* The approved push destinations, as one code-only validator shared by both senders.
 *
 * THE LIST IS PINNED. APPROVED below is the approved set, in code. `PUSH_ORIGINS` is read only to
 * confirm the deployment matches it: a value that is absent, unreadable, or simply a different
 * well-formed list is `no_policy`, which fails closed. A configuration that merely parses is not
 * the policy that was approved.
 *
 * ONE STRING POLICY, TWO IMPLEMENTATIONS. The storage function carries the same rules, by the
 * owner's explicit choice, so there are two lists and two checks; they must agree, and
 * tests/destination-vectors.json is the shared set both are run against.
 *
 * WHAT "THE SAME STRING" MEANS. Both sides judge the raw endpoint text, not a parsed URL, and in
 * this order: no control characters anywhere; no '#'; the scheme prefix `https://`; the raw
 * authority, taken as the text after the scheme up to the first '/', '?' or '#'; that authority
 * must be non-empty, contain no '@' and no ':', and consist only of ASCII letters, digits, '.' and
 * '-'. Only then is it lowercased and matched. Consequences, deliberately identical on both
 * sides: a percent-encoded authority is refused (no '%' in the charset), so are Unicode and
 * lookalike characters, an explicit port of any kind including :443, userinfo, and an IP literal.
 * Nothing is normalised before it is judged.
 *
 * LENGTH. The length policy is on the endpoint as it will be stored: at least 20 and at most 600
 * Unicode code points, never UTF-16 code units. `[...s].length` counts code points, which is what
 * PostgreSQL's length() and left() count, so a string of 300 astral characters is 300 on both
 * sides rather than 600 on one.
 */

export const APPROVED = Object.freeze([
  'fcm.googleapis.com',
  'updates.push.services.mozilla.com',
  'web.push.apple.com',
  '*.push.apple.com',
  '*.notify.windows.com'
]);

export const MIN_CODE_POINTS = 20;
export const MAX_CODE_POINTS = 600;

const HOST_RE = /^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/;
const AUTHORITY_RE = /^[A-Za-z0-9.-]+$/;
/* Cc: C0, DEL, and the C1 range, which is what PostgreSQL's [[:cntrl:]] matches. */
const CONTROL_RE = /[\u0000-\u001F\u007F-\u009F]/;

const codePoints = (s) => { let n = 0; for (const _ of s) n++; return n; };

/* entries, or null when the value is not exactly the approved set. */
export function parsePolicy(raw) {
  if (typeof raw !== 'string') return null;
  const entries = raw.split(/[\s,]+/).filter(Boolean).map(e => e.toLowerCase());
  if (!entries.length) return null;
  for (const e of entries) {
    if (e.startsWith('*.')) {
      if (!HOST_RE.test(e.slice(2))) return null;
    } else if (!HOST_RE.test(e)) {
      return null;
    }
  }
  const got = [...new Set(entries)].sort().join(' ');
  const want = [...APPROVED].sort().join(' ');
  if (got !== want) return null;
  return [...APPROVED];
}

/* The one raw-string policy. `ok` is the destination part only; length is separate. */
export function endpointFacts(endpoint) {
  if (typeof endpoint !== 'string') return { ok: false, reason: 'not_string', codePoints: 0, authority: null, host: null };
  const cp = codePoints(endpoint);
  if (CONTROL_RE.test(endpoint)) return { ok: false, reason: 'control', codePoints: cp, authority: null, host: null };
  if (endpoint.includes('#')) return { ok: false, reason: 'fragment', codePoints: cp, authority: null, host: null };
  if (!/^https:\/\//i.test(endpoint)) return { ok: false, reason: 'scheme', codePoints: cp, authority: null, host: null };

  const authority = endpoint.slice(8).split(/[/?#]/)[0];
  if (authority === '') return { ok: false, reason: 'authority', codePoints: cp, authority, host: null };
  if (authority.includes('@')) return { ok: false, reason: 'userinfo', codePoints: cp, authority, host: null };
  if (authority.includes(':')) return { ok: false, reason: 'port', codePoints: cp, authority, host: null };
  if (!AUTHORITY_RE.test(authority)) return { ok: false, reason: 'charset', codePoints: cp, authority, host: null };

  const host = authority.toLowerCase();
  if (/^[0-9.]+$/.test(host)) return { ok: false, reason: 'ip', codePoints: cp, authority, host };
  if (!HOST_RE.test(host)) return { ok: false, reason: 'host', codePoints: cp, authority, host };

  return { ok: true, reason: null, codePoints: cp, authority, host };
}

/* The length policy: the value as it will be stored, counted in code points. */
export function storableVerdict(endpoint) {
  if (typeof endpoint !== 'string') return 'refused';
  const cp = codePoints(endpoint);
  if (cp < MIN_CODE_POINTS || cp > MAX_CODE_POINTS) return 'refused';
  return 'ok';
}

function hostAllowed(host, entries) {
  for (const e of entries) {
    if (e.startsWith('*.')) {
      const suffix = e.slice(2);
      if (host.length > suffix.length + 1 && host.endsWith('.' + suffix)) {
        const prefix = host.slice(0, host.length - suffix.length - 1);
        if (prefix !== '' && !prefix.includes('.')) return true;
      }
    } else if (host === e) {
      return true;
    }
  }
  return false;
}

/* 'ok' | 'no_policy': whether this deployment's configuration is the approved set. */
export function policyState(rawPolicy) {
  return parsePolicy(rawPolicy) ? 'ok' : 'no_policy';
}

/* 'allowed' | 'disallowed' | 'no_policy' */
export function destinationVerdict(endpoint, rawPolicy) {
  const entries = parsePolicy(rawPolicy);
  if (!entries) return 'no_policy';
  const f = endpointFacts(endpoint);
  if (!f.ok) return 'disallowed';
  if (storableVerdict(endpoint) !== 'ok') return 'disallowed';
  return hostAllowed(f.host, entries) ? 'allowed' : 'disallowed';
}

/* What the storage function will do with this endpoint, in the same terms: 'ok' | 'refused' |
 * 'no_policy'. This is the shape the database boundary is compared against in the tests. */
export function writeVerdict(endpoint, rawPolicy) {
  const entries = parsePolicy(rawPolicy);
  if (!entries) return 'no_policy';
  if (storableVerdict(endpoint) !== 'ok') return 'refused';
  const f = endpointFacts(endpoint);
  if (!f.ok) return 'refused';
  return hostAllowed(f.host, entries) ? 'ok' : 'refused';
}
