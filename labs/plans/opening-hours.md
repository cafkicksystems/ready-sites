# Opening hours: from one typed string to structured data

## What exists today (read from the code, 9 Dec 2026)

- `shops.hours` is free text, one string per shop, plus `shops.hours_en` for the English storefront.
- Edited in `dashboard.html` at `#iHours` and `#iHoursEn` (two plain inputs, saved in the same patch as name and address).
- Rendered on the storefront in `site.html` through `arNum(shours())`, so the shop's numeral setting already substitutes digits inside the owner's typed string, one for one.
- Template defaults carry a sample string per niche (`8 ص - 1 ص`, `24 ساعة`, `2 م - 10 م` ...).
- `app.js` `BOOK_DEFAULTS` holds `open`/`close`/`step`/`capacity` per booking vertical, but those are template constants, not per-shop values, and they are not connected to `shops.hours`.
- Onboarding readiness in `app.js` compares the shop's hours with the template default and reports `hours` as missing while they are still identical.

## The defect this causes

`site.html` `slots()` decides when online ordering stops by parsing `shops.hours`:

    const m = (shop.hours||'').match(/(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})/);

The owner's real strings never match that pattern: `8 ص - 1 ص` has no colons, `24 ساعة` has no range, `2 م - 10 م` has no colons either. So `end` stays at 23:00 for every shop. A cafe open until 1am stops taking orders at 11pm, and a 24-hour pharmacy stops at 11pm too, with nothing on screen saying why. The same string is what the shop prints as its hours, so the page says one thing and the order sheet does another.

## Proposed shape (additive, no rewrite)

1. New nullable column `shops.hours_struct jsonb`, shape `[{"d":0,"o":"08:00","c":"01:00","x":false}, ...]` with `d` 0-6 (Sunday 0), `o`/`c` 24-hour `HH:MM`, `c` allowed to be earlier than `o` meaning it closes after midnight, `x` true for closed all day.
2. `shops.hours` stays exactly as it is. Every render keeps printing the owner's string through `arNum`. Nothing the owner typed is rewritten or reordered.
3. `slots()` reads `hours_struct` for today's row when it exists, and falls back to the current 23:00 behaviour when it does not. No shop changes behaviour until its row is filled.
4. Dashboard: the two text inputs stay, with a small control under them that writes `hours_struct` and leaves the typed string alone. The typed string remains the label; the structure only drives what the system computes.
5. Onboarding: `hours` counts as ready when either the typed string is no longer the template default, or `hours_struct` has at least one open day.
6. Cross-midnight: `c <= o` means the range runs into the next day. Closing time is never derived by parsing the owner's text.

## Note for the dashboard editor (queued)

Under the two hours inputs, print a plain hint in the owner's words: «لو المحل بيقفل بعد نص الليل اكتبها «12 ص»، ولو شغال 24 ساعة اكتب «24 ساعة»». The 12 case is genuinely ambiguous in Egyptian usage (12 ص midnight by convention, but many owners write 12 م meaning midnight), so the storefront treats a closing time of exactly 12 as unreadable and simply does not cut ordering off before the end of the day. The hint exists so the ambiguous case stops being typed at all.

Open-position rule in `site.html` `hoursRange()`: an opening time of exactly 12 follows the convention (12 ص = 00:00, 12 م = 12:00); a closing time of exactly 12 takes the no-cutoff path.

## Order of work

1. Migration (additive column only), then read it back.
2. `slots()` reads the structure, with the old path kept as fallback; test a 1am close and a 24-hour shop.
3. Dashboard editor writes the structure.
4. Onboarding check updated.
5. Only then consider an open/closed badge on the storefront, which needs the same data.

## Rules that apply here

- Owner-typed text is never parsed, reordered or reformatted. Digits follow the shop's setting by per-character substitution only.
- Phone numbers, order numbers and step numbers stay in Western digits.
- Additive migrations only; no destructive change to `shops.hours`.
