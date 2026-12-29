# Design test checklist

What it is for: the checks every screen must pass before it is called done (ui-instructions.txt deliverable 9;
CLAUDE.md sections 6, 7, 9 and 12). Part of it runs by itself before every commit; the rest is done by hand, on real
devices, before a page is shown to a business. Why by hand too: a test can prove every button has help, but only a
person on a cheap tablet can feel a modal stutter, or see that Syriac letters came out as empty boxes.

Tick each line for the page you changed. A line that fails is a bug, not a note.

## 1. Runs by itself before every commit (`npm run check`, the git hook)
- [ ] Every theme fills every colour, and every text pair passes contrast (4.5:1 text, 3:1 input borders).
- [ ] Every translation folder has en, ar, syr and ku with the same keys, none empty.
- [ ] Every button, link and tappable thing has a `data-help` mark (explained in the page's "How do I …?" questions or marked `obvious`), in all four languages; no help left for a gone button.
- [ ] Every page has a subtitle and every window an icon and a "where you are" line (the type check refuses otherwise).
- [ ] Style files use only tokens (no raw colors or shadows), logical sides, no `transition: all`; no on-screen text over 140 characters outside
      help; every page folder
      has its entry, logic, three views, help, styles and four languages (`shared/ui/design-rules.test.ts`).
- [ ] Checked on real rows in the development database, made through the real functions, never on pretend data
      (CLAUDE.md, NO DUMMY DATA RULE).
- [ ] The repo check passes (`scripts/check-consistency.py`).

## 2. Themes
- [ ] Light and Dark: every screen readable, nothing invisible (borders of fields, muted text, pills).
- [ ] Automatic: switch the device between light and dark while the app is open; the app follows within a second.
- [ ] Reload on each theme: no flash of another theme or of white.
- [ ] Status is never colour alone: every pill has its word and dot; the time ring is backed by the minutes shown.

## 3. Layouts (THREE APPS, ONE PER SCREEN; FITS THE SCREEN, SCROLLS INSIDE)
Sizes: phone 360×600 (the shortest), 375×667, 375×812, 390×844, 430×932; tablet upright 768×1024, 820×1180; tablet sideways 1024×768, 1180×820;
computer 1280×800, 1440×900, 1920×1080; a short screen 1366×600.
- [ ] Each layout looks designed for its device: the phone is not the desktop shrunk.
- [ ] Every state measured, not only the first screen: each form step, an error shown, each part open and closed, the
      longest language. Nothing needs scrolling on a 390×844 phone or bigger (STRICT SCREEN RULES 15).
- [ ] Wide screens use the width (side by side, not one narrow column); no wall of text; no value cut short; nothing
      under the `?`; none of REJECTED BEFORE (CLAUDE.md section 6).
- [ ] No sideways scrolling anywhere, no cut-off text, in LTR and RTL.
- [ ] Nothing overflows or is cut partly, in any state: no ellipsis, and every card that lifts on hover shows whole with
      its shadow (hover each one; STRICT SCREEN RULES 14).
- [ ] Room between things: at least 8px between separate things (12px between cards), and on touch no two 48px touch
      areas meet (tap 23px around each small button; STRICT SCREEN RULES 19).
- [ ] Sections: different kinds of things sit in their own sections, each with its short title, split by space or a
      hairline (STRICT SCREEN RULES 20).
- [ ] In proportion: things in one row share one height; no button bigger than the title or card it serves, or tiny
      beside it; icons match their words (STRICT SCREEN RULES 21).
- [ ] Every size, phones included: the page itself never scrolls (measure: the page's scroll height equals the
      screen's height); each part scrolls inside itself; adding rows to one part
      never moves another.
- [ ] The sidebar collapses to icons and back; it starts open (a sideways tablet too); upright a tablet always shows icons.
- [ ] Phone: the main actions sit in the bottom bar or the sheet's footer, reachable with the thumb.
- [ ] Touch targets at least 48px on phone and tablet.
- [ ] **The sweep (STRICT SCREEN RULES 29):** `scripts/ui-sweep.js` run on every page, every tab and every window, signed
      in with real data, at every size above, in Arabic and English; it reports nothing. How: open the page in the test
      browser, paste the file's text into the console (or the browser tool's JavaScript), read its answer. It finds a
      page that scrolls, sideways scroll, a squashed part (content taller than a box that clips), parts on top of each
      other, cut text, a control off the screen, fields in a window closer than 6px, buttons touching (less than 4px apart), and a `?` that fell under its page title. Open each window and run it
      again. Why: checking only that the page fits let a squashed card and touching fields reach the owner.
      While anything is still sliding or fading in, it measures nothing and answers `moving` with "run it again" (owner,
      2026-12-02). Why: a hidden test browser pauses animations, so a page caught mid slide-in sits 8px low and showed
      faults that were not there ("8px over the tab bar", "the frame taller than the screen"). (Replaced: a note to
      re-check such findings by hand.)
- [ ] Nothing squashed: every card in a part that scrolls has its full height on the shortest phone (STRICT SCREEN RULES 22).
- [ ] Empty and failed look and sit the same on every page: the shared part, centred in the body; loading shows placeholder
      shapes of the content to come, never a bare "Loading…" line (rule 23).
- [ ] Gaps follow the one scale: 12px inside a group, 24px between groups (16px on a phone); no other number (rule 24).
- [ ] Every window: its fields and parts 12px apart; a list of choices opens only when needed (rule 25).
- [ ] Tab through the page with the keyboard: one 2px accent ring everywhere, never cut by a card (rule 26).
- [ ] Every label with a value that can be missing reads well without it (rule 27).
- [ ] The same thing looks the same on every page and window it appears in (rule 28).

## 4. Languages and direction
- [ ] Switch to each language while on a page: the text changes and the layout mirrors with no reload and no flash.
- [ ] Arabic, Syriac, Kurdish: the sidebar is on the right, arrows and "Back" point the right way, the time ring
      fills from the right.
- [ ] Numbers and money in Western digits (0–9), money always with its currency.
- [ ] Mixed text keeps its order: an English dish name or a phone number inside an Arabic line.
- [ ] Syriac and Kurdish letters render (no empty boxes) on an iPad, an Android tablet and a Windows PC.
- [ ] Long words (Kurdish, German-length names) wrap without breaking the layout.
- [ ] A native speaker has read the Syriac and Kurdish texts (pending: not yet done).

## 5. Animation and speed
On a low-end tablet (2–3 GB of memory), or in Chrome DevTools > Performance with the CPU slowed 4×:
- [ ] The modal's light opening, a modal on top, the phone sheet: smooth, no dropped frames you can see.
- [ ] Adding 8 rows at once, removing one, sorting: rows glide, nothing jumps.
- [ ] Page change and the sliding menu highlight: smooth; a tap during a transition answers at once.
- [ ] Theme change: colours fade in 0.25s, nothing moves.
- [ ] A tap shows a response within 0.1s (press, spinner); no animation delays a tap.
- [ ] The device's own reduced-motion setting on: only short fades, no lift, no
      flicker of spinners or pulses, the toast's time line hidden.

## 6. Accessibility
- [ ] Keyboard only: Tab reaches every control in a sensible order, each with a visible focus ring.
- [ ] Escape closes only the top window; focus returns to the button that opened it; Tab stays inside a window.
- [ ] Screen reader (VoiceOver on iPhone and Mac, TalkBack on Android): every icon button says what it does
      ("Collapse the sidebar", "Call 0750…"); a window is announced with its title; toasts are read; statuses are words.
- [ ] Browser zoom 200% and the device's large text: nothing overlaps or is cut off.
- [ ] The help ("?") opens the page's "How do I …?" questions in `HelpPanel` (CLAUDE.md section 7, HELP IS QUESTIONS); steps that cannot be undone carry a red warning.

## 7. Failures (CLAUDE.md section 9)
- [ ] Offline (DevTools > Network > Offline): a clear message with Try again; it recovers by itself when back.
- [ ] A slow server (DevTools > Slow 3G): every request ends within 10 seconds with a message, never an endless
      spinner; what the user typed stays.
- [ ] Double tap on every sending button: one request only.

## Last run
2026-12-29 (Round 5b — signed-in Staff, Customer interactive modals & Delivery, and live PC Local App sweep):
swept all 19 signed-in Staff screens (`/dashboard/`, `/floor/`, `/bill/?id=12128` + phone sheet & Pay/Discount/Notes/QR modals +
docked `HelpPanel`, `/kitchen/`, `/bookings/`, `/online-orders/` Waiting & Approved, `/customers/`, `/expenses/`, `/corrections/`,
`/history/`, `/reports/`, `/staff/`, `/printers/`, `/logs/`, `/menu/` + `Saved notes`, `/inventory/`, `/suppliers/` &
`/suppliers/supplier/?id=5061`, `/insights/` Tablet card lists & Desktop tables, `/settings/` all 4 tabs), signed-in Customer
interactive modals (`Delivery` `OrderCard`, Dish Note/Phone/Address modals, `/account` Change Name & Phone modals, `/orders` &
`/orders/history` details), and the live PC Local App (`shop-pc/server` serving `apps/staff/out` on `http://riva.local.localhost:3400`:
`/login/`, `/setup/` Ready + QR + `https://riva.local.fasolya.com`, `/icon.svg` 200 OK, `HelpPanel`) across `320×568`–`2560×1440`
in Light & Dark, English (LTR), Arabic (RTL), and Kurdish (RTL). Also ran all 93/93 `shop-pc/server` integration tests against local
`fasolya_dev`. Found and fixed: `768×1024` tablet `84px` icon rail wrapping `"Reservation History"` mid-word (`AppShell.module.css`
`.rail .nav` `padding-inline: 0`, `.rail .link` `max-width: 100%`; re-verified clean word-boundary wrap live), and an outdated
pre-0426 overpayment assertion in `shop-pc/server/src/tests/hybrid.int.test.ts`. Not checked live in this round: signed-in Admin
screens, physical iOS/Android hardware, and conditional offline/shop-PC emergency veils visually.

2026-12-28 (Round 5 — full-app audit fixes & live multi-viewport sweep across Website, Customer, Staff, Admin, and Android):
audited and fixed screen-size compatibility, stale/stalled UI state, and misleading/missing error messages across `shared/ui/`,
`shared/services/`, all 4 Next.js apps, `apps/staff-android/`, `cloud/functions/`, and `shop-pc/server/`. Ran Android Gradle
`./gradlew --no-daemon testDebugUnitTest assembleDebug` (`BUILD SUCCESSFUL`), all 4 Next.js production builds (`website`,
`admin`, `staff`, `customer`), and live Playwright bounding-box & visual sweeps across `320×568`, `568×320`, `360×600`,
`390×844`, `768×1024`, `844×390`, `1024×768`, `1200×600`, `1280×800`, `1366×600`, `1920×1080`, and `2560×1440` in Light & Dark,
English (LTR), Arabic (RTL), and Kurdish (RTL): Website (`/` Home/Features/Apps/Price + Download/Privacy modals + `HelpPanel`),
Customer (signed in: `/`, `/riva-test` rows/cards + `OrderBar`/`OrderCard` + `HelpPanel`, `/orders`, `/orders/history`, `/account`,
`/riva-test/table`), Staff (signed out: `/login/` Owner & Staff tabs, `/setup/`), and Admin (signed out: `/login/`). Found and
fixed live: Customer `OrderCard` `Place order` bottom clipping at `844×390` and double-scroller compaction at `568×320`
(`customer-shell.module.css`, `ui.module.css`, `menu.module.css`), `ChipRow` vertical `flex-basis` & `12px` spacing above the
first menu section on `320×568` phones, and short-landscape (`568×320`) undocked `HelpPanel` bottom-sheet height (`68%` / `218px`
with compact padding so intro + FAQ rows show above the fold); re-verified all 4 fixes live (`4/4 PASS`). Not checked live in this
round: signed-in Staff & Admin routes (browser profile was signed out of Staff and Admin), `scripts/ui-sweep.js` directly inside
the built-in browser tool (it blocks `page.evaluate`), conditional offline/shop-PC overlays visually, and physical iOS/Android
hardware (notched Safari/PWA safe areas and Android WebView Large Font Scale).

2026-12-28 (Round 4 — deep visual, proportion, localization, and UX polish run across `shared/ui/`, Staff, and Customer):
audited every shared component, all 23 Staff screens, and all Customer screens for visual craft, hierarchy, RTL mirroring,
Light/Dark parity, modal exit transitions, focus/hover polish, and empty/loading/error states. Key fixes: added `Icon` `flip`
for RTL directional icons, `dateLocale(language)` & `formatPercent` in `shared/ui/i18n.ts` (preventing Chromium small-ICU
English date fallback in Kurdish/Syriac RTL across Staff and Customer), `useLast<T>()` in `Modal.tsx` (eliminating 300ms
blank-title flashes on modal close across both apps), `Reveal` rest `overflow: "visible"` (preventing focus-ring/shadow
clipping inside revealed controls), global `:where(...):focus-visible` ring and dark `--window-footer` in `base.css`,
`AppShell` phone bottom-tab counts (plus hidden-tab sum on `More`), `16px` sidebar bottom edge fade, `--toast-bottom` lift
above `phoneActions`, `Notifications` `Escape` handler + `AnimatePresence` card transitions + softer veil, `OfflineScreen`
`z-index: 180`, and scoped phone/tablet 48px radio hitboxes inside `Choice.module.css`. Across Staff: unified `--bg-surface`
boot/error/body backgrounds (`apps/staff/app/staff.css`), pinned sticky totals + footer actions inside Bill phone sheet,
properly pluralized Kitchen ticket/dish legend counts (`legend.tickets`/`legend.dishes`) and visually differentiated active
"All sections" chips, fixed Dashboard Latest-changes card scroll vs click, stretched Settings cards equally (`1120px` cap),
split Insights `TabStrip` and `SubStrip` into clean single-row top bar + sub-bar with `BusyGrid` scrollbar/sizing polish,
eliminated Reports `3+1` orphan grid at `768px` (`@container` 2×2 / 4×1), replaced block/cell `dir="ltr"` with `<bdi dir="ltr">`,
and aligned loading skeletons, split-pane hover/bottom padding, and RTL log arrows. Across Customer: eliminated the desktop
sidebar double divider when install is unavailable, fixed `OfflineStrap` safe-area top doubling, fixed active phone Account
avatar contrast + broken-image initials fallback, prevented phone menu `+` → `− 1 +` stepper height jumps, added `<Reveal>`
`OrderBar` and `SlideMark` `MutationObserver`/`ResizeObserver`, surfaced `SeatCard` on desktop/tablet `[slug]`, fixed
Customer Account `Debts` badge (`openDebts` counting unpaid confirmed debts too, removing unused `pendingDebts`), pinned
`HistoryChips` into `CustomerShell` header, added `OfflineStrap` + step animations to Login, and polished `Table` chat/bill/
wishes cards, `Places`, and `Orders`. Added regression guards in `shared/ui/i18n.test.ts` and `shared/ui/design-rules.test.ts`
and re-verified all 11 live visual checks across Staff & Customer (`390×844`, `768×1024`, `1280×800`, `2560×1440`; Light &
Dark; English & Kurdish RTL: 11/11 PASS). Not checked on real hardware: physical iOS/Android devices, seated 4-tab Customer
`/table` live (account unseated), and live offline/shop-PC overlays.

2026-12-28 (Round 3 — Staff & Customer extreme/cliff-viewport production run): deep static breakpoint/modal audits plus live
browser sweeps across all Staff and Customer screens, modals, and sheets at `320×568`, `568×320`, `360×600`, `667×375`,
`768×1024`, `844×390`, `900×600`, `1024×768`, `1081×700`, `1200×600`, `1366×600`, and `2560×1440` in English (Dark) and
Kurdish (Light, RTL). Found and fixed across `shared/ui/`, `apps/customer/`, and `apps/staff/`: stamped `data-layout` on
portaled `Modal` and `Notifications` roots so phone/tablet touch CSS works inside all portals; compacted `Modal` (`<= 500px`),
`HelpPanel` docked phone sheet (`< 420px`), `TileStrip` (`<= 440px`), and `AppShell` phone chrome (`<= 440px`, capping
`.phoneHead` at `42dvh`); fixed `Notifications` phone gutter symmetry, dynamic bell top clearance over `OfflineStrap`,
unscaled LTR/RTL bloom origin, and wrapped button touch gaps; inverted `Choice` `.on .count` contrast (active Chat badge);
capped `QrCode` height at `44dvh` for landscape phone modals; added `@container (max-width: 720px)` padding/wrap adaptation
to `Table.module.css` (eliminating `1200×600` desktop split-pane table overflows on Staff `/menu/`, `/inventory/`,
`/suppliers/supplier/`, and `/logs/`); raised Staff tablet forced-rail threshold from `900px` to `1024px` (matching `auth-gate`
and replacing `@media (orientation: portrait)` detail columns on `floor`, `bill`, `inventory`) and improved `AppShell`
`toolsRow` wrapped-child measurement; unlocked `.detail`/`.bill` scrolling on tablet landscape (`844×390`, `<= 500px`) across
all 14 Staff split-pane modules, moved `MenuPhone` `SectionChips` inside `.listArea`, fixed Bill line-row badge wrapping,
Supplier short-height scroll & non-sticky phone `.finder` & Light hover, missing tablet/phone `touch` props across 10 Staff
controls, centered Staff Settings `.prefs` on ultrawide (`2560×1440`), fixed `Settings` skeleton jump, `Menu`/`Inventory`
empty centering, `Corrections` `.tabRow` gap & phone `.late` border, `OnlineOrders` `ApprovedDetail` hairline & `RejectModal`,
`Reports`/`Insights` `320px` card grid & edge-to-edge phone lists; on Customer fixed `844×390` Delivery `OrderCard`,
`568×320` Delivery `OrderSheet`, and `/orders/history` detail `.lines` collapse, `360×600` 2-column Cards grid, `1081–1160px`
tablet `.ctop` & `320px` `.bk` / bottom-tab wrapping, `Table` Bill zero-collapse & `People`/`Debts`/`History` narrow row
wrapping, vertical `SectionRail` cap scoping at `844×390`, `<Reveal>` row hairlines, shadow clipping, and touch-target gaps.
Added Round 3 regression guards in `shared/ui/design-rules.test.ts` and re-verified every fix live across Customer and Staff
(11/11 checks PASS: `0px` horizontal and table overflow, `0` clipping/overlap across `320×568`–`2560×1440` in EN Dark & KU
Light RTL). Not checked on real hardware: physical iOS/Android phones/tablets, seated 4-tab Customer `/table` live (account
currently unseated), and conditional offline/shop-PC overlays visually.

2026-12-28 (Round 2 — production readiness scan across all four apps: `shared/ui/`, Website, Admin, Customer, Staff): verified all
four production builds (`build:website`, `build:admin`, `build:staff`, `build:customer`), ran a deep static layout/token audit,
and swept all screens and interactive modals live in **Light theme**, **Kurdish (`ku`)**, and **Syriac (`syr`)** across
320×568, 360×600, 667×375, 768×1024, 900×768, 1200×700, and 1280×800. Found and fixed across 57 code files: synchronous `<html dir>`
update in `LanguageProvider` plus `ResizeObserver`/`MutationObserver` `layoutId` resets in `TileStrip`, `Choice`, and `AppShell`
so orange pills never stick on live LTR↔RTL switches or multi-row wrap resizes; `Skeleton` default fill switched to `--bg-canvas`
(with `--skeleton-fill: var(--bg-surface)` on Admin Overview's `--bg-canvas` count tiles) so Light-theme loading bars are no
longer invisible white-on-white; crisp borders/shadows added to `SearchField` `.wide`, `Table` `.pick`, and Light-theme cards/tiles/
tickets across Staff (`floor`, `bill`, `kitchen`, `dashboard`, `settings`, `customers`, `expenses`, `inventory`, `menu`, `supplier`);
unified `<select>` chrome (`appearance: none`, `::picker-icon { display: none }`, single Lucide chevron) across `Select`, `Table`,
`AppearanceCard`, and `PreferencesBar`; fixed `/bookings/` `667×375` empty-state clipping behind `.legend` (and compacted `.empty`/
`.legend` + `InstallGuide` banner on `<= 500px` heights across all Staff pages), `/suppliers/supplier/` `320×568` crushed `Edit`
button (`BackLink` shrink + `Button` `flex-shrink: 0`), Website `768–1024px` Kurdish top-bar `70px` specificity overflow, Customer
`320×568` order-sheet Back button mid-word wrap and `768×1024` `.ctop` touch gap, touch wrap row-gaps (16px/24px) across wrapped
buttons/radios/`AmountPad` currency codes, grid `grid-auto-rows: max-content` on scrollable modal/login grids, missed Staff
`.insetRow` wrapping, and invalid nested `<label>` on `supplier.lines.tsx`. Added regression guards in `shared/ui/design-rules.test.ts`
and re-verified every fix live across all four apps (`0` horizontal overflows, `0` overlaps/clipping, single clean select chevrons,
and clean LTR↔RTL pill tracking). Not checked: `scripts/ui-sweep.js` directly inside the built-in browser tool, conditional offline/
shop-pc overlays visually, and physical phones/tablets (e.g., iOS/Android font rendering and native keyboard behavior).

2026-12-28, full screen-size compatibility pass across all four apps (`shared/ui/`, Website, Admin, Customer, Staff — all 39 screens,
public and signed-in on the local dev servers against the development cloud database): bounding-box geometry and visual screenshots at
320×568, 360×600, 667×375, 768×500, 768×1024, 817×835, 844×390, 960×768, 1024×600, 1024×768, 1200×400, 1200×700, 1280×800 and
1920×1080 in English and Arabic RTL (plus Website Kurdish at 320×568). Fixed across shared UI and all four apps: RTL phone `HelpPanel`
full width, resize/rotation clamping and reduced-motion docking for `HelpPanel`/`Modal`, `AppShell` narrow/short landscape tablet
`84px` rail, `320px` `PreferencesBar`/segmented wrap, `Choice`/`Button`/`InstallGuide`/`OfflineScreen`/`Input`/`Select`/`PhotoEditor`/
`AmountPad`/`SearchField`/`Notifications`/`TileStrip`/`Table` narrow/short-viewport responsiveness, Admin `.group` list clipping and
`/settings/` self-querying `@container` & `768×500` vertical card overlap, Website `817–1024px` top bar overlap and `320px` Kurdish
phone bar/CTA, Customer `1200px` Account Theme row, `320px` Account row labels, `844×390` Account CSS Grid card overlap, `901–1016px`
tablet `.ctop`, `Places` `NowTop` & `Table` `waitGrid` vertical clipping/squashing, `MenuList` compact `n > 0` row and `844×390`
`OrderCard`, Staff `667×375` login/setup/unknown-address scroll, `320px` Inventory `-16px` margin, Bill/Kitchen/Floor/Dashboard/
Supplier/History/Menu/Reports/Insights/Online-orders/Printers/Settings narrow & short-screen layouts, and `84px` rail / `320px`
tab-bar mid-word wraps. Re-verified live across all 39/39 screens (Website, all 7 Admin routes, all 8 Customer routes including
`/riva-test`, `/riva-test/join/…`, `Places` `NowTop` while seated, and `/riva-test/table` across Menu/Bill/Gifts/Chat, plus all 23
Staff routes including `/setup/`, `/bill/?id=12128`, and `/suppliers/supplier/?id=5061`): zero horizontal overflows or overlaps left.
Not checked: Syriac by eye, light theme on every screen, `scripts/ui-sweep.js` directly (the built-in browser tool blocks arbitrary
in-page JS injection), conditional error/shop-pc overlays visually, and physical phones/tablets.

2026-12-23, the Bill's Close and Payment windows after a saved payment whose bill could not be read again: `ui-sweep.js` on a real
bill of the local test shop PC, the connection cut right after the save. Close window: 360×600, 375×667, 375×812, 390×844, 768×1024,
820×1180, 1024×768, 1180×820, 1280×800, 1366×600 and 1920×1080 in Arabic, and 360×600, 390×844, 768×1024, 1024×768, 1366×600 and
1920×1080 in English; Payment window: 360×600, 390×844, 768×1024, 1280×800 and 1366×600 in English (dark). Found and fixed: the
message pushed the number pad off a 390×844 phone, so the pad folds away while no money may be taken. Try again, and the connection
back by itself, both brought the new amount. Not checked: light theme, 430×932 and 1440×900, the Payment window in Arabic, a real phone.

2026-12-21, the shop computer app on the website's The apps and on the staff login page (owner): `ui-sweep.js` on both, the login's
Owner and Staff tabs signed out, at all 13 sizes of section 3, in English and Arabic (dark). Found and fixed: the new link squashed
the login's Owner / Staff switch on short screens (the card's rows now keep their height, the line under the switch steps aside
from 820px, the mark is smaller under 620px), and the theme switch stuck out of its card on a 360px phone. Not checked: the
code step and "Create your business" after this change, light theme, Syriac and Kurdish, a real phone.

2026-12-21, Download moved to fasolya.com's top bar, its window's bullets, and Settings' Download the app (owner): `ui-sweep.js`
on the website's Home, Price and Download window (the published version 1.0.0's three rows) and on Settings, General, signed in
as Riva's owner on the local development cloud, at all 13 sizes of section 3, in English and Arabic (dark). Found and fixed: the
top bar was 67px too wide at 768×1024 in English (then, by eye, its tabs lay over the logo: the sweep does not see that), and the window scrolled on a 390×844 phone. Left as designed: on short phones
the website's page scrolls under its fixed tab bar. Not checked: light theme, Syriac and Kurdish, a real phone.

2026-12-20, the customer app's place page shows only the place and its menu, compact list rows (owner): `ui-sweep.js` on
riva-test, signed out, list view, at 360×600, 375×667, 390×844, 430×932, 768×1024, 820×1180, 1024×768, 1180×820, 1280×800,
1366×600 and 1920×1080 in Arabic dark, and 360×600, 390×844, 768×1024, 1024×768, 1280×800, 1366×600, 1440×900 and 1920×1080 in
English (1440×900 light and dark): no fault. Sign in opened /login?next=/riva-test. Not checked: signed in (the order sliding in
after the first dish, the phone's order bar), since the agent cannot receive the login email code.
2026-12-13, the big photo window as big as its square photo (owner): `ui-sweep.js` on the staff Bill 12128 (rows and cards,
the photo window open from each) at 360×600, 390×844, 768×1024, 1024×768, 1180×820, 1366×600 and 1920×1080 in Arabic and
390×844, 1024×768 in English, and on the customer menu (riva-test) at 360×600, 375×667, 390×844, 768×1024, 1024×768,
1180×820, 1366×600, 1440×900 and 1920×1080 in Arabic: no fault; the photo is a square of 326 to 406px in a window 34px
wider, 372px at 1366×600. Not checked: light theme, the customer menu in English.

2026-12-14, the Bill's dishes: only + adds, a tap on the rest opens the photos (owner): `ui-sweep.js` on bill 12128 (Riva
Test Restaurant, table 15, one dish under Not sent yet), rows and cards, at 360×600, 390×844, 768×1024, 1024×768, 1366×600
and 1440×900 in Arabic: nothing found. + added one and the dish's name opened its photos. Not checked: English on screen
(only words changed), light theme.

2026-12-13, the Bill's list / cards switch and the big photo window, and the customer menu on the shared `PhotoSlides` and
`ViewSwitch` (owner): `ui-sweep.js` on bill 11072 (Riva Test Restaurant; Grilled chicken has 3 photos), rows and cards, each
with its photo window open, at 360×600, 375×667, 375×812, 390×844, 430×932, 768×1024, 820×1180, 1024×768, 1180×820,
1280×800, 1366×600, 1440×900 and 1920×1080 in Arabic, and 360×600, 375×667, 390×844, 768×1024, 1024×768, 1280×800,
1366×600 and 1920×1080 in English: no fault after the row's photo and dish taps were given 8px between them. The customer
menu (riva-test) in cards, rows and its big photos at 360×600, 390×844, 768×1024, 1024×768 and 1440×900, in Arabic: no
fault. Not checked: the customer menu in English (the account keeps Arabic; the shared parts' English words were checked on
the Bill), light theme, a real swipe by finger (Next and its dot were checked).

2026-12-13, the Bill's dish squares with their main photo (owner): `ui-sweep.js` on bill 11072 (Riva Test Restaurant, two
dishes with a photo, two without), signed in on the development cloud, at 360×600, 375×667, 375×812, 390×844, 430×932,
768×1024, 820×1180, 1024×768, 1180×820, 1280×800, 1366×600, 1440×900 and 1920×1080 in Arabic, and 360×600, 375×667, 390×844,
768×1024, 1024×768, 1366×600, 1440×900 and 1920×1080 in English: no fault; the photos fill their square, the others keep
their icon. Not checked: light theme, a photo whose file is gone (the icon stays, by onError), a hybrid shop PC's tablet.

2026-12-13, the customer's Place your photo (the shared photo editor, owner): `ui-sweep.js` on Account → Your photo → Choose
photo with a picked 900×1600 photo, both tabs (Looks, Adjust), signed in on the development cloud, at 360×600, 375×667,
375×812, 390×844, 430×932, 768×1024, 820×1180, 1024×768, 1180×820, 1280×800, 1366×600, 1440×900 and 1920×1080 in Arabic,
and 360×600, 375×667, 390×844, 768×1024, 1024×768, 1366×600, 1440×900 and 1920×1080 in English: no fault. Back returns to
Your photo. The sweep first reported the crop square as squashed by a tall photo (a crop on purpose); it now skips a box
holding a placed picture (data-rests-moved). Not saved (the account's own picture kept; saving is the same renderEdit the
Menu's check saved), not checked: light theme, a real finger's pinch.
2026-12-13, the Menu's photo editor (owner): `ui-sweep.js` on Add photo with a picked 1600×900 photo, both tabs (Looks,
Adjust), signed in on the development cloud, at 360×600, 375×667, 375×812, 390×844, 430×932, 768×1024, 820×1180, 1024×768,
1180×820, 1280×800, 1366×600 and 1920×1080 in Arabic, and 360×600, 375×667, 390×844, 768×1024, 1180×820, 1366×600 and
1920×1080 in English: no fault (at 360×600 and 375×667 the window scrolls inside itself, under 390×844 as rule 15 allows).
Turned, zoomed, dragged and saved one: a 450×450 WebP matching the preview; removed again. Not checked: light theme, a
real finger's pinch (pinch was not tried on a device), Safari before 18 (looks hidden).
2026-12-13, Settings tabs and the Menu's saved notes (owner): `ui-sweep.js` on Settings' four tabs (General, Preferences,
Currencies, Payments) and the Menu's Saved notes window (four notes, one in Arabic), signed in as Riva's owner on the local
development cloud, at 390×844, 768×1024, 1280×800 and 1920×1080, in English and Arabic: no fault. Not checked: dark theme.
2026-12-13, Kitchen sections (owner): `ui-sweep.js` on the Kitchen with five menu sections (made by the owner through
addSection) and two bills, signed in as Riva's owner on the local development cloud, with all sections and with one chosen, at
360×600, 390×844, 768×1024, 1024×768, 1280×800 and 1920×1080, in English and Arabic: no fault. Found and fixed by eye: on the
phone the chips ran off the edge ("Kitc…"); they wrapped onto a second row, then the owner chose one line that slides sideways
on every size, so the space goes to the tickets (the last chip may sit partly past the edge until the line is slid). Not
checked: dark theme.
2026-12-13, Pay a debt online (owner): `ui-sweep.js` on Account's Debts window and its Pay window (All of it, and A part with
its amount field), signed in as a customer with a 30,000 IQD debt confirmed at Riva Test on the development database (bill,
debt request, confirmation and split close made by the real functions, ZainCash switched on), at all 13 sizes of section 3, in
Arabic and English (dark): no fault. Found and fixed by eye: at 360×600 in English the window's Back ("Debts to confirm") left the
title two lines and broke the place's name mid-word; the window, which now also lists confirmed debts to pay, is called "Debts".
Then, once the cloud function was on the development project, at 390×844 in Arabic: 40,000 typed was refused in the window
("more than you still owe"); 10,000 opened ZainCash's test page (try 660, waiting, on the debt's customer); the address coming
back said "not confirmed yet" and cleaned itself, with 30,000 still owed. Not checked: paying on ZainCash's page, the sweep of
the refusal shown, light theme, Syriac and Kurdish, a real phone.

2026-12-13, Pay online (owner): `ui-sweep.js` on the table's Bill tab, its Pay online window and the window's Custom amount,
signed in as a customer seated at Riva's table 5 on the local development cloud (a bill made by the owner, ZainCash saved and switched
on by the real functions), at 360×600, 390×844, 768×1024, 1024×768, 1280×800 and 1920×1080, in English and Arabic: no fault. Found
and fixed by eye: the window opened on Pay mine at 0 IQD for a customer who ordered nothing from the phone; it now opens on Pay full.
Not checked: ZainCash's own page and the way back (needs the cloud function live), dark theme, Syriac and Kurdish, a real phone.

2026-12-13, Online payments (owner): `ui-sweep.js` on Settings → Business and on its ZainCash window, signed in with the owner's
username and password on the local development cloud (cloud/scripts/dev-setup.sh: Riva with a ZainCash account saved by the real
save_payment_gateway, Adam with none), at 360×600, 390×844, 768×1024, 820×1180, 1024×768, 1280×800, 1366×600 and 1920×1080, in
English and Arabic (light): no fault, after two fixes it found (Test connection and Change touched: the card's buttons now keep 8px;
the client id squeezed its label: it now sits under it). Not checked: the refused state's red line and Live by eye, dark theme,
Syriac and Kurdish, the hybrid view-only screen (kept on by viewOnlyOk, checked by view-only.test.ts), a real ZainCash answer (the
cloud function reaches ZainCash only once deployed), a real phone.

2026-12-12, fasolya.com's Privacy window (owner): `ui-sweep.js` on the website's Home and on the Privacy window opened by its
address (`#privacy`), at all 13 sizes of section 3, in English (light) and Arabic (light, the window also by eye at 390×844
dark): no fault. Not checked: the other three tabs (unchanged), Syriac and Kurdish, a real phone.

2026-12-12, Show in Google and other search engines (owner): `ui-sweep.js` on Settings → Business, signed in as Riva Test's
owner on the dev database, the switch turned on and off for real (the sitemap listed riva-test, then nobody; the place's page
lost and got back its noindex), at 360×600, 390×844, 768×1024, 1366×600 and 1920×1080 in English and 360×600, 390×844,
820×1180, 1024×768, 1280×800 and 1366×600 in Arabic: no fault. Not checked on screen: the hybrid view-only screen (the switch
stays on there by viewOnlyOk, checked by view-only.test.ts), the shop PC's address (the switch is not drawn there), dark theme.

2026-12-12, Face ID in one tap, nothing asked (owner): `ui-sweep.js` on Account and its Delete my account window, signed in as
a real Face ID account with no name made by `customer-signup` and `register_customer` on the dev database ("Add your name" on the
card, «احذف» / "Delete" to type, the wrong word's line), at 360×600, 375×667, 390×844, 768×1024, 1024×768, 1366×600 and
1440×900 in English and Arabic, then deleted for real by typing «احذف»; the login page at 360×600, 375×667, 390×844, 768×1024,
1024×768 and 1366×600 in both: no fault. Not checked on screen: the bell's debt card with "Add your name" (it needs a staff
debt request to a seated guest), the other checklist sizes, light theme, a real iPhone or Android (passkeys work only on
go.fasolya.com; the live test `passkey.int.test.ts` passed on the dev project with a software passkey).
2026-12-12, one Face ID button (owner): `ui-sweep.js` on the customer login (the first screen with its one button, the name step
of a new Face ID account with "Write your name." and with "Face ID sign-in is off right now", the login's help and the Face ID
button's help) at 360×600, 390×844, 768×1024, 1024×768, 1366×600 and 1920×1080 in English and Arabic, signed in as a real
login made by `customer-signup` on the dev database; "Have an account? Use your email" tried: it signs out and shows the first
screen. Found and fixed: with the error showing, the name step's card scrolled inside itself (14px on 390×844, 90px on
1366×600); the new-here line is now the subtitle, the link sits under Start, and the nickname's line steps aside under 700px.
Not checked: a real passkey saved at Start (the dev project has passkeys off), a real iPhone or Android, Syriac and Kurdish.
2026-12-12, Face ID sign-in (PASSKEY SIGN-UP RULE): `ui-sweep.js` on the customer login (email step, its Face ID error, the
name step of a Face ID account) and Account (the page, Face ID and fingerprint, Add email with its error, Delete my account
asking for the name) at 360×600, 375×667, 390×844, 768×1024, 820×1180, 1024×768, 1180×820, 1280×800, 1366×600, 1440×900 and
1920×1080 in English and Arabic, signed in on the dev database as an account made by the real `customer-signup` function and
deleted afterwards through Account. Found and fixed: "Sign in with Face ID or fingerprint" was wider than a 360 phone's card
(now "Use Face ID or fingerprint"); the name step's card sat in a squeezed second column (a stray `grid-area` copied from the
staff login, also with an email); Sign-in under the profile made Account scroll on 1366×600 and 1024×768 (now under For
orders). Not checked: the add-email code step (it needs a real email sent), a saved passkey's row and Remove (the dev
project has passkeys off), Syriac and Kurdish.
2026-12-11, design pass (staff boot placeholder, Dashboard's empty Latest changes, website touch sizes): `ui-sweep.js` on all 16
staff pages at 360×600, 390×844, 768×1024, 1024×768, 1280×800, 1366×600 and 1920×1080 in English, signed in on the dev cloud
database (the run caught the Floor's and Customers' `?` under the title at 768 and 1024 while their counts were still loading;
measured again once loaded: on the title line); the website's four tabs and the customer login and place page at the same
sizes (the place page also in Arabic, light and dark); the boot placeholder at 1440×900 dark, 820×1180, 390×844 and 360×600.
No fault left. Not run: windows, the Bill, the signed-in customer pages, Arabic on staff pages (the browser pane was hidden for
most of the run, so it went through a headless browser and frames).
2026-12-09, change on a debt payment (CHANGE GIVEN BACK RULE, 0258), on the dev database (Ali Test's bill 6369, 10,000 IQD
owed): `ui-sweep.js` at all 13 sizes in English and Arabic on the Customers page's Debt payment window, with 20,000 typed:
Cash shows "Give back 10,000 IQD", Card the "pays no more than is owed" line (the taller of the two, swept); no fault. Not
run this time: dark theme, Syriac and Kurdish, a saved payment with change on screen (the database tests cover it).
2026-12-08, several on the tab (SEVERAL ON THE TAB RULE, 0253), on the dev database with rows made through the app (bills
6349 and 6369 at table 15, closed on Omar and Ali): `ui-sweep.js` at all 13 sizes in English and Arabic on the Bill's Close
window (the "On their debt" list with two people and the New customer fields), and on Corrections' Money back (two people,
MORE_THAN_OWED shown), Items back (two people, "choose how many" shown) and Fix a payment (the debt list revealed, "write the
reason" shown): no fault. Found and fixed: a debt row below 0 read "Debt 500"; it now says "Off the debt" with the person's
name under it. Not run: Syriac and Kurdish (by rule), light theme.

2026-12-07, unslop pass (type scale, one section title, quiet buttons, Dashboard, customer Places title): `ui-sweep.js` on
every staff page (16) at 1280×800, 1024×768, 768×1024, 390×844 and 360×600, and the customer's Places, Orders, History,
Account and a place page at those sizes and 375×667, in English and Arabic, signed in on the dev database: no fault. Not
run this time: windows, the Bill (it needs a bill open), the other checklist sizes, dark theme.

2026-12-07, second run (what the first run below left out, on the dev cloud database, rows made through the app): staff pages and
windows in Syriac and Kurdish; the customer table page (Julian seated at table 15) on its four tabs at all 13 sizes in English and
Arabic, and its Invite, Leave, Make a wish and scan windows at 360×600, 390×844, 768×1024, 1180×820 and 1440×900 in Arabic; a stock
product added in Menu and received on a supplier invoice, then the invoice's Pay, Discount and Receive stock and Inventory's batch
windows (correct, out of stock, remove), a recorded loss and Made here at those five sizes in English (invoice) and Arabic; Kitchen with
a real ticket (two grilled chickens from table 15) at all 13 sizes in Arabic; every staff page with its data failing to load, at
1440×900 and 390×844 in Arabic. Found and fixed: Send on the Bill showed nothing when the database refused (COST_MISSING, a dish with no
kitchen cost) and had no words for it; App orders had none for three codes of approval; a call the database stopped for running too
long said "Something went wrong" (now TIMEOUT, whose words no longer blame the internet); Inventory's failed list pushed its count line
44px under a large screen; the scan window's camera box was a white square in the dark theme; the Receive stock window waited forever
when its list could not load. The sweep itself now measures the front window when one opens from another (it measured none before).
Not checked: the camera live (the test browser has none), Gift and Block (they need a second customer), a count of exactly one reads
"1 tickets" in every language (a plural form for the count lines, offered as its own task), a real phone.

2026-12-07 (the whole customer app signed in, and every staff page signed in as Riva Test's owner, on the dev cloud database):
customer Places, Orders, History, Account and a business page at all 13 sizes of section 3 in English, Arabic, Syriac and Kurdish;
its windows (Account's eight and the ones inside them, a dish's note, the order's phone and address) at 360×600, 390×844, 820×1180
and 1280×800 in English and Arabic; light theme by eye. All 16 staff pages at all 13 sizes in English and Arabic (the owner's account
set to Arabic for it, then back to English), and their add and change windows (menu, expenses, suppliers, staff, settings, floor,
bookings, customers) at 390×844, 820×1180 and 1280×800 in both. Found and fixed: Syriac's long tab names pushed the customer's `?` off
an upright tablet; the staff top bar swapped without end between one line and two (Arabic, 820). Not checked: the customer table
page and its windows (needs a seat at a table), the scan window (asks for the camera), Inventory's windows (no stock in that business),
Kitchen with tickets, staff pages in Syriac and Kurdish, a real phone.

2026-12-06 (staff Printers page: the bills printer's switch; Bill page: Print the bill or receipt; the "Printer problem" line for a
bill, BILL PRINT RULE): the staff dev server on the local copy of the cloud database, Riva's owner signed in, the printers and bill 1 on
table 5 made through the real functions. Printers (Counter picked, prints bills): all 13 sizes of section 3, English and Arabic, and the
phone's printer detail. Bill page: all 13 sizes, English and Arabic. `scripts/ui-sweep.js` found nothing, apart from the "Printer
problem" line caught while it slid in (clean once still) and at 360×600 English two dish cards inside the scrolling menu running under
the floating Send bar (rows hidden inside the scrolling part). Done on screen: the switch on (toast; the row says "Network · Bills"; the
database row set), Print on an open bill (toast, the wait and a Log row set), the "Printer problem" line naming the bill. Not checked:
Print on a closed bill on screen (tested in sql_test and bills.int.test.ts), Kurdish and Syriac by eye, a real printer.

2026-12-05 (staff Bill's Close window and the customer's bell card: a debt asked before it exists, DEBT CONFIRMED FIRST RULE): both
dev servers on the local copy of the cloud database, Riva's waiter and Sara signed in, Sara joined tables 5 and 77 by their QR links,
every bill, request and answer made through the real functions. The Close window with guests at the table: all 13 sizes of section 3 in
English, and 1024×768, 1366×600, 768×1024, 390×844, 360×600 in Arabic. The bell card (no phone, two phones): 390×844, 360×600 and
1024×768, English and Arabic. `scripts/ui-sweep.js` found nothing; its two "touch" lines in the Close window were rows hidden inside the
scrolling list (their boxes checked against the list). Done on screen: the guest by nickname with no phone; Close before asking; Ask; the
card with no phone ("Add a phone" opens Account); with two phones, the second chosen; the staff row picking up Confirmed (name and phone)
and Denied within 10 s; ✕ on a denied request; the bill closed on the debt, and another paid in cash. Fixed: the card said "Add a phone"
while two phones were listed (the phones arrived after the card first showed); the Close window's body scrolled 100px at 390×844 with
guests (the two lists now share the room). Not checked: Kurdish and Syriac by eye, a real phone, a hybrid shop PC by screen.

2026-12-04 (staff app, Settings: "Go back to the cloud"; the setup page with a full disk): the staff dev server on the development copy of
the cloud database, a new owner signed up by email code, a PC approved and the switch going on, all through the real functions (the page
view only). All 13 sizes of section 3, English light and Arabic dark: the Business part, the new window, and the window with an error.
`scripts/ui-sweep.js` found nothing. Done on screen: a login over 10 minutes old (sign in again); going back, after which the card says "The
cloud" and the page is no longer view only; pressed after another device had already stopped the switch. The setup page, its answer set in
the test browser (a full disk, the copy at 40%): 360×600, 390×844, 820×1180, 1280×800, 1366×600, English, Arabic and Kurdish, nothing
scrolls. Not checked: the window in Kurdish and Syriac by eye, a real tablet, a real shop PC with a full disk.

2026-12-04 (customer app: six faults of the review fixed): the dev server on a local copy of the cloud database, three customers signed
up by email code, two seated at tables A5 and B5, every row made through the real functions, calls slowed or cut one at a time. All 13
sizes of section 3, Arabic and English: a place with no dishes, the menu on its way, the table page's logo while its place is read,
joining a table of a place that has not paid, and the table's Menu, Gifts and Chat. `scripts/ui-sweep.js` found nothing (the install banner
opening was caught twice at height 0 in the first round; Chat in Arabic was still moving at 1280, 1440 and 1920, so not measured there).
Done on screen: the right code with its answer lost, then Log in again; a place that has paid again; Lana at "B5" on Gifts and Chat; Sara
with one alert logs out and Omar logs in on the same page with his own alerts not readable: his bell is empty. Not checked: Kurdish and
Syriac by eye, a real phone, live updates (the copy has none; closing a late connection is tested in `alerts.keep.test.ts`).

2026-12-04 (staff app, "Could not check your sign-in"): the staff dev server on the development copy of the cloud database, signed in as
Riva's waiter and as Riva's owner, its calls cut or answered with CLOUD_UNREACHABLE (the longest words). The page in dark and light, its
help window and the window's button list in light: all 13 sizes of section 3, Arabic and English; a look at 375×812 Arabic, 820×1180
Kurdish and 1280×800 English. `scripts/ui-sweep.js` found nothing (with the help window open the turned `?` counts as moving: it was put
straight to measure). Done on screen: Try again; it goes on by itself to the page asked for; Log in again; an owner's login an hour old
with no internet; Log out with no internet (the login is gone from the browser); a login link leading to another site goes to the home
page. Fixed: the business's square was blank while no business is known (now the app's name). Not checked: Syriac, a real shop PC
restarting, a real tablet, light on a phone by eye.

2026-12-04 (customer app, the faults found by the review): the built pages on the development copy of the cloud database, signed in
with a new account at a table, two others at other tables, every order, chat and approval made through the real functions; calls
cut one at a time to see each failure. All 13 sizes of section 3, Arabic and English, dark theme: the table page (Menu not taking
orders, Bill, Chat, an open chat; its menu, its bill and its place not read), the place page (not taking orders, its menu and itself
not read), Orders, and "Your sign-in could not be checked"; the table's Gifts, Account, History and Places in English. `scripts/ui-sweep.js` found
the rows of Account's lists (they touch as built) and the empty room lists keep for a card's shadow. Done on screen: Accept in the
bell opens that chat, also with another one open; each chat keeps its own messages and half-written text; a message that did not go
out comes back into the box; Try again on each failure; search by city in English and Arabic; Scan with the camera blocked, and
allowed only after it was closed; log out with no internet. Fixed: "Open to chat" lost 8px at 360×600; Orders on a large screen
wrote "SentWaiting for…" with no break. Not checked: light theme (one look at the place page at 1280×800), Kurdish and Syriac, a
real phone and its camera, live updates (the copy has none), "More" on Places failing (it needs over 30 places).

2026-12-03 (staff app, the setup page when the new version cannot be saved): the plain staff dev server, the PC's answers set in the
test browser (UPDATE_NOT_SAVED, the longest words), in the four languages, dark: 360×600, 375×667, 1280×800, 1366×600, and before
the "Looking…" line was taken away (so with more on the page) 390×844, 820×1180, 1024×768. `scripts/ui-sweep.js` found nothing but the
appearance switch's segments, which touch as built; on screens under 700px high the card scrolls up to 83px inside itself. Not
checked: Settings' card with the two new messages (its line is the one already there, the words no longer than the others), light theme.

2026-12-03 (staff app, the setup page when the answer to its request is lost): the real PC program with the built app, a test
database, the development cloud behind a connection cut for 20 seconds just after the request was saved, the owner approving
meanwhile. The page said the cloud can't be reached and went on to "Approved" by itself after 61 seconds; what was typed stayed
while the page reads the PC every 3 seconds. Nothing drawn changed, so the sizes of the asking form are those of the run below.

2026-12-03 (staff app, the setup page's Update now on a PC too old to copy the business): the real PC program with the built app, a
test database, the development cloud one column ahead and a stand-in release site with a signed version. "Version 1.4.0 is ready"
with its button: all 13 sizes of section 3, Arabic and English, plus Kurdish and Syriac at 360×600, 390×844, 820×1180, 1280×800 and
1366×600; the tablet's words: 360×600, 820×1180 and 1366×600 in the four languages; dark. `scripts/ui-sweep.js` found nothing but the
appearance switch's segments, which touch as built; at 360×600 the card scrolls up to 14px inside itself. Tapped on screen: the PC
restarted, the copy went on and the page said Ready. Fixed: the stopped copy still said "Working out the time left…". Not checked:
light theme, a refused tap (NO_UPDATE) on screen, the launcher itself (a stand-in started the version), a real PC.

2026-12-03 (staff app, the setup page's asking form with "no internet"): the real PC program with the built app and no cloud to
reach. All 13 sizes of section 3, Arabic and English, dark theme. `scripts/ui-sweep.js` found only the three parts of the theme
switch, which touch by design. Fixed: at 1366×600 and on the two shortest phones the message was below the fold. At 360×600 in
English its box still ends 21px lower inside the card's own scroll; every word is in view. Not checked: light theme, Kurdish, Syriac.

2026-12-03 (staff app, a downloaded shop PC version waits for the owner): the real PC program with the built app and a test
database, signed in as the owner, a stand-in release site with signed versions. The line "Version 1.4.0 is downloaded" on
Settings, its Business part and the Update now window: all 13 sizes of section 3, Arabic and English. The red line of a withdrawn
version, the same three: 360×600, 390×844, 820×1180, 1280×800 and 1366×600 in the four languages. Dark theme.
`scripts/ui-sweep.js` found nothing. Fixed: icons beside long words were squashed (16px to 9px on a phone): the shared `Icon`
never shrinks now; the sweep took an open window's veil for "still moving" and so measured no window: it leaves it out now.
Not checked: light theme, the real release files, an install on a real PC.

2026-12-03 (staff app, Printers: names, paper, Print test): the real PC program with the built app and the development database,
signed in as the owner, three stand-in printers. The list, a printer with no name, a named one and the name window with its
error: all 13 sizes of section 3, Arabic and English, plus Kurdish and Syriac in dark at 360×600, 820×1180, 1280×800 and
1366×600; a printer switched off, the forget window, "could not look" and the cloud address's page: 360×600, 390×844, 820×1180,
1280×800 and 1366×600 in the four languages. `scripts/ui-sweep.js` found nothing. Naming, a name taken, a section on and off,
Print test on a printer that is on and one that is off, Look again and Forget it were done on screen. Not checked: a real
printer, the cloud address itself (its page was shown on the PC), a hybrid business on it (view only).

2026-12-02 (staff app, "Check now" on the setup page): the real PC program with the built app and a test database, a stand-in
cloud whose owner had not switched, had switched, or did not answer. The "not yet" line shown: all 13 sizes of section 3,
Arabic and English, plus Kurdish and Syriac at 360×600, 390×844, 820×1180, 1280×800 and 1366×600; `scripts/ui-sweep.js` found
nothing but the appearance switch's segments, which touch as built. No internet: 390×844 Arabic, light. Switched: the page went
on to the copy. Not checked: a real PC, the network choice open beside the "not yet" line.

2026-12-02 (staff app, "This shop PC's clock is wrong"): the real PC program with the built app and a test database, signed in
as the owner, a stand-in cloud 90 minutes ahead. The owner's line on the Dashboard: all 13 sizes of section 3, Arabic and
English, plus Kurdish and Syriac at 360×600, 820×1180 and 1280×800; the setup page's message: 360×600, 390×844, 820×1180,
1280×800, 1366×600 in the four languages; dark. `scripts/ui-sweep.js` found nothing but the appearance switch's segments,
which touch as built. The clock put right: the line left by itself. Not checked: light, the other pages (the same line in
the shared shell), a real PC with a wrong date.

2026-12-02 (staff app, the shop PC after the move back to the cloud): the PC program with the built app, the cloud and the
move's answers set for the check. The "Log in again" card: the four languages at 360×600, 820×1180 and 1280×800, dark. The
setup page with Start again open, in its worst state (old copy refused, two networks): 375×667, 390×844, 820×1180, 1024×768,
1280×800. `scripts/ui-sweep.js` found nothing but the appearance switch's segments, which touch as built; at 360×600 and
1366×600 the card scrolls up to 30px inside itself with the form open. Not checked: real tablets, Settings' Move back
to the cloud window with its new words (text only, same parts).

2026-12-02 (staff app, the shop PC's setup page, Which network): the plain staff dev server, the PC's answers set in the test
browser (a PC with two cards, a hidden one listed first), Ready and Approved, each of its states: the question, the card
gone (INVALID_VALUE), chosen, Change, and a tablet without a login (LOGIN_AGAIN); `scripts/ui-sweep.js` at all 13 sizes of
section 3, Arabic dark and English light: nothing found but the appearance switch's segments, which touch as built. Not
checked: a real PC with several cards (Windows with WSL), the page on the PC's own localhost.

2026-12-02 (staff app, the error page): a production build (plain files), with a page made to crash for the check
(removed after), opened without a login so it showed without a business; `scripts/ui-sweep.js` at all 13 sizes of section
3, English and Arabic: nothing found, and the message with Try again was on screen at every size, the side menu (the
phone's tab bar) still there. Not checked: signed in (the user card and the business's name), the crash of the whole app
(`global-error.tsx`), which no page can cause on purpose; dark theme.

2026-12-02 (customer app, every page): signed in, seated at Meeting Point on the development database, the browser shown,
`scripts/ui-sweep.js` (with its "still moving" check) on Places, a place's page, the table's Menu, Bill, Gifts and Chat,
Orders, History and Account, at all 13 sizes of section 3, Arabic and English, each page measured once it had settled.
Clean everywhere but two reports, both checked by hand and not faults: Places' "All places" list starts 10px higher than
it shows (its room for a card's hover shadow; the title's words end 10px above the first card), and Account's Language,
Notifications and Install app are rows of one list that sit together (the script counts the Notifications row's switch as
a button of its own). Not checked: signed out (the login and the signed-out tabs), the join link, every window, dark theme.

2026-12-02 (customer app, "Open to chat" on the table's Chat tab): signed in, seated at Meeting Point on the development
database, the Chat tab at all 13 sizes of section 3, Arabic and English, `scripts/ui-sweep.js`: nothing from the new row.
Turned off, it stayed off after a reload (saved on the account), then on again. The sweep also reported, on every page,
the page 8px over the phone's tab bar and the frame 6-8px taller than a tablet's or computer's screen: not faults. The
page's entrance (it slides up 8px as it fades in, customer-shell.tsx `enter`) was frozen at its start, because the test
browser's pane was hidden (measured: the page at `translateY(8px)`, opacity 0). Once it runs, the page ends exactly at the tab
bar and the frame fits the screen. Not checked: dark theme; the "Your chat is off" message on the tab (needs a second
customer to ask).

2026-12-02 (customer app, the error page and "New version ready"): a production build (`next start`), signed out, with a
page made to crash for the check (removed after) and a newer `/version.json` served; `scripts/ui-sweep.js` on the crashed
page and on Orders with the notice, at all 13 sizes of section 3, English and Arabic: nothing found, and each state was on
screen at every size. Not checked: the crash of the whole app (`global-error.tsx`), which no page can cause on purpose;
signed in; dark theme in the headless browser.

2026-12-01 (customer app, delivery phone and address chosen by the customer): signed in with a real account, a place's order
on Delivery: the Phone and Address rows ("Choose…" until picked; Place order stays off), the phone window (empty, then with
the saved number), the address window, and its city list once a city is typed. `scripts/ui-sweep.js` in each state at all 13
sizes of section 3, Arabic and English: nothing found once each sheet had settled (a sheet measured mid-slide shows 8px of
squash). Fixed: a chosen phone number sat at the far end of its row in Arabic; it now sits under "Phone", digits in order
(`<bdi>`). Not checked: dark theme with the account signed in (the account's own theme wins over the device's), and the
dish photos for visitors on screen, since the development database has no product photo yet.

2026-12-01 (customer app, a dish's note for the kitchen): a place's page with the order open and its note window open,
`scripts/ui-sweep.js` at all 13 sizes of section 3, English in light and Arabic in dark: nothing found (the 360×600 window
measured mid-opening once; after it settles, Save ends at 588 of 600). A long Arabic note wraps under its dish in the order,
and in English it runs right to left (`dir="auto"`). Not checked: the table page's Menu tab and the notes under waiting
orders on Orders and the table page, which need a signed-in customer (the login code goes to email); they reuse the same
order card and the same grey line.

2026-11-30 (customer app, rules 14, 19, 20, 21): every page (Places, a place, the table's Menu, Bill, Gifts and Chat,
Orders, History, Account) measured at 360×640, 390×844, 820×1180, 1180×820, 1280×800, 1440×900 and 1920×1080 (Arabic) for
cut text, spills, gaps under 8px, rows of mixed heights, icons out of scale and touch areas that meet, and looked at on
iPhone, iPad and MacBook. Fixed: chips 6px apart (now 8); buttons inside rows were 48px blocks (now their normal size with
an invisible 48px touch); a dish's + had its shadow cut by the phone's list edge; "Nothing on its way" floated with no
title; an ended order said its reason twice; the phone's chip rows slid sideways with a chip half cut at the edge (now
they wrap, owner's choice). Not checked: the login (signed in), light theme, Syriac and Kurdish.
2026-11-30 (customer app, hover): every card that lifts (what is happening now, places, dishes) checked on Places,
Orders, History, Account, a place and its table at 1440×900, 1280×800, 1180×820, 1024×768 and 820×1180 (Arabic): the room
its lifted shadow needs is inside every box that clips it, no page scroll; the hovered "You're at" card screenshotted
whole. Touch probes on tablet and phone (360×640, 390×844, 430×932): no overlaps, every page fits. Fixed from it on the
phone: the Places search sits 3px further from the chips, and a place's title starts 4px lower, so the pin star's touch
(48px, beside and below it) no longer meets the scan button's. Not checked: light theme, Syriac, Kurdish.
2026-11-29 (customer app, full scan): every page (Places, a place, the table's Menu, Bill, Gifts and Chat, Orders,
History, Account) measured with 40 extra rows in every list at 360×600, 390×844, 430×932, 768×1024, 820×1180, 1180×820,
1280×800, 1366×600 and 1920×1080 (Arabic): no page scroll, nothing sideways, nothing cut. Touch tested by tapping 23px
around every small button on phone and tablet: all reach their button, except the place page's star, whose own box sits
3px under the scan button. Fixed from it: every touch target under 48px on phone and tablet.

2026-11-29 (every customer page per device): Orders, History, the table's Bill, Gifts and Chat as card grids on the
iPad and the Mac, the Bill tab in two columns; parked/apple-design/customer.html draws the Mac sidebar. Seen by eye with
copied rows at 1440×900, 1180×820 and 820×1180 (Arabic); measured with 40 extra rows in every list at 360×600, 390×844,
820×1180, 1180×820, 1366×600, 1440×900 and 1920×1080: no page scroll, nothing sideways, nothing cut. Not done: Syriac and
Kurdish by eye; History with real visits (none in the data).

2026-11-29 (the customer app as Apple apps): the large screen as a Mac app (sidebar, toolbar, inspector), the tablet's
floating tabs and the phone's tab bar kept. Seen by eye at 1440×900 (Arabic light; English dark), the sidebar collapsed
and opened (remembered after a reload); every page measured with 40 extra rows in each list at 1200×800, 1280×800,
1366×600, 1440×900 and 1920×1080, 1024×768, 768×1024, 390×844 and 360×600 in English and Arabic: no page scroll, nothing
sideways, nothing cut. Fixed from it: Places' empty "Your orders" pane (now shown only with something in it); Orders
hid today's ended orders under the empty picture. Not done: parked/apple-design/customer.html still draws the old top
tabs on large screens; Syriac and Kurdish by eye.

2026-11-29 (redesign of Account, Places' seat card): Account re-laid out per screen (profile card with Your data at the
start and two group cards beside them on large screens; two cards over Your data on an upright tablet; the list on the
phone); Places' "You're at" card sits in the place cards' grid. Seen by eye at 1920×1080, 1440×900, 1280×800, 1024×768,
768×1024 and 390×844 (Arabic; 1280×800 in English) and measured on every page at 360×600, 390×844, 768×1024, 820×1180,
1024×768, 1366×600 and 1920×1080: no page scroll, nothing sideways, nothing cut.

2026-11-29 (later), the customer app across the whole screen, only lists scrolling: every page (Places, a place's menu,
the table's Menu, Bill, Gifts and Chat tabs, Orders, History, Account) with 40 extra rows forced into every list, at
360×600, 375×667, 390×844, 768×1024, 820×1180, 1024×768, 1180×820, 1280×800, 1366×600, 1440×900 and 1920×1080 in
English and Arabic: the page body never scrolls, nothing sideways, nothing cut; each list scrolls inside itself.

2026-11-29, the customer app (go.fasolya.com) on the development database, signed in: Places, a place's menu, the table
page (Menu tab), Orders, History and Account measured at all 12 sizes of section 3 in Arabic, and at 360×600, 390×844,
768×1024, 1024×768, 1366×600 and 1920×1080 in English: no page scroll, no sideways scroll, nothing cut. Fixed from it: the
page capped at 1240px (1920 screens empty at the sides); the 350px order card leaving an upright tablet's menu 170px; the
Places chips cut beside the card; Account one narrow column that ran off a 1024×768 tablet, a 1366×600 laptop and a
390×844 phone. Account still scrolls inside itself on phones under 390×844 (allowed). Not checked: dark theme, Syriac and
Kurdish by eye, the Bill, Gifts and Chat tabs with real people at the table, a refused order (none in the data).

2026-11-27, the new look "Apple-like + Blanc menu" on every page (pretend data): all 16 signed-in pages measured at
360×640, 390×844, 820×1180, 1180×820, 1280×720 and 1440×900 in English, and 390×844 and 1280×720 in Arabic: no page
scroll, no sideways scroll on any of them. Seen by eye: every page on the large screen (light), the login, the user card's
window, Floor, Bill, Menu and Kitchen on the phone (light), Inventory and Kitchen on an upright tablet in Arabic and dark.
Fixed from it: names under the rail's icons overlapped (grid rows now fit their content); grey gaps between the parts of
Suppliers, Online orders (tablet) and the design pages. Not checked: Syriac and Kurdish by eye, every window (modal) one
by one, landscape tablet in dark.

2026-11-27, Dashboard and Activity log: on the real development database every card matched the data (sales 39.20, drawer
52.70, customers 9.00, suppliers 8.75, 37 changes) and the log read each change plainly; on pretend data both pages
scanned at 360×640, 390×844, 820×1180, 1180×820, 1280×720, 1440×900 (English) and 390×844, 1280×720 (Arabic): no page
scroll, no sideways scroll, nothing cut; the phone's cards were fixed to keep titles and numbers whole.

2026-11-27, the real development database (owner signed in, business "Meeting Point", in Chrome): every write tried and
saved: a table; two products; a bill (send, 10% discount, card payment, kitchen ready, close with cash and change); a
takeaway closed on a new customer's debt and the debt part-paid; a supplier, an invoice, stock received, an invoice
payment (its batch cost read through read_costs); stock out, its cancel, a batch correction; a kind of expense, cash put
in, a cash expense; a staff member added (a weak password refused), given permissions and removed; a currency and its rate;
Reports and Online orders read. Every total matched by hand (drawer 52.70, owed to suppliers 8.75, by customers 9.00).
Fixed from it: an empty bill counted as a sale; a batch's invoice shown by its row id; the owner's row without a name.
Not tried there: cancel a line, cancel a payment, write-offs, deleting a batch or a currency, closing the business.

2026-11-27, every restaurant page (Floor, Bill, Kitchen, Online orders, Menu, Customers, Suppliers, Inventory, Expenses,
Staff, Reports, Settings), in the app's built-in browser on pretend data (`npm run dev:staff:mock`):
- Done and passing: section 1 (317 tests); a scan of all 12 pages at 360×640, 390×844, 820×1180, 1180×820, 1280×720 and
  1440×900 in English, and at 390×844 and 1280×720 in Arabic: page height = window, no sideways scroll, no cut text (the
  scan found one, the side menu's "Signed in as the owner", now wrapping). Every window of Bill, Customers, Suppliers,
  Inventory, Expenses, Staff and Settings opened and measured at 390×844 and 1440×900: no window body scrolls except the
  23 permission switches on a phone. Real flows tried: send dishes, close a bill on a customer's debt, a debt payment,
  receive stock, an expense, a dish marked ready.
- Not done: dark themes and Syriac / Kurdish on these pages (the contrast check and the key check pass); the real
  development database (needs the owner's login); a native speaker reading Syriac and Kurdish.

2026-11-27, Menu page, in the app's built-in browser on pretend data (`npm run dev:staff:mock`):
- Done and passing: section 1 (131 tests); every size of section 3 with a product open (1920×1080, 1440×900, 1366×600,
  1280×800, 1180×820, 820×1180, 390×844, 360×600): page height = window, nothing past the bottom, nothing cut (a scan
  found no cut text); English and Arabic, light and dark; add (empty name refused; Arabic digits read), save, sold-now
  switch, edit section (Remove off while it holds products), remove a product.
- Not done: the real development database (needs the owner's login); Syriac and Kurdish read by a native speaker.

2026-11-26, in the app's built-in browser (Chrome engine), on the Design, Motion and Online orders pages:
- Done and passing: section 1; section 2 except a live device dark-mode switch; section 3 at 375×812, 820×1180,
  1024×768, 1180×820, 1400×900, 1440×900 and 1000×540; section 4 in English and Arabic; the reduce-animations switch;
  Escape and focus return; keyboard Tab with a visible focus ring; every button, link and field has a name (a scan of
  Online orders found none without one); double tap; the error messages of Online orders on pretend data.
- Not done yet (needs real devices or people): Syriac and Kurdish on real devices and by a native speaker; a low-end
  tablet; screen readers; 200% zoom; offline and slow network (they need the real database adapter).

2026-11-28, the product website fasolya.com (`apps/website/app/restaurant/`):
- Done and passing: section 1; every size of section 3 (360×600 to 1920×1080, 13 sizes) in English, Arabic, Kurdish and
  Syriac, every part (Home, the four feature groups, The apps, Price): page height = window, no sideways scroll, nothing
  past the bottom, no cut label, no part scrolling at 390×844 and up (smaller phones scroll inside the part only). Seen
  by eye: Home and Features at 1440×900 in Arabic, The apps and Price on an upright tablet in English, Features in Arabic
  and Price in English on a 390×844 phone (light). Fixed from it: group names cut on small phones and the upright tablet;
  Price 23px too tall on a 390×844 phone; the app and price cards stretched over an empty middle on a tall tablet.
- Not done yet: dark theme by eye; the theme-and-language window and the phone's feature sheet by eye; the help window;
  reduce animations; keyboard and screen readers; Syriac and Kurdish read by a native speaker.
