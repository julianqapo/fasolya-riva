# Motion page (`apps/staff/app/design/motion/`)

What it is for: shows every animation of ui-instructions.txt section 6 in one place, so the owner can review how the
app moves before real pages use it (deliverable 6). It saves nothing and reads no data. Why its own page: moving
between Design and Motion is itself the demo of the page change and the sliding navigation highlight.

- Who sees it: anyone opening `/design/motion/`; a preview, removed or hidden before launch, like the design page.
- Business types: built with the restaurant's themes and words.
- What moves on it:
  - the bill's rows: a new one slides in and glows; eight at once arrive one after another; a removed one fades and the
    rows below slide up; sorting moves each row to its new place (`ListRow`);
  - the statuses: tapping one changes it, its colors cross-fade and it pulses (`StatusPill`);
  - the total counts to its new value (`AnimatedNumber`);
  - a message slides in, shows its time left, and leaves (`Toast`);
  - the note field's border, ring and floating label (`Input`);
  - "Reload" shows solid placeholders, then the numbers fade in (`Skeleton`, `Loading`); the numbers tilt toward the
    mouse (`Tilt`);
  - the "?" pulses until its help is opened once.
- Buttons (each in `motion.help.ts`, words in `i18n/`): Add item, Add 8 at once, Sort by price (a second tap sorts the
  other way, so the rows always move), a status (changes it), × (removes the row), Show a message, Reload; the "?".
- Files: `page.tsx`, `motion.logic.ts` (the pretend bill, the reload, the message), `motion.view.desktop.tsx` /
  `.tablet.tsx` / `.phone.tsx`, `motion.view.shared.tsx`, `motion.sections.tsx`, `motion.module.css`,
  `motion.help.ts`, `i18n/`.
- Collapse buttons: the arrow on each part and the sidebar's button; both in the help.
- Layouts (the page never scrolls on tablet and desktop; the bill's rows scroll inside it, its buttons stay in view):
  desktop — the bill on the left, the message and loading parts beside it; tablet — one column, the bill taking the
  free height, 48px buttons; phone — one column, each price under its item's name, "Add item" and "Sort" in the bottom bar.
- Services, RPCs, tables: none.
- Not built yet (ui-instructions.txt section 6): the automatic "lite" mode when frames drop (the "Reduce animations"
  switch covers slow devices for now).
