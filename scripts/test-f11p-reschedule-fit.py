#!/usr/bin/env python3
"""Two reschedule fit fixtures, as a MODEL of the rule the file declares — not SQL execution.

The file's reschedule body validates every service on the booking, sums their CURRENT saved
minutes, and fits `greatest(stored, current_sum)` inside the saved hours. This script reads the
file to confirm that shape is still there, then evaluates the two scenarios against it. If the
body ever goes back to validating the first service only, the shape check fails and the second
scenario stops discriminating — which is the point of the fixture."""
import re, sys

PATH = '/home/sandbox/rs/db/proposed/f11p-owner-hours.sql'
sql = open(PATH, encoding='utf-8').read()
body = sql[sql.index('FUNCTION public.booking_reschedule'):]
code = re.sub(r'/\*[\s\S]*?\*/', '', body)
code = '\n'.join(l.split('--')[0] for l in code.split('\n'))

ok, bad = [], []
def check(cond, code_id, msg):
    (ok if cond else bad).append('%s · %s' % (code_id, msg))

# --- the shape the rule depends on -----------------------------------------
check('jsonb_array_elements(v_items)' in code, 'sums-every-service',
      'reschedule iterates every service on the booking, not only product_id')
check('coalesce(sum(pr.dur_min),0)' in code, 'sums-current-minutes',
      'current minutes are summed across those services')
check('v_fit := greatest(v_dur_stored, v_dur_cur)' in code, 'fits-the-longer',
      'the fit uses the longer of the stored duration and the current sum')
check('dur_min =' not in code.split('update bookings')[1][:120] if 'update bookings' in code else True,
      'no-duration-rewrite', 'the update does not write dur_min')

# --- the two scenarios, evaluated with that rule ---------------------------
def accept(stored, current_minutes, start, close, rule):
    if rule == 'all-services':
        fit = max(stored, sum(current_minutes))
    else:                                  # the single-service rule this guards against
        fit = max(stored, current_minutes[0])
    return start + fit <= close, fit

# A: two services of 45, stored 90; start 18:00, close 20:00 -> 18:00 + 90 = 19:30 fits
a_ok, a_fit = accept(90, [45, 45], 18 * 60, 20 * 60, 'all-services')
check(a_ok, 'accepts-when-total-fits', '18:00 + %d minutes fits before 20:00' % a_fit)

# B: services 45 and 60, stored 90; start 18:30, close 20:00
#    first service alone: 18:30 + 45 = 19:15 fits; the real occupancy 18:30 + 105 = 20:15 does not
b_all, b_fit_all = accept(90, [45, 60], 18 * 60 + 30, 20 * 60, 'all-services')
b_one, b_fit_one = accept(90, [45, 60], 18 * 60 + 30, 20 * 60, 'first-only')
check(not b_all, 'rejects-when-total-crosses',
      '18:30 + %d minutes crosses 20:00 and is rejected' % b_fit_all)
check(b_one, 'first-service-only-would-pass',
      'the single-service rule would have accepted it at %d minutes — so this fixture discriminates' % b_fit_one)

for line in ok: print('ok   ' + line)
for line in bad: print('FAIL ' + line)
print('\nThis is a MODEL of the declared rule, computed in Python. Nothing here executes SQL,')
print('and no PostgreSQL was involved: it proves the rule shape and its arithmetic, not the server.')
sys.exit(1 if bad else 0)
