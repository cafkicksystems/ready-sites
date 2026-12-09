# Opening hours: from one typed string to structured data

## What exists today (read from the code, 9 Dec 2026)

- `shops.hours` is free text, one string per shop, plus `shops.hours_en` for the English storefront.
- Edited in `dashboard.html` at `#iHours` and `#iHoursEn` (two plain inputs, saved in the same patch as name and address).
- Rendered on the storefront in `site.html` through `arNum(shours())`, so the shop's numeral setting already substitutes digits inside the owner's typed string, one for one.
- Template defaults carry a sample string per niche (`8 ص - 1 ص`, `24 ساعة`, `2 م - 10 م` ...).
- `app.js` `BOOK_DEFAULTS` holds `open`/`close`/`step`/`capacity` per booking vertical, but those are template constants, not per-shop values, and they are not connected to `shops.hours`.
- Onboarding readiness in `app.js` compares the shop's hours with the template default and reports `hours` as missing while they are still identical.

## The defect this causes

`site.html` `slots()` decides when online ordering stops from the shop's hours. It reads `hours_struct` for today's row when the shop has one, and otherwise falls back to `hoursRange(shop.hours)`, which reads the typed string.

`hoursRange()` is not the old colon-only regex any more. It reads the forms owners actually type: `8 ص - 1 ص`, `2 م - 10 م`, `8:30 ص - 11:45 م`, `09:00 - 23:00`, and `24 ساعة`. So a cafe open until 1am does stop at 1am today, and a 24-hour shop does not stop at 11pm. The earlier version of this document said every shop fell back to 23:00; that was true of the older regex and is not true of the code now.

What the string still cannot do:

- One string covers the whole week, so a shop closed on Friday, or open shorter hours on Sunday, cannot say so.
- A closing time of exactly 12 is deliberately unreadable (see the note below), so that shop gets no cutoff at all.
- Any wording the parser does not recognise also gets no cutoff, silently. The shop keeps taking orders until end of day with nothing on screen saying why.
- The same string is what the shop prints as its hours, so a wrong reading is a wrong reading of what the customer was told.

## Proposed shape (additive, no rewrite)

1. New nullable column `shops.hours_struct jsonb`, shape `[{"d":0,"o":"08:00","c":"01:00","x":false}, ...]` with `d` 0-6 (Sunday 0), `o`/`c` 24-hour `HH:MM`, `c` allowed to be earlier than `o` meaning it closes after midnight, `x` true for closed all day.
2. `shops.hours` stays exactly as it is. Every render keeps printing the owner's string through `arNum`. Nothing the owner typed is rewritten or reordered.
3. `slots()` reads `hours_struct` for today's row when it exists, and falls back to the current 23:00 behaviour when it does not. No shop changes behaviour until its row is filled.
4. Dashboard: the two text inputs stay, with a small control under them that writes `hours_struct` and leaves the typed string alone. The typed string remains the label; the structure only drives what the system computes.
5. Onboarding: `hours` counts as ready when either the typed string is no longer the template default, or `hours_struct` has at least one open day.
6. Cross-midnight: `c <= o` means the range runs into the next day. Closing time is never derived by parsing the owner's text.

## Note for the dashboard editor (queued)

Under the two hours inputs, print a plain hint in the owner's words: «لو المحل بيقفل بعد نص الليل اكتبها «12 ص»، ولو شغال 24 ساعة اكتب «24 ساعة»». The 12 case is genuinely ambiguous in Egyptian usage (12 ص midnight by convention, but many owners write 12 م meaning midnight), so the storefront treats a closing time of exactly 12 as unreadable and simply does not cut ordering off before the end of the day. The hint exists so the ambiguous case stops being typed at all.

Rule inside `site.html` `hoursRange()`, which applies only while a shop has no `hours_struct` row: an opening time of exactly 12 follows the convention (12 ص = 00:00, 12 م = 12:00); a closing time of exactly 12 makes the whole string unreadable, which takes the no-cutoff path rather than guessing.

## Decision to make: the grid and the typed text disagree

The editor built on 10 Dec keeps both: `shops.hours` is what the customer reads, `hours_struct` is what decides when ordering stops. A shop that types «8 ص - 5 م» and leaves the grid at 09:00-23:30 shows one thing and behaves another. The owner will read that as a bug, and he is right to.

Two ways to close it. **Decided 10 Dec: the second (B), with the conditions below.**

**A. The grid writes the text.** Editing the grid regenerates `shops.hours` (and `hours_en`) as a display string, e.g. «9 ص - 11:30 م». One source, no drift, and the typed field becomes a read-only preview of the grid.
- Cost to a shop with typed text: its own words are replaced the first time it touches the grid. Owners write things a grid cannot say back ("من ١٠ الصبح لحد ما نقفل", "في رمضان لحد 2"). Anything not representable is lost, or needs a free-text note field beside the grid.
- Also costs: Arabic string generation has to be right in both languages, and every render path that prints `shops.hours` now depends on that generator.

**B. The text goes away; the grid is the only place hours live.** `hours_struct` is the data, and the storefront renders the label from it.
- Cost to a shop with typed text: same loss as A, but with no fallback wording to hide behind. Its typed string has to be converted once, and the conversion is a guess unless the owner confirms it.
- Benefit: no second field to keep in sync, no parser to keep alive, and a per-day shape the storefront can print as a real week.

**How I would land it, either way:** the grid is the source, and a shop that already has typed text gets a one-time, deliberate conversion. Open the editor, show the grid pre-filled from a best-effort parse of the text where the parse succeeds, leave it empty where it does not, and ask for a confirm before the first save writes over the typed string. Never convert silently, and never let a guess at «12 م» become a closing time without the owner seeing it.

**Decided 10 Dec: B, with two conditions from the owner's side.**

1. The old typed value is kept in the row, never overwritten in place, so a shop can be put back. Concretely: the conversion copies `shops.hours` (and `hours_en`) into a kept column (`hours_prev`, additive) and only then writes the generated label. Nothing is lost by the conversion, and a restore is a single update.
2. The conversion is a deliberate step the owner sees, not something that happens to him on his next save: he opens the editor, sees the grid pre-filled from a best-effort parse, confirms, and only then is the label generated. Where the parse fails the grid opens empty and the typed string stays as it is.

**Not built:** neither option is implemented. The editor as shipped keeps both fields, which is correct only until B lands.

## Order of work

1. Migration (additive column only), then read it back.
2. `slots()` reads the structure, with the old path kept as fallback; test a 1am close and a 24-hour shop.
3. Dashboard editor writes the structure. (Done 10 Dec: seven per-day rows in بيانات المحل, `shop_save` accepts and stores `hours_struct`, proven by a save and a read-back.)
4. Onboarding check updated.
5. Only then consider an open/closed badge on the storefront, which needs the same data.

## Rules that apply here

- Owner-typed text is never parsed, reordered or reformatted. Digits follow the shop's setting by per-character substitution only.
- Phone numbers, order numbers and step numbers stay in Western digits.
- Additive migrations only; no destructive change to `shops.hours`.
