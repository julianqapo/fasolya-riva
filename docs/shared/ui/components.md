# Shared components (`shared/ui/components/`) and providers (`shared/ui/`)

What they are for: every app builds its screens from these, so the design stays the same everywhere and a page never
builds its own button, modal or shell (CLAUDE.md section 1; ui-instructions.txt sections 2, 3, 5, 7).

## Providers (around every app)
- `appearance.tsx` — `AppearanceProvider` (the business type's theme list) and `useAppearance()`: the theme shown,
  switching it, "Automatic" following the device live. The choice is remembered on the device (`stored.ts`) for the
  next first frame; saving it on the account is the page's job through `onChoose` (`savedMode` in `theme.ts` says
  what to save: color_mode).
- `language.tsx` — `LanguageProvider` (the business type) and `useT(pageWords)`: the page's words, then the shared ones.
  Switching applies `lang` and `dir` on `<html>` synchronously before updating state, with no reload, so layout animations
  measure the new reading direction on the same frame.
- `stored.ts` — a remembered value read without a hydration mismatch (the built page and the first frame use the
  fallback; `boot.ts` already drew the remembered theme and language before the first frame).
- `useLayoutClass.ts` — phone, tablet or desktop, live (`useLayoutClass`), plus live viewport dimensions (`useViewport`,
  used by `AppShell`, `HelpPanel` and `Modal` to re-clamp and re-dock on resize and rotation); only `page.tsx` files use
  `useLayoutClass` to pick their view.
- `reduce-motion.tsx` — `ReduceMotionProvider`: when the device's own reduce motion setting is on, base.css shortens every
  CSS animation and Framer Motion keeps only its fades; `useReduceMotion()` says whether it is on. Why: people who get
  dizzy from movement turn it on once for every app. (Replaced 2026-12-13, owner: a "Reduce animations" switch of the
  app's own in the user card's window.)
- `install-state.tsx` — `InstallProvider` (the app's name, an optional line before the steps, and `audience`: "staff" or
  "customer", whose words the install window and the push switch use: new orders, or your own order) and `useInstall()`:
  whether this device can still install the app (not opened as the installed app, `isStandalone`), which case this
  browser is (`install.ts`: the browser's own install event first, then its name; an iPad that says Mac is an iPad), the
  one install window both the menu row and the banner open, and the banner's "Not now" (30 days, `localStorage`). The
  browser's install event is caught as soon as the file loads, before any screen. Why: an iPhone user told "install the
  app" looks for a button Safari does not have; the guide shows the three taps instead.

## Components
- `QrCode` — a QR code drawn as one SVG path (`qr.ts`: byte mode, level M, versions 1–10, no library): a bill's join
  code on the staff Bill and on the customer's table page, and the menu's code on the staff Menu page (Menu QR). The same
  squares as a PNG to print: `qr-image.ts` (`qrPng`, black on white with the quiet margin; `saveFile` downloads it; tested
  in `qr-image.test.ts`). Dark squares on a light card in both themes (the tokens swap
  in a dark theme), because many phone cameras fail on a light-on-dark code. Scales down with `max-height: 44dvh` so QR
  modals stay scannable on short landscape phones. Every size was read back once with
  Chrome's own QR reader; `qr.test.ts` guards the size and the fixed patterns.
- `InstallGuide` — the install window (one tap where the browser has its own install window; this browser's steps with
  their icons on iPhone, iPad, Mac Safari and Firefox on Android; "open in Chrome, Edge or Safari" with Copy link
  elsewhere, and inside WhatsApp or Instagram "open in your phone's browser") and the banner, a slim line under the top
  bar with Not now and Install. Why a line and not a floating card: the card covered the Floor's Open bill button. The
  app's icon is the shared `AppLogo`. Staff on Android with a shop PC see two cards instead (owner, 2026-12-22: "make it obvious", "just make
  it simple"): Android app, "for tablets in the shop, works with no internet, and rings with the screen off", Download; Web app, "for your own phone, alerts
  reach you anywhere", Install or this browser's steps (docs/staff-android/README.md). A page shown in Fasolya's own Android app is never the built-in-browser case (2026-12-23): its window shows only the newer Android app. Why: its banner "New version" led to "open this page in your phone's browser", with no Download. The install files of each business type are in `apps/staff/public/types/<type>/`, chosen by
  the address (docs/staff/business-types/restaurant.md).
- `PushSwitch` — "Notifications on this device" in the user card's window, a grey row with the switch at its end, with one line
  saying what it does now (on; off; blocked in the browser; install first on iPhone and iPad, where tapping opens the
  install guide; not available). The app's own hook gives its state (`apps/staff/app/staff-push.ts`). Its "off" line is the
  customer's own ("Know when your order is ready") under an `audience: "customer"` install state. The customer app draws
  the same states as a row of its Account list (`apps/customer/app/customer-push.ts`). Why: in the customer app it sits
  among Account's rows, as designed, not in a staff user card.
  Blocked inside Fasolya's Android app, a button **Open settings** opens the device's own notification settings (owner, 2026-12-22; `onSettings`).
  Blocked elsewhere, the line names where this device keeps the setting (`blockedPlace`, shared/ui/install.ts: the phone's Settings
  on an iPhone or iPad, Safari's Websites settings, the app's info on Android, else the icon at the start of the address
  bar), and the browser's "no" (PUSH_BLOCKED) is not said again under it. The state is read again whenever the app comes
  back to the front. Why: a site can never ask again after a "no"; two lines that both said "allow it in its settings"
  never said where, and the switch stayed grey until a reload after the person allowed it (owner, 2026-12-20).
- `AppStatus` — `OfflineStrap` (the customer app): one thin line at the top of the page while the device has no
  internet; the page moves down under it and it slides away when the internet returns (owner, 2026-12-01: a line, not a
  screen). `OfflineScreen` (the staff app): a card over the whole screen (`z-index: 180`, above open modals and `HelpPanel`)
  while the device has no network (the page stays under
  it, so nothing typed is lost; it leaves by itself; Try again counts any answer from the address as back online); `NewVersionNotice`: a slim line under
  the top bar when `/version.json` names another version than the running build's (`NEXT_PUBLIC_APP_VERSION`), checked
  when the app opens, every 30 minutes and when it comes back to the front; it never refreshes by itself.
- `AppLogo` — Fasolya's logo inside a page (both logins, the customer app's top bar, the install window): always the
  app's own `/icon.svg`, so the customer app shows the brand and each staff type its own logo ([brand.md](brand.md)).
  Why one component: three pages once typed a letter "F", and a new logo never reached them (guard: `AppLogo.test.ts`).
- `Icon` — Lucide icons at a 1.8px stroke; decorative unless given a label; never squashed by the words beside it;
  optional `flip` mirrors directional icons (`LogOut`, `Undo2`, `Send`, `ExternalLink`, `LogIn`) in RTL (`[dir="rtl"]`).
- `Button` — Apple's style, `10px` corners, `34px` high (`36px` touch), as wide as its words (CLAUDE.md rule 17): primary (orange), subtle (a grey fill with dark words and a 1px edge from the text colour at 10%; owner, 2026-12-07: orange words on every quiet button meant orange stopped meaning "press here"; the hairline 2026-12-08: in dark the fill blended into the midnight cards) or danger; `loading`
  keeps its size, shows a spinner and blocks a second tap (one tap = one request, CLAUDE.md section 9); a click handler that
  returns a promise (`onClick={() => s.closeBill()}`) spins the button by itself until it settles (owner, 2026-12-10: the final
  Close bill only turned grey on a slow line, and the waiter could not tell it was working; apps/staff/app/shop-pc-review.test.ts refuses a
  button of the staff or customer app that throws its promise away with no `loading`); `touch` makes it
  36px tall with a 48px touch area that does not show (owner, 2026-12-07: drawn 48px tall it looked bigger than the bar or
  header around it); the chips (`Choice`) and the table's sort pickers do the same.
- `AppShell`'s **Install app** row: under the pages, above the user card (an icon on the narrow rail, a row in the
  phone's More), while the app is not installed; it opens `InstallGuide`. Every page lists `installHelp` (the help check
  refuses one that does not). The shell also draws the install window, the banner and "New version ready".
- `SectionTitle.module.css` — the one section title of every app (`13px`, weight `500`, grey, sentence case): each page's
  own class takes it with `composes: title from "…/SectionTitle.module.css"` and adds its padding (owner, 2026-12-07; it
  was copied by hand into 20 pages as spaced capitals).
- `MonogramBadge` — the business's initials (`monogram.ts`) in an orange square, the image-free stand-in for a logo.
- `AppShell` top bar — when the page's tools do not fit beside the title, they take a row of their own under it, so the
  `?` stays at the end of the title's line; it measures itself again at every change and goes back to one line once they
  fit (owner, 2026-12-06). The sum it uses for "fits" (`shared/ui/top-bar.ts`) counts a gap beside the empty spacer too:
  without it the sum came 16px short and Online orders in Arabic at 820 swapped between one line and two without end
  (2026-12-07). Its container is named `topbar`, so a page can make its tools smaller on a narrow bar (the
  Floor's search becomes its magnifier).
- `AppShell` — the shell, in the look "Apple-like + Blanc menu" (owner, 2026-11-27). Desktop: Blanc's white 220px side
  menu (the business's initials in an orange square and its name; `badge` puts another mark there instead, as the admin app
  shows Fasolya's logo, since it serves no one business; each page's icon in a small square, the chosen page
  tinted orange; the user card at the bottom), and the page: a slim top bar (the title, what the
  page is for, the page's `band` of tools such as a `TileStrip`, the help button last), then the page's parts edge to
  edge. On the phone the band sits under the large title as one wrapping row, 8px between its parts, lined up on their
  middles (2026-12-01: Expenses' Kinds and + Expense touched, 6px out of line, 2px under the switch). `bandEnd` puts the tools at the top bar's end beside the `?` (Floor, Kitchen, Bill, as designed in
  `parked/apple-design/`); `back` puts a Back button before the title (the Bill). With more pages than room, only the page list scrolls inside the menu (a click never scrolls it: each page's menu opens where the last was left, owner 2026-12-13, since a jump lost the person's place), so the
  brand and the user card stay in view. The business's initials at the top collapse and open the menu, their chevrons
  showing which way (owner, 2026-12-20: the separate icon in the top bar was not obvious); collapsed, the menu is a 64px
  column of icons only, each page's name as the hover title and for screen readers (the names under the icons looked
  crowded). Tablet: the same; in portrait, on narrow tablets (under 1024px), or on short landscape screens (under 500px
  tall), an 84px rail with each page's name under its icon,
  in 48px rows that sit together, so every page fits on an upright iPad (owner, 2026-12-07: at 60px the last four had to be scrolled to)
  and split-pane pages keep enough room on narrow or short tablets.
  Phone: a row with the initials and the help button, the large title and its line, the page's tools, the page, its
  main actions floating at the reading end with no card around them (the Bill's bar, which shows the total, draws its own;
  owner, 2026-12-07; when `phoneActions` is mounted, `--toast-bottom` lifts toasts above it), and a frosted tab bar (the
  first four pages with their live counts and More, which sums hidden-tab counts, the rest, the look and Log out)
  whose chosen tab's icon sits on an orange pill; on very short screens (under 500px / 440px tall) chrome and `TileStrip`
  compact and the header caps at `42dvh` so the page keeps room. When the desktop/tablet sidebar can scroll further down,
  a subtle `16px` bottom edge fade (`data-more="true"`) hints more pages exist without obscuring the last visible item. `width="reading"` centers a reading page at 896px; working pages use
  the full width. (Replaced 2026-11-27: the bright look's header band and rounded 272px side menu.)
- `AppShell` `account` — on signed-in pages, the user card at the bottom of the side menu says who is signed in; tapped,
  it opens a window with the look, the language and Log out (an avatar only on the rail). The staff
  app passes it through `apps/staff/app/staff-shell.tsx` (`StaffShell`), so no page forgets it; its help is
  `signOutHelp` (`help.ts`), required by the help check on every page that uses `StaffShell`.
- `AppearanceCard` — in the user card's window (and the phone's More): the business's themes (Light, Dark) and
  "Automatic" as one segmented switch (one radio group), the chosen one solid orange and named; the language.
- `PreferencesBar` — the theme and the language in their own card, two labelled rows split by a line, for pages outside
  the menu (the login);
  the same choices as the user card's window, saved in this browser (`fasolya:appearance`, `fasolya:language`). A
  browser keeps them per address: `localhost` and `restaurant.localhost` are two places.
- `Button` variant `quietDanger` — red words on a plain button, for an action that cannot be undone next to the main
  one (Reject next to Approve), so it never looks like the main action.
- Fitting the screen (`AppShell`, CLAUDE.md section 6, FITS THE SCREEN, SCROLLS INSIDE, COLLAPSES TO FOCUS): on every
  size, phones included, the shell is exactly the screen's height and the page never scrolls (on the phone the top
  bar, the page and the action bar share it; the action bar slides in and away with the page's actions, never at once); the sidebar scrolls inside itself,
  and its button at the top collapses it to its icons (remembered on the device, `fasolya:sidebar`; a tablet held
  upright always shows the icons). Pages list `sidebarHelp` with their buttons.
- Moving between pages (`AppShell`): the active item's highlight slides to the new item; the top bar stays put while
  the old page's content fades and moves 12px away, the new one comes in from 12px, overlapping by 50ms, mirrored in right-to-left. If the page does not
  change (offline), the old page comes back after 1.5s instead of staying faded.
- `Reveal` and `SmoothHeight` (`Reveal.tsx`) — nothing changes size at once: `Reveal` opens and closes a message,
  field or part that comes and goes (its parent's gap included), relaxing `overflow` from `"hidden"` to `"visible"` once
  settled open so focus rings and shadows inside revealed inputs/buttons are never clipped; `SmoothHeight` glides a box to its new height when
  its content changes (the login card when the form switches). Both set `flexShrink: 0` so tight flex columns never
  squash banners or notices to 0px. Used for every error box, the reason field under a
  left-out item, and the login forms.
- `Select` — the dropdown, matching `Input` (label always shown, the ring on focus), with `appearance: none` and
  `::picker-icon { display: none }` so only the shared Lucide chevron renders across browsers (matching `Table`'s pickers,
  `AppearanceCard` and `PreferencesBar`); `placeholder` for a choice the person must make themselves (the base currency at
  sign-up).
- `SearchField` — the staff app's one search field (owner, 2026-12-09): Apple's grey field with its magnifier, small in the
  top bar (each page gives the `width` that fits its bar), `wide` under a large title on a tablet and a phone (with a
  hairline border and card surface so it stays clearly visible on Light `--bg-surface` backgrounds as well as Dark), `fold` to
  only its icon in a narrow top bar (Floor: the field drops under it when tapped). Under a finger it takes a 48px touch that
  does not show; the keyboard ring shows on the whole field. Why: six pages each built their own and they had drifted (the
  Bill's corners 8px, the others 7px), so a fix in one never reached the others. A test refuses a page that builds its own.
- `BackLink` — the staff app's one Back (owner, 2026-12-09): an arrow and the words of where it goes ("← Customers", from a
  detail back to its list on a phone; "← Floor" in the Bill's top bar), or `compact`, a grey chevron before a title. It
  lifts on hover and sinks when pressed, and under a finger takes a 48px touch that does not show. The page gives only its
  place (`className`), never its look. Why: twelve pages each built their own, about 26px tall with no touch area, so Back
  often took two tries on a phone; Inventory's said "Back" in lighter words while the others named the list. A test
  refuses a page that draws its own Back arrow.
- `Input` — the text field: its edge always visible, the border blends to the accent and a 2px ring grows on focus,
  the label floats up (it never disappears like a placeholder). `end` puts a button inside the field at its end: the box is
  drawn around the text area and the button side by side, so typing never runs under it in either direction (owner,
  2026-12-07: the note's Save, as a message box's Send; laid over the field, English typed in Arabic ran under it). Why: one field with one button
  needs no footer band under it.
- `log-words.ts` (not a component) — how one change-history row reads in words (table, action, field and value words, money
  fields, the fields left out), shared by the Change history page and the switched-off shop PC's list of changes never sent
  (apps/staff/app/shop-pc-unsent.tsx), so both say an action the same way; `changeAbout` says in a few words what one change
  was about (its name, or the fields changed) for the Dashboard's latest changes; `logValue` reads one value for both lists
  (a time in the business's zone, how a bill was closed, a language, a unit, money, a saved word); tested in `log-words.test.ts`.
- `ProgressBar` — a long job as it goes (owner, 2026-12-01): a bar filling from the reading start, the percentage in big
  type, what is counted ("1,240 of 3,000 records") and the time left ("About 3 min left"), worked out on the device from
  how fast the count rose since the screen first saw it (shared/ui/progress.ts, tested in progress.test.ts); "Working out
  the time left…" until it moved for 3 seconds. Used by the shop PC's setup page (the first copy), the owner's Shop PC card
  (that copy and the move back to the cloud) and the shop PC's own screens during the move (apps/staff/app/shop-pc-move.tsx).
  Why the time left: a percentage alone does not say whether to wait by the PC or come back tomorrow.
- `PasswordRules` — the checklist under every field where a staff or owner password is chosen (the Staff window, Settings'
  username and password login): 8 characters or more, a letter in any language, a number, a sign like # or !, each with an
  empty circle that turns into a green tick as the person types, and one red line that opens only when the password is too
  long (over 72 bytes; Arabic letters count double). Props in: `passwordChecks` (shared/services/staff.ts), the database's
  own test character for character (shared/services/password.int.test.ts compares them), so every line ticked is a
  password the database accepts. Why: "8 or more, with a letter, a number and a sign" in one grey line was read once and
  forgotten; a line that ticks itself shows what is still missing. Example: Sara types "sara2026", sees three ticks and an
  empty circle by "A sign like # or !", adds "#", and the last one ticks.
- `Switch` — an on/off switch (sold now, a setting): the knob slides (transform only), the track takes the accent;
  `hideLabel` keeps the words for screen readers only; `touch` makes it a 48px target. The help check treats it as a
  button (it needs a `data-help`).
- `Checkbox` — a tick box beside its words, the whole row tappable (owner, 2026-12-08, first for Delete my account): a box
  in tokens that takes the accent when ticked, its check drawn in by scale; a real checkbox underneath for keyboards and
  screen readers; `touch` makes the row 48px. The help check treats it as a button (it needs a `data-help`). Why shared:
  a page never builds its own input.
- `TileStrip` / `TileAdd` — a page's sections or filters in its top bar, as Apple's segmented switch: a grey strip, each
  option a name and its count, the chosen one solid orange (`--accent-primary` with `--on-accent-primary` text) that glides from option to option using strip-local coordinates (`offsetLeft` / `offsetTop` / `offsetWidth` / `offsetHeight`, snapping on resize, wrap, dynamic count loads, and `<html dir>` flips so sibling layout shifts never detach the active pill outside the strip); with more options than room it
  wraps onto another line, never sliding with an option cut at its edge (owner, 2026-11-30, STRICT SCREEN RULES 14;
  replaced: it slid sideways inside itself), and takes the whole width on a phone. `TileAdd` is the "+" at its end. Both need a `data-help` (the help check treats them as buttons). The Menu's sections use it.
- `StatusPill` — a status: dot and word on the accent's tint, never color alone; a change cross-fades its colors and
  pulses once. With `onClick` it is a button.
- `AnimatedNumber` — a total or counter that counts to its new value in 300ms, in tabular digits.
- `ListRow` — a row that slides in (with a 2s tint glow), leaves while the rows below slide up, and moves when the
  order changes; rows loaded together arrive 20ms apart (at most 10 steps). Inside `AnimatePresence mode="popLayout"`.
- `Toast` — `ToastProvider` and `useToast()(text)`: short messages, from the top on large screens and from the bottom
  on phones (above the action bar), 4 seconds with a line showing the time left, tap to close, at most three.
- `Skeleton` and `Loading` — solid pulsing placeholders the shape of what is coming, then the content fades in. Defaults to
  `--bg-canvas` so placeholders stay clearly visible on white Light-theme `--bg-surface`/`--bg-card` containers; containers
  whose own background is `--bg-canvas` (such as Admin Overview's count tiles) override `--skeleton-fill: var(--bg-surface)`.
- Shadows (DEPTH AND SHADOWS): four heights in `base.css` (`--elev-1` resting, `--elev-2` lifted, `--elev-3`
  floating, `--elev-4` modals), made from each theme's `shadow` token, stronger in dark themes. Kept soft and thin: the
  hairline does most of the work. Button, Modal, Toast, the segmented switch and the cards use them; a component never
  writes its own shadow.
- Clear headers (CLAUDE.md section 6, CLEAR HEADERS): `AppShell` takes a required `subtitle` and draws the page's
  top bar (title, subtitle, tools, help; the page's icon is the one lit in the side menu); `Modal` takes a required `icon` and `context` (and
  `tone="danger"`, `back`) and draws its header band and footer band.
- `AmountPad` — the number pad of every money window (CLAUDE.md rule 16): the amount big with its currency, keys 1–9,
  ".", 0 and erase, the same for every currency; never more than 3 decimals (MONEY IS A NUMBER RULE: 1.5 is 1.5). With several
  currencies, the codes beside the amount switch between them. The amount shows with thousands marks as it is typed (15000 as
  "15,000", `groupAmount`; the same in the Bill's "give back" box and the Menu's price and cost). Why: "." is always the decimal
  point, so "15.000" is fifteen; seeing "15,000" for fifteen thousand tells the person at once which one they typed. On a touch screen the phone's keyboard stays closed;
  with a keyboard the amount can be typed. Compact: at most 264px wide (300px touch), keys 40px high (48px on touch screens, never under), never stretched (rule 17). A quick amount ("Exactly 25,000") sits at the end of its label line. `fold`: only the amount shows and the keys glide away
  until the amount is tapped; a phone window uses it when it needs the room (the Bill's extra question and debt). Why: the
  window then fits a 390x844 phone without scrolling (rule 15).
- `Choice` — pills to pick one of a few (paid by, percent or amount, how a bill is closed): every choice in view, one
  tap. `fill` makes one row across the width; `segmented` draws it as a segmented switch (a grey strip with 4px of room, the chosen one solid orange, which slides to the next one chosen and resets its `layoutId` on `<html dir>` flips and strip resizes: owner, 2026-12-07, orange 2026-12-20; the customer app's How you order, Theme and the table's tabs, as designed); an option's `count` adds a small pill after its words (Chat 1); `hideLabel` keeps the label for screen readers only, for pills that
  name themselves. Pages give it a `data-help` (help check: like a button).
- `view-only.ts` (`ViewOnlyProvider`, `useViewOnly`) — a view-only screen (CLAUDE.md section 2: a hybrid business on its
  cloud address, whose data is written on its shop computer and whose cloud copy refuses writes). The staff shell turns it
  on and shows "View only: changes are made at the shop, on <slug>.local.fasolya.com" under the top bar; the shared
  `Button` and `Switch` then disable themselves, unless a button is marked `viewOnlyOk` (the cloud-only owner settings —
  business location, search listing, online payments, shop PC controls, owner POS password reset — and later Pay); the help window says it too. The person's own look, language and Log out keep working. A page's own plain
  button that writes reads `useViewOnly()` itself (`shared/ui/view-only.test.ts` checks the ones that do). Why built once:
  a page added later cannot forget a button.
- `record.ts` (`useRecord`, `ownAnswer`) — the one way a page reads one record's part (a customer's debts, a supplier's
  invoices, a product's batches, a closed bill's money): each answer is kept with the record it was read for and shown only
  while that record is on screen, else its placeholders; only the newest request may answer; `reload()` after a save keeps
  what is shown until the new answer comes, and resolves to its failure (null when it came), so a part that asked for its
  next 50 says why they did not come (Inventory's batches and stock outs, 2026-12-11). Why: each page kept "the latest answer", so a slow answer for Sara, tapped
  just before Ali, listed Sara's bills under Ali (owner, 2026-12-09: "everything should belong to the same record").
  Used by Customers, Corrections, Suppliers, Inventory, Floor (the tapped table's bill) and Menu (a product's photos).
  `record.test.ts` finds every service read that takes a record's id and refuses any call outside `useRecord` that is not
  listed with its reason (the Bill page's one bill, the customer app's one place per page, the login's own permissions).
  It also checks every paged list: a switch empties it to its placeholders (the tab counts, the whole business's, stay),
  and the next 50 join only the list they were asked for.
- `allowed.ts` (`NotAllowedProvider`, `useNotAllowed`) — the buttons this login may not press, by their help id: the shared
  `Button` and `Switch` fade themselves for them, the same way as on a view-only screen. The staff shell fills it from the
  page's help marks (docs/staff/not-allowed.md). Why built in: a page added later cannot forget to fade a button.
- `Table` — every table (STRICT SCREEN RULES 18): headings lined up with their values; a sortable heading sorts the
  whole table, tapped again the other way, with an up or down arrow (the table's own order shows its arrow from the first
  load); inside narrow split panes (`<= 720px`, measured via container query on `.wrap`), horizontal cell padding tightens
  and non-numeric cells wrap cleanly so desktop tables do not overflow horizontally at `1200px`; the rows come 50 at a time as the person scrolls, and the end says "Loading more…", "All 64 loaded", or why the
  next 50 did not come with Try again (never retried by itself). `sort`, `onSort` and `paging` are required. `PageEnd`
  is the same end for a list of cards, `SortPicker` the same sort for it (a list has no headings), `loadedOf` the "50 of
  64" for the footer, `ChipSelect` a filter chip in the top bar that looks the same ("Everyone ▾", a `data-help` like a
  button). The database sorts and counts (sql/RULES.md: TABLE READ RULE). Help: `tableHelp`. Why: a sorted,
  counted table is read at a glance; sorting only the rows loaded would put the wrong row on top.
  Every page joins the next 50, and the pages it reads again after a change, with `joinPage` (`shared/ui/table-pages.ts`;
  owner, 2026-12-08): each row once, and a page that brings nothing new says everything is loaded instead of asking for
  it again. Why: two page reads are two moments. Example: Riva sorted Inventory by Left with 100 loaded; a Pepsi sold on
  the bar's tablet between the two reads, so Sprite came back in both and showed twice. A test refuses a page that joins
  rows by hand (`table-pages.test.ts`); Reports' saved months are the one exception (they never re-sort and have no id).
  A quiet read again keeps the next 50 a scroll joined while it ran, after it (`keepJoined`; Inventory first, 2026-12-11).
  Why: a save's read again and a scroll at the same moment put rows 51-100 on screen, then the read again put back only
  the 50 it was asked for, and the list jumped back under the person's finger.
- `Modal` — every modal, sheet and confirm dialog (its `help` prop: the window's own help for its `?`, `{ of: X.windows.name, t }`,
  for shared windows; `null` for help windows and for pages whose help is questions): 440px wide with 16px corners (`wide`: up to 760px on a large screen,
  for a window with a list beside its form, such as a payment's choices beside its pad), sized as designed in
  parked/apple-design/studio.css (.win): a 34px icon, a 16px title with a 12px line under it, a plain 32x30 Close, a grey
  footer band, 22px corners on the phone's sheet with its 39px buttons, and a 28% dark veil behind it. Why the design's
  sizes: the owner compares every window with the design; a 560px window with bigger type looked like another app. Its footer's buttons are as wide as their words at the reading end; a page class cannot stretch them, and the phone's sheet does not either (rule 17; owner, 2026-12-07: a Save stretched across the sheet looked ugly). Opening: a point of light at the button that opened it, a line,
  then the card; content fades in. Closing: the content fades in 0.1s and the card collapses in 0.3s; the moment
  closing starts, the modal stops catching taps and gives back focus and scrolling (a waiter taps again at once).
  A modal opened from a modal sits on top; the one under it moves back; Escape closes the top one only; Tab stays
  inside; phones get a sheet from the bottom (bottom safe-area padding lives on `.sheet .footer` so short sheets never
  add double gaps). `useLast<T>(value)` (`Modal.tsx`) keeps the last non-null value while a modal is animating out so
  titles and body content never flash blank during the 300ms close animation. In dark themes `--window-footer` matches
  `--bg-surface` so the footer sits cleanly below `--bg-card`. The portaled root carries `data-layout` so phone/tablet touch rules match
  inside modals, and on short viewports (`<= 500px` tall) header/body/footer padding compacts to preserve scrolling body
  room. Reduced motion: a plain fade. (`modal-stack.ts` keeps the order.)
  Its `frozen` prop (FREEZE RULE, owner, 2026-12-16; sql/RULES.md) disables the window's body after
  a save that got no answer (a refusal leaves it open with a new key: RequestKeys.failed, 2026-12-18), so the fields stay exactly as sent: only the footer's Try again (the same request,
  the same key) or Close (cancel, a fresh key) can be tapped. The rule itself lives in
  `RequestKeys` (shared/services/request-key.ts); Modal only draws it.
- `Notifications` — the bell's notification cards, the one thing that is not a window (CLAUDE.md section 8, The bell):
  each notice its own solid card (icon, one bold line, when, one line more, its answer buttons, 31px), stacked from the
  top inside `<AnimatePresence initial={false}>` so cards animate smoothly when arriving or dismissed, positioned dynamically below the bell (`from`) so `OfflineStrap` or compacted headers never overlap it, with
  symmetric gutters on phones (with shadow clearance) and `data-layout` stamped on the portaled veil; they grow out of the bell (`from`) and
  shrink back into it on a tap outside or `Escape`. The app gives the notices and what their buttons do (the customer app:
  frame.tsx, alerts.logic.ts). Why shared: one bell, the same on every page of every app.
- `HelpPanel` — the help of a page whose help is questions (`PageHelp.questions`; CLAUDE.md section 7, HELP IS
  QUESTIONS): "How do I …?" rows; one tapped replaces the list with only its ordered steps and Back (a red warning when
  a step cannot be undone). Not the `Modal`: it never blocks the page and sits above its windows (z-index 150), so the
  person keeps working. Tablet and large screen: dragged by its header, resized from every edge and corner (at least
  280×220), let go off the screen it glides back on, and moved back onto the screen when the screen gets smaller (a tablet
  turned upright). Phone: a bottom sheet, its top edge dragged for its height. Where and how big it was left is kept on
  the device (`fasolya:help-panel`, `fasolya:help-sheet` in localStorage) and it opens there again. With a window open it
  docks (`help-dock.ts`, tested in `help-dock.test.ts`): the window and the panel glide to sit side by side, centred
  together, the window keeping its full width while the panel gives way down to 280px (nothing moves on a screen too
  narrow for both); on a phone the help glides to the top (at most 45% of the screen) and the window's sheet ends under
  it. The `Modal` moves itself aside (`.dock`, `data-rests-moved`, which `scripts/ui-sweep.js` reads as resting). Escape inside it closes only it, never the window under it (`Modal`
  skips keys from `[data-help-panel]`). The `?` opens and closes it (`HelpButton`). Why: the owner wants the steps open
  beside the work, not a window that has to be closed before the first step.
- `HelpButton` — the "?" of every page, always the last thing in the page's top bar (HELP AT THE END OF THE TOP BAR;
  pages pass it as `headerActions`, and `AppShell` puts it there, on the phone at the end of the large
  title's row): turns, then opens the page's "How do I …?" questions in the `HelpPanel` (every page since 2026-12-13;
  CLAUDE.md section 7, HELP IS QUESTIONS). The older help modal (purpose, steps, notes, buttons folded behind one row)
  is still drawn for a `PageHelp` without `questions`: the shared windows' own help and the error helps.
  In a window (`inWindow`, drawn by `Modal` from its `help` prop) it is a plain 32x30 `?` just before Close: it opens that
  window's own help (what the window is for, at most 2 steps, only its buttons), with Back to the window (CLAUDE.md
  section 7, EVERY WINDOW EXPLAINS ITSELF). The help windows themselves have no `?` and an open-book icon, never a
  question mark (owner, 2026-12-08). Since 2026-12-13 only the shared windows have it (the customer menu's note, delivery
  and photos, the frame, the error windows); a page's own windows pass `help={null}`. A plain button carries
  `data-help="obvious"` (PLAIN BUTTONS NEED NO HELP).
  The help's shape is `PageHelp` / `HelpEntry` in `help.ts`; every text is a translation key. Until its help has been
  opened once on the device, the "?" gently pulses (remembered per page, `PageHelp.page`).
  The top bar stays put when the page changes (only the content slides), so the "?" never rides along with a page
  animation. (Replaced 2026-11-27: fixed in the screen's corner, drawn through a portal.)
- The error check (`error-messages.test.ts`, CLEAR ERRORS): every code the services and cloud functions can answer is
  handled by a page or has a shared message, and every code a page handles has its words in all four languages.
- The help check (`help-check.ts`, `help-check.test.ts`): reads each page's view files with the TypeScript parser and
  fails the commit when a button (or a file input, which opens the photo picker) has no `data-help`, its id is not in the page's help, a help entry has no button
  left, a page using `AppShell` does not list `sidebarHelp` / `installHelp` (`help.ts`), or a help text is
  missing in a language.

## Checked
- 2026-11-26, the motion page (a preview page, removed 2026-12-13 with Design, owner): rows added one and eight at a time, removed,
  sorted; statuses changed; the total counting; the message at the top (desktop) and above the action bar (phone);
  loading placeholders; the device's reduce motion setting on and off; desktop, tablet portrait
  and phone; Arabic and English; no console errors.
- `npm run check`: types, and the tests of `theme.ts`, `boot.ts`, `layout-class.ts`, `monogram.ts`, `savedMode` and `choiceFor`.
- In the browser (the design preview page, removed 2026-12-13), 2026-11-26: desktop, tablet portrait and phone; Arabic right to left and
  English left to right; Light, Dark and Automatic; the modal's light opening from its button, a modal on top,
  Escape closing the top one first; the help modal and its sub-modals; the phone menu sheet; no console errors.
- `to-webp.ts` (`canvasToWebp`, `fitSize`): makes a photo the person edited at most 1280px on its long side and WebP,
  lowering its quality until it is under 300 KB (IMAGE SYNC RULE), before it is uploaded: `canvasToWebp` takes the photo
  editor's canvas (`fitSize` gives the size), for the Menu's photos and the customer's own.
  Why: a 4 MB phone photo would be refused by the bucket (1 MB, WebP only) and load slowly on a customer's mobile data.
- `PhotoEditor` (owner, 2026-12-13): the photo editor inside a window once a photo is picked, used by the staff Menu's Add
  photo and the customer's profile photo (Account), so both look and work the same (STRICT SCREEN RULES 28): the photo in a
  square (drag, pinch, scroll or the Zoom slider; arrows and + / - from a keyboard), Turn left, Turn right, Mirror, Start
  over, Other photo, and Looks or Adjust (hidden where the canvas cannot filter). Props in (`src`, `w`, `h`, `edit`), callbacks
  out (`onEdit`, `onPick`); its words are the shared `photo_edit.*`. Its buttons carry `photo-turn`, `photo-look` and
  `photo-choose`: every page using it lists them in its help (help-check.test.ts, partIds). On a wide window the square
  sits beside its tools, on a narrow one over them (a container query).
- `PhotoSlides` (owner, 2026-12-13): a dish's photos side by side, slid by swiping (scroll snap) or with Previous and Next
  (and the arrow keys), with a dot for each photo; RTL slides the other way. Given `onOpen`, each photo is a button
  (`dish-photo`) that opens them big; with `big` it is the big view inside a window: a square as wide as the normal window
  (440px), shrinking to 62% of a short screen's height, each photo filling it with its corners rounded (owner, 2026-12-13:
  the wide window left empty sides around a square photo). Used by the customer menu and the
  staff Bill, so a dish's photos look and slide the same in both apps (STRICT SCREEN RULES 28); its words are the shared
  `photos.*`. Why shared: the Bill needed the customer menu's slider, and a copy would drift.
- `ViewSwitch` (owner, 2026-12-13): the List / Cards switch of a menu (`menu-view`), two icons in Apple's segmented strip;
  its words are the shared `menu_view.*`. Used by the customer menu and the staff Bill, each remembering the choice on the
  device. Why: cards show each dish's photo big, rows fit three times as many dishes; the person picks.
- `photo-edit.ts` (`matrix`, `turn`, `flip`, `pan`, `clamp`, `filterOf`, `canFilter`, `renderEdit`; owner, 2026-12-13): the
  photo editor's maths: a quarter turn, a mirror, a square crop with zoom 1–4, a look and light, contrast and
  colour, drawn into a square of at most 1280px, then `canvasToWebp`. One matrix places the photo in the preview (a CSS
  transform) and on the saved canvas, so what is saved is what was shown. Tested in `photo-edit.test.ts`.
