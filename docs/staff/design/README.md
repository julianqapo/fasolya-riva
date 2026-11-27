# Design page (`apps/staff/app/design/`)

What it is for: shows the shared design on one page, so the owner can check it in every layout, theme and language
before real pages use it (ui-instructions.txt deliverables 5 and 6). It saves nothing and reads no data.

- Who sees it: anyone opening `/design/` on the staff app's address. It is a preview, not part of the restaurant's
  menu of pages; it is removed or hidden behind a developer switch before launch.
- Business types: built with the restaurant's themes and words.
- Buttons (each in `design.help.ts`, words in `i18n/`):
  - Open a modal — opens the shared modal from the button (the point of light starts there).
  - Open one on top (inside the modal) — opens a second modal on top; the first moves back.
  - Send — the page's main action in the accent color; on phones in the bottom bar.
  - Split bill — a subtle button (does nothing here).
  - Cancel item — the red danger button; shows its spinner for 1.5s and cannot be tapped twice.
  - The "?" — the page's help, with every button explained.
  - Split bill has its own help entry too.
  - The user card at the bottom of the side menu — Light, Dark, Automatic, Reduce animations, and the language.
  - The navigation — Design and Motion are real pages (moving between them shows the page change); the other items
    stand for the restaurant's future pages and lead back here.
- Also on it: the search field is the shared `Input` (floating label), the statuses are `StatusPill`s, and the three
  numbers lift under the mouse (`Tilt`, depth).
- Files: `page.tsx` (picks the view), `design.logic.ts` (which modal is open, the pretend delete),
  `design.view.desktop.tsx` / `.tablet.tsx` / `.phone.tsx`, `design.sections.tsx` and `design.view.shared.tsx` (the
  parts each view arranges), `design.module.css`, `design.help.ts`, `i18n/`.
- Collapse buttons: the arrow on each part (the bill, the buttons) and the sidebar's button; both in the help.
- Layouts: desktop — sidebar, three numbers in a row, then the bill (taking the free height, scrolling inside) beside
  the buttons, the page never scrolling; tablet — the same shell (icons only in portrait), two per row,
  48px buttons, the bill taking the free height; phone — top bar, one column, "Open a modal" and "Send" at the bottom.
- Services, RPCs, tables: none.
