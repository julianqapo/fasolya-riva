# Shared components (`shared/ui/components/`) and providers (`shared/ui/`)

What they are for: every app builds its screens from these, so the design stays the same everywhere and a page never
builds its own button, modal or shell (CLAUDE.md section 1; ui-instructions.txt sections 2, 3, 5, 7).

## Providers (around every app)
- `appearance.tsx` — `AppearanceProvider` (the business type's theme list) and `useAppearance()`: the theme shown,
  switching it, "Automatic" following the device live. The choice is remembered on the device (`stored.ts`) for the
  next first frame; saving it on the account is the page's job through `onChoose` (`savedFields` in `theme.ts` says
  what to save: theme_id and color_mode).
- `language.tsx` — `LanguageProvider` (the business type) and `useT(pageWords)`: the page's words, then the shared ones.
  Switching sets `lang` and `dir` on `<html>`, with no reload.
- `stored.ts` — a remembered value read without a hydration mismatch (the built page and the first frame use the
  fallback; `boot.ts` already drew the remembered theme and language before the first frame).
- `useLayoutClass.ts` — phone, tablet or desktop, live; only `page.tsx` files use it to pick their view.
- `reduce-motion.tsx` — `ReduceMotionProvider` and the "Reduce animations" switch (in the Appearance card): remembered on
  the device, drawn before the first frame by `boot.ts` (`data-reduce-motion` on `<html>`), so base.css shortens every
  CSS animation and Framer Motion keeps only its fades. `useReduceMotion()` is true when the switch or the device's
  setting is on. Why: low-end tablets stay smooth, and people who get dizzy from movement can turn it off.

## Components
- `Icon` — Lucide icons at a 1.8px stroke; decorative unless given a label.
- `Button` — primary, subtle or danger; `loading` keeps its size, shows a spinner and blocks a second tap (one tap =
  one request, CLAUDE.md section 9); `touch` makes it 48px tall.
- `MonogramBadge` — the business's initials (`monogram.ts`), the image-free stand-in for a logo or avatar.
- `AppShell` — the shell, in the bright look (2026-11-27). Every size: the page's header band (solid accent, rounded
  bottom; icon, what the page is for, title, and the page's `band` such as a `TileStrip`), the page's parts overlapping
  its edge. Desktop: the white 272px side menu (monogram, navigation, Appearance card); with more pages than room, only the page
  list scrolls inside the menu (the open page brought into view), so the brand, the Appearance card and Log out stay in view. Tablet: the same; in portrait a
  96px rail with each page's name under its icon. Phone: the band, the page, the page's main actions, and a white tab
  bar (the first four pages and More: the rest, the Appearance card and Log out). `width="reading"` centers a reading
  page at 896px; working pages use the full width. The page header holds the help button in the same place everywhere.
- `AppShell` `account` — on signed-in pages, who is signed in and Log out at the bottom of the menu (an icon on the
  rail). The staff app passes it through `apps/staff/app/staff-shell.tsx` (`StaffShell`), so no page forgets it;
  its help is `signOutHelp` (`help.ts`), required by the help check on every page that uses `StaffShell`.
- `AppearanceCard` — three short rows: a round swatch per theme of the business's list (its card colour with its accent
  in the middle, the chosen one ringed and named) plus "Automatic" (sun and moon); "Reduce animations" (a switch); the
  language. Why short: it is on every page, and the navigation needs the sidebar.
- `PreferencesBar` — the theme and the language in their own card, two labelled rows split by a line, for pages outside
  the menu (the login);
  the same choices as the Appearance card, saved in this browser (`fasolya:appearance`, `fasolya:language`). A
  browser keeps them per address: `localhost` and `restaurant.localhost` are two places.
- `Button` variant `quietDanger` — red words on a plain button, for an action that cannot be undone next to the main
  one (Reject next to Approve), so it never looks like the main action.
- Fitting the screen (`AppShell`, CLAUDE.md section 6, FITS THE SCREEN, SCROLLS INSIDE, COLLAPSES TO FOCUS): on every
  size, phones included, the shell is exactly the screen's height and the page never scrolls (on the phone the top
  bar, the page and the action bar share it); the sidebar scrolls inside itself,
  and its button at the top collapses it to its icons (remembered on the device, `fasolya:sidebar`; a tablet held
  upright always shows the icons). The phone scrolls as a whole. Pages list `sidebarHelp` with their buttons.
- `Panel` — every part of a page: a card with its title, an optional total next to it, the content that scrolls
  inside itself, and an optional footer whose buttons stay in view. The arrow collapses it to its title bar and the
  other panels grow into the space; remembered per page and panel on the device (`fasolya:panel:<page>/<id>`).
  Each panel has its own share of the height (`size`, default 1) and scrolls inside itself: what is inside one panel
  never changes the size or place of another; only collapsing hands its space to the others. A panel never shrinks
  below its title bar; on a screen too short even for the title bars the page scrolls as a last resort. Tablets start with the sidebar as icons. Pages list `panelHelp` with their buttons.
- Moving between pages (`AppShell`): the active item's highlight slides to the new item; the old page fades and moves
  12px away, the new one comes in from 12px, overlapping by 50ms, mirrored in right-to-left. If the page does not
  change (offline), the old page comes back after 1.5s instead of staying faded.
  Side by side, the parts' row carries `data-panel-row` (base.css, PANEL ROW): each column takes its share (`--col`),
  and a column whose parts are all closed shrinks to a 68px strip (the open button on top, the title written down it),
  so the open parts widen into its space. Stacked, a closed part folds to its title bar. Each part says its state in
  `data-collapsed`.
- `Reveal` and `SmoothHeight` (`Reveal.tsx`) — nothing changes size at once: `Reveal` opens and closes a message,
  field or part that comes and goes (its parent's gap included); `SmoothHeight` glides a box to its new height when
  its content changes (the login card when the form switches). Used for every error box, the reason field under a
  left-out item, and the login forms.
- `Select` — the dropdown, matching `Input` (label always shown, the ring on focus); `placeholder` for a choice the
  person must make themselves (the base currency at sign-up).
- `Input` — the text field: its edge always visible, the border blends to the accent and a 2px ring grows on focus,
  the label floats up (it never disappears like a placeholder).
- `Switch` — an on/off switch (sold now, a setting): the knob slides (transform only), the track takes the accent;
  `hideLabel` keeps the words for screen readers only; `touch` makes it a 48px target. The help check treats it as a
  button (it needs a `data-help`).
- `TileStrip` / `TileAdd` — a row of tiles on a page's header band, like a week strip: each a name and its count, the
  chosen one a white tile that glides from tile to tile; it slides sideways inside itself when full. `TileAdd` is the
  dashed "+" at its end. Both need a `data-help` (the help check treats them as buttons). The Menu's sections use it.
- `StatusPill` — a status: dot and word on the accent's tint, never color alone; a change cross-fades its colors and
  pulses once. With `onClick` it is a button.
- `AnimatedNumber` — a total or counter that counts to its new value in 300ms, in tabular digits.
- `ListRow` — a row that slides in (with a 2s tint glow), leaves while the rows below slide up, and moves when the
  order changes; rows loaded together arrive 20ms apart (at most 10 steps). Inside `AnimatePresence mode="popLayout"`.
- `Toast` — `ToastProvider` and `useToast()(text)`: short messages, from the top on large screens and from the bottom
  on phones (above the action bar), 4 seconds with a line showing the time left, tap to close, at most three.
- `Skeleton` and `Loading` — solid pulsing placeholders the shape of what is coming, then the content fades in.
- `Tilt` — 3D depth for a card or tile (CLAUDE.md section 6, THREE APPS, ONE PER SCREEN): it tilts toward the mouse
  (at most 4 degrees) and sinks back a little when pressed, by mouse or finger; the card's shadow rises with it
  (`--elev-1` to `--elev-3`).
- Shadows (DEPTH AND SHADOWS): four heights in `base.css` (`--elev-1` resting, `--elev-2` lifted, `--elev-3`
  floating, `--elev-4` modals), made from each theme's `shadow` token, stronger in dark themes. Button, Panel, Modal,
  Toast, the Appearance card and the menu highlight use them; a component never writes its own shadow.
- Clear headers (CLAUDE.md section 6, CLEAR HEADERS): `AppShell` takes a required `subtitle` and draws the page's
  header band (the open menu item's icon, title, subtitle, help); `Modal` takes a required `icon` and `context` (and
  `tone="danger"`, `back`) and draws its header band and footer band; `Panel` draws a line under an open part's title.
- `AmountPad` — the number pad of every money window (CLAUDE.md rule 16): the amount big with its currency, keys 1–9,
  00 (or "." for a currency with decimals), 0 and erase; never more decimals than the currency has. With several
  currencies, the codes beside the amount switch between them. On a touch screen the phone's keyboard stays closed;
  with a keyboard the amount can be typed. Keys are never under 48px on touch screens. A quick amount ("Exactly 25,000") sits at the end of its label line.
- `Choice` — pills to pick one of a few (paid by, percent or amount, how a bill is closed): every choice in view, one
  tap. `fill` makes one segmented row across the width; `hideLabel` keeps the label for screen readers only, for pills that
  name themselves. Pages give it a `data-help` (help check: like a button).
- `Modal` — every modal, sheet and confirm dialog (`wide`: up to 980px on a large screen, for a window with a list
  beside its form, such as picking dishes or a payment's choices beside its pad). Opening: a point of light at the button that opened it, a line,
  then the card; content fades in. Closing: the content fades in 0.1s and the card collapses in 0.3s; the moment
  closing starts, the modal stops catching taps and gives back focus and scrolling (a waiter taps again at once).
  A modal opened from a modal sits on top; the one under it moves back; Escape closes the top one only; Tab stays
  inside; phones get a sheet from the bottom. Reduced motion: a plain fade. (`modal-stack.ts` keeps the order.)
- `HelpButton` — the "?" of every page, always fixed in the top corner at the reading end of the screen (HELP IN THE
  CORNER; `AppShell` leaves room for it in the page header and the phone's top bar): turns, then opens the page's help with only what matters (the purpose in one line, at most 3
  steps, at most 2 things good to know, the buttons folded behind one row); each button opens its own explanation on
  top, with a red warning when it cannot be undone.
  The help's shape is `PageHelp` / `HelpEntry` in `help.ts`; every text is a translation key. Until its help has been
  opened once on the device, the "?" gently pulses (remembered per page, `PageHelp.page`).
  It is drawn on the page's body (a portal), not inside the page. Why: a fixed button inside a part that moves (a page
  sliding in, a card settling) is fixed to that part, so the "?" rode along with every page change and jumped back.
- The error check (`error-messages.test.ts`, CLEAR ERRORS): every code the services and cloud functions can answer is
  handled by a page or has a shared message, and every code a page handles has its words in all four languages.
- The help check (`help-check.ts`, `help-check.test.ts`): reads each page's view files with the TypeScript parser and
  fails the commit when a button has no `data-help`, its id is not in the page's help, a help entry has no button
  left, a page using `Panel` or `AppShell` does not list `panelHelp` / `sidebarHelp` (`help.ts`), or a help text is
  missing in a language.

## Checked
- 2026-11-26, the motion page (`docs/staff/design/motion/README.md`): rows added one and eight at a time, removed,
  sorted; statuses changed; the total counting; the message at the top (desktop) and above the action bar (phone);
  loading placeholders; moving between Design and Motion; "Reduce animations" on and off; desktop, tablet portrait
  and phone; Arabic and English; no console errors.
- `npm run check`: types, and the tests of `theme.ts`, `boot.ts`, `layout-class.ts`, `monogram.ts`, `savedFields`.
- In the browser (the design page, below), 2026-11-26: desktop, tablet portrait and phone; Arabic right to left and
  English left to right; the three themes and Automatic; the modal's light opening from its button, a modal on top,
  Escape closing the top one first; the help modal and its sub-modals; the phone menu sheet; no console errors.
