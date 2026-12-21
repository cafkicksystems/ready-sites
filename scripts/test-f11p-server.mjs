/* Static checks on the F-11P proposed bodies. These prove what the FILE declares — not that
   PostgreSQL accepts it and not that a live server enforces it. Each assertion has a stable
   code, and a fixture removes each protection to prove the assertion bites. */
import { readFileSync } from 'node:fs';
import { join } from 'node:path';

export function checkF11pServer(root = process.cwd(), srcOverride = null, uiOverride = null) {
  const file = join(root, 'db/proposed/f11p-owner-hours.sql');
  const src = srcOverride === null ? readFileSync(file, 'utf8') : srcOverride;
  /* strip both comment styles before asserting: a block comment that names the thing it is
     explaining must not satisfy, or fail, an assertion about the code */
  const ui = uiOverride || {
    dashboard: readFileSync(join(root, 'dashboard.html'), 'utf8'),
    site: readFileSync(join(root, 'site.html'), 'utf8'),
  };
  const dashboard = ui.dashboard, site = ui.site;
  const code = src.replace(/\/\*[\s\S]*?\*\//g, '').split('\n').map(l => l.replace(/--.*$/, '')).join('\n');

  /* split the file into the four function bodies */
  const bodies = {};
  const parts = code.split(/CREATE OR REPLACE FUNCTION\s+public\./i);
  for (let i = 1; i < parts.length; i++) {
    const name = (parts[i].match(/^([a-z_]+)/i) || [])[1] || 'unknown';
    bodies[name.toLowerCase()] = parts[i];
  }
  const ok = [];
  const fail = [];
  const pass = (id, msg) => ok.push(`${id} · ${msg}`);
  const bad = (id, msg) => fail.push(`${id} · ${msg}`);
  const need = (id, body, needles, msg) => {
    if (!body) return bad(id, 'function body not found');
    const missing = needles.filter(n => !body.includes(n));
    missing.length ? bad(id, `missing ${missing.join(' | ')}`) : pass(id, msg);
  };

  const helper = bodies['shop_hours_for'];
  const booking = bodies['booking_create_multi_ungated'];
  const studio = bodies['site_request_create'];
  const resched = bodies['booking_reschedule'];

  // 1 · the helper is the single source of the day's hours
  need('helper-single-source', helper, ["hours_struct", "'owner'", "'none'"],
    'helper reads the owner hours column and answers owner/none only');

  // 2 · booking takes its window from the helper, not from booking defaults
  need('booking-hours-source', booking, ['v_h := public.shop_hours_for(p_slug, p_date)', "v_open := (v_h->>'open')::time"],
    'booking window comes from the owner hours helper');
  if (booking && /v_open := \(v_set->>'open'\)/.test(booking)) bad('booking-hours-source', 'booking still derives the window from v_set');
  else pass('booking-no-vset-window', 'booking no longer derives the window from booking defaults');

  // 3 · the two hours rejections, with their own codes
  need('booking-rejects-hours-unset', booking, ["'error','hours_unset'"], 'booking rejects a day with no saved hours');
  need('booking-rejects-closed-hours', booking, ["(v_h->>'closed')"], 'booking rejects a day the owner marked closed');

  // 4 · no silent duration default anywhere in the file
  const defaultRe = /coalesce\(\s*(p|pr)\.dur_min\s*,\s*\d+\s*\)/;
  defaultRe.test(code) ? bad('no-duration-default', 'a duration default survives in the file')
                       : pass('no-duration-default', 'no coalesce(dur_min, N) anywhere: a missing duration is never invented');

  // 5 · duration rejections, both paths, with the range stated
  need('booking-rejects-duration-unset', booking, ["'error','duration_unset'"], 'booking rejects a service with no saved duration');
  need('booking-rejects-duration-range', booking, ["'error','duration_range'", '1440'], 'booking rejects a duration outside the save range');
  need('studio-rejects-duration-unset', studio, ["'error', 'duration_unset'"], 'studio rejects a service with no saved duration');
  need('studio-rejects-duration-range', studio, ["'error', 'duration_range'", '1440'], 'studio rejects a duration outside the save range');

  // 6 · studio gained the hours check it never had
  need('studio-hours-checks', studio, ['v_h := public.shop_hours_for(s.slug, p_date)', "'error', 'hours_unset'"],
    'studio checks the owner hours for a dated booking request');

  // 7 · reschedule validates the new slot against the same source
  need('reschedule-hours-source', resched, ['v_h := public.shop_hours_for(p_slug, p_date)', "v_open := (v_h->>'open')::time", "'error','hours_unset'"],
    'reschedule validates the new slot against the owner hours');

  // 8 · and touches no existing booking beyond the move itself
  if (!resched) bad('reschedule-existing-untouched', 'function body not found');
  else {
    const updates = (resched.match(/update\s+bookings/gi) || []).length;
    const deletes = (resched.match(/delete\s+from\s+bookings/gi) || []).length;
    const durWrite = /update\s+bookings[\s\S]*?set[\s\S]*?dur_min/i.test(resched);
    if (updates !== 1) bad('reschedule-existing-untouched', `expected exactly one update on bookings, found ${updates}`);
    else if (deletes) bad('reschedule-existing-untouched', 'reschedule deletes bookings');
    else if (durWrite) bad('reschedule-existing-untouched', 'reschedule rewrites an existing duration');
    else pass('reschedule-existing-untouched', 'one update on bookings, no delete, no duration rewrite');
  }

  // 8b · the closed decision is made once, in the helper
  const vetoIdx = helper ? helper.indexOf("s.booking->'closed_days'") : -1;
  const rowIdx = helper ? helper.indexOf("jsonb_array_elements(coalesce(s.hours_struct") : -1;
  vetoIdx > -1 && rowIdx > -1 && vetoIdx < rowIdx
    ? pass('helper-carries-veto', 'the helper answers closed from the legacy closed_days list before it reads the saved day record')
    : bad('helper-carries-veto', 'the helper does not decide the legacy closed signal before the saved day record');
  /v_set->'closed_days'/.test((booking || '') + (resched || ''))
    ? bad('closed-from-helper-only', 'a body still reads closed_days itself instead of taking the helper answer')
    : pass('closed-from-helper-only', 'both bodies take the closed answer from the helper, so every consumer agrees by construction');

  // 8b1 · a legacy-closed day reopens only through the explicit call
  const reopen = bodies['shop_hours_reopen'];
  const reopenFn = !!reopen && reopen.includes('<> all (p_days)')
    && !/jsonb_build_object\('closed_days',\s*(to_jsonb\(p_days\)|v_keep\s*\|\|)/.test(reopen);
  const patchHasClosed = /const patch=\{[^}]*closed_days/.test(dashboard);
  const reopenCall = /SB\.hoursReopen\(SLUG,reopened\)/.test(dashboard) && /const reopened=legacyClosedDays\(\)\.filter/.test(dashboard);
  reopenFn && !patchHasClosed && reopenCall
    ? pass('reopen-explicit-only', 'only the reopen function removes a legacy closed day, and only for the days the owner opened in that save')
    : bad('reopen-explicit-only', `reopen path incomplete (function:${reopenFn} patch clean:${!patchHasClosed} call:${reopenCall})`);

  // 8b2 · an unrelated save cannot reopen a legacy-closed day (model of booking_settings_save)
  const patchKeys = ((dashboard.match(/const patch=\{([^}]*)\}/) || [,''])[1])
    .split(',').map(x => x.split(':')[0].trim()).filter(Boolean);
  const save = (booking, patch) => Object.assign({}, booking, patch);
  const before = { closed_days: [1, 3], step: 30 };
  const unrelated = {}; patchKeys.forEach(k => { unrelated[k] = 'x'; });
  const keptArr = save(before, unrelated).closed_days;
  const kept = Array.isArray(keptArr) && keptArr.join(',') === '1,3';
  const controlCleared = save(before, { closed_days: [] }).closed_days.length === 0;
  const helperModel = (legacy, row) => (legacy.indexOf(1) >= 0 ? { closed: true } : row);
  const modelClosed = helperModel([1], { closed: false }).closed === true;
  kept && controlCleared && modelClosed
    ? pass('unrelated-save-keeps-closed', 'a save touching only unrelated fields leaves closed_days untouched under the merge, the same save sending closed_days would clear it, and the helper model answers closed while the legacy list holds the day')
    : bad('unrelated-save-keeps-closed', `merge model failed (kept:${kept} control:${controlCleared} helper:${modelClosed})`);

  // 8b2b · the storefront closed answer unions both signals
  const union = /const _legacy=\(s\.closed_days\|\|\[\]\)/.test(site) && /const _struct=\(shop && shop\.hours_owner_set/.test(site)
    && /s\.closed_days=\[\.\.\.new Set\(\[\.\.\._legacy,\.\.\._struct\]\)\]/.test(site);
  union ? pass('picker-unions-both-signals', 'the storefront closed answer unions the saved owner days with the legacy booking list, so it never offers a slot the server would reject as closed')
        : bad('picker-unions-both-signals', 'the storefront derives its closed days from one signal only');

  const dayClosed = /if\(bkClosedDay\(bDate\|\|todayISO\(\),s\)\)\{ s\.dayClosed=true; s\.open=null; s\.close=null; \}/.test(site);
  dayClosed ? pass('picker-closed-day-shows-nothing', 'a closed day also clears the sheet window, so the picker offers no slot on it rather than only disabling the day button')
            : bad('picker-closed-day-shows-nothing', 'a closed day still carries its saved window into the slot list');

  const revert = /catch\(e\)\{\s*\/\* F-11P:[\s\S]{0,200}?paintSlotBookings\(\);\s*\}catch\(e2\)\{\}/.test(dashboard);
  revert ? pass('failed-save-reverts', 'a failed schedule save repaints the strip from the saved state, so the owner never sees an unsaved day as open')
         : bad('failed-save-reverts', 'a failed schedule save leaves the owner\'s unsaved edit on screen');

  // 8b3 · the picker walks the grid, so the last start is a grid point
  const loop = /for\(let m=open; m\+dur<=close; m\+=stepN\)/.test(site);
  const lastStart = (open, close, step, dur) => { let last = null; for (let m = open; m + dur <= close; m += step) last = m; return last; };
  loop && lastStart(600, 1200, 30, 45) === 1140 && lastStart(600, 1200, 30, 30) === 1170
    ? pass('picker-grid-loop', 'the picker walks the grid (start + duration <= close, one step at a time): a 45-minute service on a 30-minute grid from 10:00 to 20:00 offers 19:00 as its last start, never 19:15')
    : bad('picker-grid-loop', `grid loop missing or arithmetic wrong (loop:${loop} last45:${lastStart(600, 1200, 30, 45)})`);

  // 8b2 · the file is one transaction
  const begins = (code.match(/^\s*begin\s*;/gim) || []).length;
  const commits = (code.match(/^\s*commit\s*;/gim) || []).length;
  begins === 1 && commits === 1
    ? pass('single-transaction', 'one begin and one commit around the whole file')
    : bad('single-transaction', `expected one begin/commit, found ${begins}/${commits}`);

  // 8b3 · the shop lookup is deterministic
  /order by \(slug = p_slug\) desc, slug/.test(helper || '')
    ? pass('deterministic-lookup', 'the shop lookup orders by exact slug match then slug, so no unordered limit 1')
    : bad('deterministic-lookup', 'the shop lookup has no stable ordering');

  // 8c · no time-of-day arithmetic around midnight
  const wrapBooking = /v_end\s*>\s*v_close/.test(booking || '');
  const wrapResched = /v_end\s*>\s*v_close/.test(resched || '');
  const wrapStudio = /\+\s*\(v_dur[\s\S]{0,40}\)::interval\)\s*>\s*\(v_h->>'close'\)::time/.test(studio || '');
  if (wrapBooking || wrapResched || wrapStudio)
    bad('no-time-wrap', `a duration is still added to a time of day (booking:${wrapBooking} reschedule:${wrapResched} studio:${wrapStudio})`);
  else pass('no-time-wrap', 'every duration is added on a timestamp, so nothing wraps at midnight');

  // 8d · reschedule validates the service's current saved duration and fits the longer one
  need('reschedule-service-duration', resched,
    ['from products', 'v_dur_cur', 'greatest(v_dur_stored, v_dur_cur)'],
    'reschedule checks the service\u2019s current duration and fits the longer of the two');

  // 8e · studio: a booking request must carry a time and resolve to a real service
  need('studio-requires-when', studio, ["'error', 'when_required'"], 'studio rejects a booking request with no day or time');
  need('studio-requires-service', studio, ["'error', 'service'"], 'studio rejects a booking request whose service does not resolve');
  need('studio-service-by-id', studio, ["pr.id::text = nullif(trim(coalesce(p_service,'')),'')"],
    'studio resolves the service by id, matching what the widget sends');

  // 8f · every dollar-quoted body is closed with a statement delimiter
  const delims = [...src.matchAll(/end\s+\$function\$\s*(;?)/g)];
  const unterminated = delims.filter(m => m[1] !== ';').length;
  if (!delims.length) bad('statement-delimiters', 'no end $function$ found');
  else if (unterminated) bad('statement-delimiters', `${unterminated} of ${delims.length} bodies end without a semicolon`);
  else pass('statement-delimiters', `all ${delims.length} function bodies end with a semicolon`);

  // 8g · no timestamp-plus-time arithmetic: that operator does not exist
  const tsPlus = (src.match(/::timestamp\s*\+/g) || []).length;
  tsPlus ? bad('no-timestamp-plus-time', `${tsPlus} place(s) add a time to a timestamp, which PostgreSQL does not define`)
         : pass('no-timestamp-plus-time', 'no timestamp + time expression: date + time is used, which is defined');

  // 8h · reschedule validates every service on the booking, not only the first
  need('reschedule-multi-service', resched,
    ['v_items', 'jsonb_array_elements(v_items)', 'left join products', 'coalesce(sum(pr.dur_min),0)'],
    'reschedule reads every service on the booking and sums their current durations');

  // 9 · grants: only the two new functions carry them; replaced functions keep their ACL
  const grants = code.split('\n').filter(l => /^\s*(grant|revoke)\b/i.test(l));
  const newFnGrants = grants.filter(l => /shop_hours_for|shop_hours_reopen/.test(l)).length;
  grants.length === newFnGrants
    ? pass('grants-untouched', `only the two new functions carry grants (${newFnGrants} statements); replaced bodies keep their ACL`)
    : bad('grants-untouched', 'the file grants or revokes on a replaced function');

  return { ok, fail };
}

const fixtures = [
  { name: 'booking window back on booking defaults', expect: 'booking-hours-source',
    mutate: s => s.replace("v_open := (v_h->>'open')::time; v_close := (v_h->>'close')::time;", "v_open := (v_set->>'open')::time; v_close := (v_set->>'close')::time;") },
  { name: 'hours_unset rejection removed from booking', expect: 'booking-rejects-hours-unset',
    mutate: s => s.replace("'ok',false,'error','hours_unset'", "'ok',false,'error','hours'") },
  { name: 'silent duration default restored', expect: 'no-duration-default',
    mutate: s => s.replace("coalesce(sum(p.dur_min),0)", "coalesce(sum(greatest(coalesce(p.dur_min,30),5)),0)") },
  { name: 'duration range rejection removed', expect: 'booking-rejects-duration-range',
    mutate: s => s.replace("'ok',false,'error','duration_range','min',5,'max',1440", "'ok',false,'error','duration'") },
  { name: 'reschedule stops checking the owner hours', expect: 'reschedule-hours-source',
    mutate: s => {
      const at = s.indexOf('FUNCTION public.booking_reschedule');
      if (at < 0) return s;
      const head = s.slice(0, at);
      const tail = s.slice(at).replace("v_h := public.shop_hours_for(p_slug, p_date);", "v_h := jsonb_build_object('source','owner','open','00:00','close','23:59');");
      return head + tail;
    } },
  { name: 'reschedule rewrites an existing duration', expect: 'reschedule-existing-untouched',
    mutate: s => s.replace("update bookings set b_date = p_date, b_time", "update bookings set dur_min = 30, b_date = p_date, b_time") },
  { name: 'the helper stops deciding the legacy closed signal', expect: 'helper-carries-veto',
    mutate: s => {
      const at = s.indexOf("if jsonb_typeof(coalesce(s.booking->'closed_days','[]'::jsonb)) = 'array'");
      if (at < 0) return s;
      const end = s.indexOf('end if;', at) + 'end if;'.length;
      return s.slice(0, at) + '/* veto removed by fixture */' + s.slice(end);
    } },
  { name: 'a body reads closed_days again', expect: 'closed-from-helper-only',
    mutate: s => s.replace("v_h := public.shop_hours_for(p_slug, p_date);",
      "if (v_set->'closed_days') @> to_jsonb(1) then return jsonb_build_object('ok',false,'error','closed'); end if;\n  v_h := public.shop_hours_for(p_slug, p_date);") },
  { name: 'the reopen function starts adding days', expect: 'reopen-explicit-only',
    mutate: s => s.replace("and (x #>> '{}')::int <> all (p_days)", "and (x #>> '{}')::int = any (p_days)") },
  { name: 'the file loses its commit', expect: 'single-transaction',
    mutate: s => s.replace(/\ncommit;\s*$/, '\n') },
  { name: 'unordered limit 1 returns', expect: 'deterministic-lookup',
    mutate: s => s.replace("order by (slug = p_slug) desc, slug", "order by 1") },
  { name: 'booking end check back on time-of-day arithmetic', expect: 'no-time-wrap',
    mutate: s => s.replace("  if v_end_ts > v_close_ts then return jsonb_build_object('ok',false,'error','hours'); end if;",
      "  if v_end > v_close then return jsonb_build_object('ok',false,'error','hours'); end if;") },
  { name: 'reschedule fits the stored duration only', expect: 'reschedule-service-duration',
    mutate: s => s.replace("v_fit := greatest(v_dur_stored, v_dur_cur);", "v_fit := v_dur_stored;") },
  { name: 'studio stops requiring a day and time', expect: 'studio-requires-when',
    mutate: s => s.replace("'ok', false, 'error', 'when_required'", "'ok', false, 'error', 'invalid'") },
  { name: 'studio stops resolving the service', expect: 'studio-requires-service',
    mutate: s => s.replace("      return jsonb_build_object('ok', false, 'error', 'service');", "      v_dur := 30;") },
  { name: 'a function body loses its semicolon', expect: 'statement-delimiters',
    mutate: s => {
      const at = s.indexOf("  return jsonb_build_object('ok', true, 'kind', v_kind, 'shop', s.slug);");
      if (at < 0) return s;
      const cut = s.indexOf('end $function$\n;', at);
      if (cut < 0) return s;
      return s.slice(0, cut) + 'end $function$\n' + s.slice(cut + 'end $function$\n;'.length);
    } },
  { name: 'timestamp-plus-time arithmetic reintroduced', expect: 'no-timestamp-plus-time',
    mutate: s => s.replace('v_start_ts := (p_date + v_t);', 'v_start_ts := p_date::timestamp + v_t;') },
  { name: 'reschedule back to the first service only', expect: 'reschedule-multi-service',
    mutate: s => {
      const at = s.indexOf('jsonb_array_elements(v_items)');
      if (at < 0) return s;
      return s.replace('jsonb_array_elements(v_items)', 'jsonb_array_elements(coalesce(v_items, to_jsonb(v_pid)))');
    } },
];

/* UI fixtures: the client-side half of the same rules */
const uiFixtures = [
  { name: 'the general save carries closed_days again', expect: 'reopen-explicit-only',
    mutate: ui => ({ dashboard: ui.dashboard.replace('staff:staff,breaks:breaks', 'staff:staff,closed_days:cd,breaks:breaks'), site: ui.site }) },
  { name: 'the storefront drops the legacy closed list again', expect: 'picker-unions-both-signals',
    mutate: ui => ({ dashboard: ui.dashboard, site: ui.site.replace('s.closed_days=[...new Set([..._legacy,..._struct])];', 's.closed_days=_struct;') }) },
  { name: 'a failed save keeps the unsaved edit on screen', expect: 'failed-save-reverts',
    mutate: ui => ({ dashboard: ui.dashboard.replace('try{ paintSlotBookings(); }catch(e2){}', ''), site: ui.site }) },
  { name: 'a closed day keeps its saved window in the sheet', expect: 'picker-closed-day-shows-nothing',
    mutate: ui => ({ dashboard: ui.dashboard, site: ui.site.replace('if(bkClosedDay(bDate||todayISO(),s)){ s.dayClosed=true; s.open=null; s.close=null; }', '') }) },
  { name: 'the picker loops on continuous time instead of the grid', expect: 'picker-grid-loop',
    mutate: ui => ({ dashboard: ui.dashboard, site: ui.site.replace('m+dur<=close', 'm<close') }) },
];

if (import.meta.url === `file://${process.argv[1]}`) {
  const root = process.cwd();
  const src = readFileSync(join(root, 'db/proposed/f11p-owner-hours.sql'), 'utf8');
  let bad = 0;
  const base = checkF11pServer(root, src);
  for (const o of base.ok) console.log('ok   ' + o);
  for (const f of base.fail) console.log('FAIL ' + f);
  if (base.fail.length) bad += base.fail.length;
  else console.log(`ok   the file passes all ${base.ok.length} assertions`);
  for (const f of fixtures) {
    let m;
    try { m = f.mutate(src); } catch (e) { console.log(`FAIL ${f.name}: fixture could not be built`); bad++; continue; }
    if (m === src) { console.log(`FAIL ${f.name}: mutation changed nothing`); bad++; continue; }
    const r = checkF11pServer(root, m);
    const codes = r.fail.map(x => x.split(' · ')[0]);
    if (codes.includes(f.expect)) console.log(`ok   ${f.name} → caught by ${f.expect}` + (codes.length > 1 ? ` (also: ${codes.filter(c => c !== f.expect).join(', ')})` : ''));
    else { console.log(`FAIL ${f.name} → expected ${f.expect}, got ${codes.join(', ') || 'nothing'}`); bad++; }
  }
  const uiSrc = { dashboard: readFileSync(join(root, 'dashboard.html'), 'utf8'), site: readFileSync(join(root, 'site.html'), 'utf8') };
  for (const f of uiFixtures) {
    let u;
    try { u = f.mutate(uiSrc); } catch (e) { console.log(`FAIL ${f.name}: fixture could not be built`); bad++; continue; }
    if (u.dashboard === uiSrc.dashboard && u.site === uiSrc.site) { console.log(`FAIL ${f.name}: mutation changed nothing`); bad++; continue; }
    const r = checkF11pServer(root, src, u);
    const codes = r.fail.map(x => x.split(' · ')[0]);
    if (codes.includes(f.expect)) console.log(`ok   ${f.name} → caught by ${f.expect}` + (codes.length > 1 ? ` (also: ${codes.filter(c => c !== f.expect).join(', ')})` : ''));
    else { console.log(`FAIL ${f.name} → expected ${f.expect}, got ${codes.join(', ') || 'nothing'}`); bad++; }
  }
  console.log('\nStatic only: this proves what the file declares. Nothing here is executed, and no');
  console.log('PostgreSQL was involved, so it is not evidence of server enforcement.');
  process.exit(bad ? 1 : 0);
}
