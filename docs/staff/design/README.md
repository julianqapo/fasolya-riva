# Design page (`apps/staff/app/design/`)

What it is for: shows the shared design on one page, so the owner can check it in every layout, theme and language
before real pages use it (ui-instructions.txt deliverables 5 and 6). It saves nothing and reads no data.

- Who sees it: anyone opening `/design/` on the staff app's address. It is a preview, not part of the restaurant's
  menu of pages; it is removed or hidden behind a developer switch before launch.
- Business types: built with the restaurant's themes and words.
- As designed in `parked/apple-design/studio.html` (owner, 2026-11-27): every kind of part the pages are built from, each
  in a small white card of its own on the grey page colour (help entries in `design.help.ts`, words in `i18n/`):
  - Buttons — Main (the accent), Other (grey with orange words), Cannot be undone (red: shows its spinner for 1.5s and
    cannot be tapped twice), Off (disabled).
  - Switches and choices — Apple's segmented switch (`TileStrip`) and two `Switch`es, one on, one off.
  - Chips — a filter chip row as the pages draw it, the chosen one orange.
  - Statuses — the `StatusPill` tones: Sent, New, Out, Expired.
  - A field — the shared `Input`.
  - A window — opens the shared `Modal` from its button (the point of light starts there); inside, "Open one on top"
    opens a second; the first moves back.
  - Colours — the accent, the green, the highlight, the second text colour and the grey fill, from the theme's tokens.
  - The "?" — the page's help; the user card at the bottom of the side menu — theme, language, Reduce animations.
- Files: `page.tsx` (picks the view), `design.logic.ts` (which window is open, the pretend delete, the switch and the
  choice), `design.view.desktop.tsx` / `.tablet.tsx` / `.phone.tsx`, `design.sections.tsx` (the cards and the windows),
  `design.view.shared.tsx`, `design.module.css`, `design.help.ts`, `i18n/`.
- Layouts: large screen and tablet — the cards fill the width, as many in a row as fit; phone — two by two; the cards'
  part scrolls inside itself, the page never. Measured with no page scroll at 390×844, 820×1180 and 1180×820.
- Services, RPCs, tables: none.
