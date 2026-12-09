# Layout gotchas worth remembering

Small CSS rules that produced a real defect, with the cause, so the next person does not
re-diagnose them.

## A spanning first card opens an implicit column

`body[data-layout="magazine"] .grid .p-card:first-child{grid-column:span 2}` is fine on a two- or
four-column grid. On a **one**-column grid (structure A, `body[data-structure="a"] .grid`) the span
has nowhere to go, so the grid opens an implicit second column and the two columns end up uneven
(measured at 390: 141.97px and 216.03px instead of one 358px column).

Symptom: product names collapse to "Ic…" and the price crowds the add button, but only from the
second card on, because the first card is the one doing the spanning.

Rule: when a structure collapses the grid to one column, cancel any `grid-column:span` that a layout
sets for feature cards. Fixed in `app.css` at the bottom:
`body[data-structure="a"] .grid .p-card:first-child{grid-column:auto;grid-row:auto}`.

How to check it in one line, from the page:
`getComputedStyle(document.querySelector('#list .grid')).gridTemplateColumns` should report a single
width, not two.

## A hidden element with a display rule still paints its pseudo-elements

`.prep-note` is `display:flex` and carries `:before{content:"⏱"}`. The `hidden` attribute only sets
`display:none` through the user-agent sheet, which a class rule beats, so an empty prep note painted
a lone clock icon under the search bar. Fix: `.prep-note[hidden]{display:none}`.

Rule: anything styled with `display` and shown/hidden by the `hidden` attribute needs an explicit
`[hidden]{display:none}` rule.
