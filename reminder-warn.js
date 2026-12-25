/* What the shop dashboard says about its booking reminders.
 *
 * The rule this file exists to enforce: the dashboard never implies reminder health for a booking
 * it excludes. So the banner is hidden in exactly two cases, both of them facts rather than
 * guesses:
 *   nothing_due  no booking is due inside the due scope, so there is nothing to claim
 *   confirmed    every due booking has a confirmed provider acceptance, which is not a claim that
 *                any device showed anything
 * Every other state shows the banner, including "we could not read the state at all". A failed
 * read is never an all-clear, and a booking the sender has not reached yet is never presented as
 * healthy.
 *
 * The due scope is not a constant here: the view reports `due_scope_minutes`, and this file shows
 * whatever it was told, so the label cannot drift from the data behind it.
 */

/* A classic script, on purpose: the repository's check parses every script a page loads with
 * new vm.Script(...), so a module here would fail the build. Nothing is exported; what the page
 * needs is on window. */
var RS_REMINDER_WARN = (function () {
'use strict';

const HIDDEN_STATES = ['nothing_due', 'confirmed'];

const TONE = {
  confirmed: 'ok',
  nothing_due: 'none',
  pending: 'warn',
  incomplete: 'warn',
  nothing_attempted: 'warn',
  partial: 'warn',
  unknown: 'warn',
  failed: 'bad',
  blocked: 'bad',
  disallowed: 'bad',
  withdrawn: 'warn'
};

/* h is booking_reminder_health(...) or null when the read failed. */
function reminderWarnModel(h) {
  if (!h || typeof h !== 'object') {
    return { show: true, tone: 'warn', state: 'unreadable', due: 0, scopeMinutes: null, counts: null };
  }
  const state = String(h.state || '');
  const due = Number(h.due) || 0;
  const scopeMinutes = Number(h.due_scope_minutes) || null;
  const counts = {
    pending: Number(h.pending) || 0,
    sent: Number(h.sent) || 0,
    failed: Number(h.failed) || 0,
    unknown: Number(h.unknown) || 0,
    blocked: Number(h.blocked) || 0,
    disallowed: Number(h.disallowed) || 0,
    bookingsPending: Number(h.bookings_pending) || 0,
    bookingsNothingAttempted: Number(h.bookings_nothing_attempted) || 0,
    bookingsPartial: Number(h.bookings_partial) || 0
  };
  /* an unknown state string is not a reason to stay quiet */
  const known = Object.prototype.hasOwnProperty.call(TONE, state);
  return {
    show: !(HIDDEN_STATES.includes(state) && known),
    tone: known ? TONE[state] : 'warn',
    state: known ? state : 'unrecognised',
    due,
    scopeMinutes,
    counts
  };
}

/* the line the owner reads, in the page's language, built only from the model */
function reminderWarnText(m, lang) {
  const en = String(lang || '').toLowerCase().startsWith('en');
  const scope = m.scopeMinutes ? `${m.scopeMinutes} min` : '';
  const scopeAr = m.scopeMinutes ? `${m.scopeMinutes} دقيقة` : 'المدى المستحق';
  const out = {
    unreadable: en ? 'Could not check booking reminders just now.' : 'مش قادرين نتأكد من تذكيرات الحجوزات دلوقتي.',
    unrecognised: en ? 'Reminder state is not something this page recognises.' : 'حالة التذكيرات مش معروفة للصفحة دي.',
    pending: en ? 'A reminder has not been answered yet.' : 'في تذكير لسه ما جاش رد عليه.',
    incomplete: en ? 'Not every due booking has a confirmed reminder.' : 'مش كل الحجوزات المستحقة اتأكد تذكيرها.',
    nothing_attempted: en ? 'A due booking has no reminder attempt yet.' : 'في حجز مستحق ما اتحاولش تذكيره لسه.',
    partial: en ? 'The provider accepted the reminder for some subscriptions and not others. Acceptance is not delivery to a device.'
                : 'بعض الاشتراكات قبِلها المزوّد وبعضها لأ. القبول ده مش تأكيد إن الإشعار ظهر على جهاز.',
    unknown: en ? 'A reminder has no answer from the provider yet.' : 'في تذكير من غير رد من المزوّد لحد دلوقتي.',
    failed: en ? 'The provider refused a reminder.' : 'المزوّد رفض تذكير.',
    blocked: en ? 'The host refused to send a reminder.' : 'الاستضافة رفضت إرسال تذكير.',
    disallowed: en ? 'A reminder address is not approved.' : 'عنوان إرسال تذكير مش معتمد.',
    withdrawn: en ? 'A subscription was gone before its reminder was sent.' : 'اشتراك كان مسجّل واختفى قبل ما التذكير يتبعت.'
  }[m.state] || '';
  /* No count and no scope when there was no read to report. Those two states carry no numbers, and
     appending them produced a sentence ending in an empty scope ("... due in the next .") in exactly
     the moment the dashboard is telling an owner something is wrong. */
  if (m.state === 'unreadable' || m.state === 'unrecognised') return out.trim();
  const line = en
    ? `${out} ${m.due} booking${m.due === 1 ? '' : 's'} due in the next ${scope}.`
    : `${out} ${m.due} حجز مستحق خلال ${scopeAr} الجاية.`;
  return line.trim();
}

return { HIDDEN_STATES, reminderWarnModel, reminderWarnText };
})();
if (typeof window !== 'undefined') {
  window.reminderWarnModel = RS_REMINDER_WARN.reminderWarnModel;
  window.reminderWarnText = RS_REMINDER_WARN.reminderWarnText;
}
