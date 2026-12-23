# Customer app (`apps/customer/`, go.fasolya.com)

The customer app, built exactly as designed in `parked/apple-design/customer.html`, layout **Fresh** (owner, 2026-11-27).
It runs as a Next.js server on the cloud only (CLAUDE.md section 2, How each app is served) and talks only to the
cloud: reads straight from Supabase, every write through the customer cloud API (`cloud/functions/customer-api`,
WHO LOGS A FAILED ACTION). Why: a failed write must be logged for the developer, and the phone may not write that log.
Every answer carries the security headers (`next.config.ts`; CLAUDE.md section 2, SECURITY HEADERS RULE): no other site may show
the app inside its own page; the camera (a table's QR code) and the location (near me) work only for the app itself.

**The frame** (`app/customer-shell.tsx`): a white page, never the staff side menu. Why: a customer must never feel they
opened a tool for staff.
- Phone: the large title and the page's buttons (the `?` last) on one row (owner, 2026-12-08: no empty row above the
  title); opened from another page, Back takes the title's place there and the title sits under it; then the page's tools, the page scrolling inside
  itself, its floating bar, and a floating tab bar with Places, Orders, History, Account, the open one on a solid orange
  pill; Install app sits beside the `?` while the app is not installed (owner, 2026-12-20, as the tablet and the large
  screen: an orange icon alone was hard to see, and installing hid in Account).
- Large screen (desktop, 1200px+), as a Mac app (owner, 2026-11-29: "as if designed by Apple", the Mac sidebar
  chosen over the top tabs): the sidebar in the system grey (Fasolya, Places, Orders, History, Account, the customer's
  picture, name and email at its foot), its three groups split by lines, the open page a solid orange row, and "Install
  app" in its foot above the customer while the app is not installed (owner, 2026-12-20; why: with the light tint and
  hairlines of the dark theme nobody could see which page was open or where the groups ended, and installing hid in
  Account), collapsing to its icons when Fasolya's row is tapped, its chevrons saying which way, as the staff app's initials do
  (owner, 2026-12-20; why: a lone panel icon at the start of the toolbar confused people) (remembered on the device, `fasolya:customer-sidebar`); a toolbar (Back, the page's large title and its line, the
  page's tools, scan, the bell, the `?` last: owner, 2026-12-20, the title on its own row under them looked misplaced); the
  page under it; the detail as an inspector at the end, full height, split off by
  a hairline (300–380px). Why: a Mac user finds sections in a sidebar, and an inspector uses the height a floating card
  left empty.
- Tablet, as iPadOS draws it: a top bar (Fasolya, the four tabs floating in a pill, the open one solid orange, the page's
  tools, Install app while the app is not installed, the customer's picture, the `?` last; owner, 2026-12-20, as the large
  screen's sidebar: the grey open tab was hard to see in dark and installing hid in Account), the page across the whole width and height of the screen, the detail as a floating card
  beside it (28% of the width, 280–400px). Why: at 1240px a 1920 screen had 340px empty on each side, and a fixed 350px card left an upright tablet's
  menu 170px wide. The page is a container: its parts follow the room left beside the card.
- **The top bar stays still (owner, 2026-11-29):** three zones (brand, the tabs, the page's tools and buttons) with the two
  sides always equal, so the tabs sit in the same place on every page; on a tablet the Places search sits under the
  title, where the top bar has no room for it. On an upright tablet a side never gets less than its own buttons need
  (2026-12-07): Syriac's long tab names left the tools 146px for 178px and the `?` fell off the screen; the tabs then sit a
  little off centre, the same on every page. The bell keeps its last count while a new page reads it again, and a
  restaurant's table page, once checked, opens at once. Why: the tabs slid as the end of the bar changed width (a search
  on Places, none elsewhere), and the bell's count went out and came back on every page change.
- **48px under a finger (2026-11-29):** on a phone and a tablet every button and link takes a 48px touch, as the rules
  ask (Apple's own minimum is 44): a window's footer and a page's main action use the shared Button's large touch
  size, while a button inside a row or a card keeps its normal look in proportion to its row and takes its 48px touch
  invisibly (customer `ui.tsx`; STRICT SCREEN RULES 21, owner 2026-11-30: "Open" in a chat row was a 48px block), the phone's tabs as
  tall as the tab bar, and scan, the bell, the `?`, Back, the chips, the switches, the pin star, an order's − and + (2026-12-01) and the tablet's top bar
  keep their look but take a larger invisible touch area, spaced so no two areas cover each other. (2026-11-30: the Places
  search moved 3px from the chips, and a place's title starts 4px lower, so its pin star's touch clears scan's.) Why: a scan measured
  scan, the bell and the `?` at 32×30, Back at 22 tall and the switches at 27, too small for a finger.
- **Only lists scroll (owner, 2026-11-29):** the page body is a column; titles, cards, totals and buttons always stay in
  view, and each list (places, dishes, sections, your orders at a table, the bill's dishes, wishes, people, orders,
  visits, Account's rows) shrinks to the room left and scrolls inside itself (`ui.list`, `ui.stack` in ui.module.css).
  Why: the whole page scrolled as one block, so the bill's total or the Place order button could sit below the fold
  and the customer had to scroll to find them. Checked with 40 extra rows forced into every list at every size.
- **A lifted card is never cut (owner, 2026-11-30):** a list that scrolls cuts what spills past its edge, so every list of
  cards and the page body leave the room the hover shadow needs (16px at the sides, 24px under, 4px above), reaching into the
  page's margin so nothing moves; the cards of what is happening now rest at the normal shadow and lift one height on hover,
  like every card. On a tablet the body starts 6px lower, so the chips' touch above it ends before the first card. Why: the
  "You're at … · Table 1" card had 4px of room; on hover its shadow became a grey box and its top edge was sliced off.
- Colours: the studio's names map onto the theme tokens (`--label` → `--text-primary`, `--fill` → `--bg-canvas`, the
  page → `--bg-surface`); the studio's hairline rings are real `1px` borders (DEPTH AND SHADOWS: only the four soft
  shadows). The `?` stays the last thing in the top bar (HELP AT THE END OF THE TOP BAR), so the picture sits before it.
- **Chips wrap (owner, 2026-11-30: "wrap them"):** a row of chips (the type of place, a menu's sections, the upright
  tablet's section pills) wraps onto more lines, 18px apart on touch so the touch areas never meet. Why: sliding
  sideways, the row always showed a chip cut in half at the screen's edge (STRICT SCREEN RULES 14). (Replaced: rows that
  slid sideways, 2026-11-27.)
- A place's logo colour is one of four theme tones picked by its id (no colour is saved per place).

**Layout guards (owner, 2026-12-01: "find any UX issue and fix it"):** a scrolling list keeps its cards at their own
height and scrolls (`ui.module.css` `.list > *`; Account's profile card shrank to a thin strip on a 375×667 phone); a
list of cards takes the shared side room (`ui.cards`; Account's cards lost their edge beside a scrollbar); a window's
stacked parts sit 12px apart (`ui.form`; three address fields touched); groups inside a detail are split by a hairline
(History's visits ran together); every error that appears after a button press slides in (`Reveal`); the address
window's city list opens only once the customer types; a dish without a photo shows the plain grey letter tile in the
wish window too. Guard: `apps/customer/app/layout-guard.test.ts`.

**Keyboard focus (2026-12-01, `customer.css`):** everything that can be pressed shows one 2px orange ring when reached by
the keyboard, never on a tap, the same ring the shared buttons draw. A row inside a rounded card or a scrolling list draws
it 2px inside itself (`ui.module.css`, `menu.module.css`), since the card clips what is outside its edge. Why: the app's
own cards, tabs and chips showed the browser's thin 1px ring while the shared buttons showed this one.

**A table without a number (2026-12-01):** a seat or a person may have no table number (joined by a shared link). Then
the label drops it: "You're at Meeting Point" on Places, "Your table" as the table page's title and in its windows,
"Total so far" over the bill, and only the state on a person's or a chat's row. Never "Table " with a blank, which Places
showed before. Guard: `apps/customer/app/table-label.test.ts` refuses a table label filled with an empty number.

**One spacing scale (owner, 2026-12-01: "give enough space for components to breathe"; `customer.css`):** `--space-item`
(12px) between cards and rows of one group; `--space-group` (24px, 16px on a phone) between groups: under a page's title,
tools or band before its content, above every section title (`ui.area`), between side-by-side groups (the menu's sections
and dishes, Account's cards, the table page's columns). Why: on Places the first card sat 10px under the chips while
other gaps ran from 2 to 26px, so parts read as crowded and unplanned. A new page uses these two, never its own number.

**One app, one way to say "nothing here" (owner, 2026-12-01: "so the user knows it is the same app"):** every page shows
its whole-body states with the same shared parts in `ui.tsx`, returned straight into the page's body and centred in it:
`Empty` (nothing here, or a step in progress, with its button when there is one), `Loading` (placeholder shapes of the
rows or cards to come, gently pulsing, fading in after 300ms; owner, 2026-12-01: placeholder shapes), and `PageFailure` (nothing could be read: what happened, and Try again). A failure over
rows already shown stays the short `Failure` line above them. Short grey lines under a section use one style (`ui.note`),
and every section, the menu's included, has the same title (`ui.area`). Why: Orders' empty state sat inside its list,
which is only as tall as its rows, so it showed at the top while History's was centred; loading was a bare line in four
different styles.

**A menu on its way, or empty (2026-12-04, `menu-parts.tsx`, on a place's page and the table's Menu tab):** placeholder rows until
the menu is read; a place with no dishes says "No dishes yet". Why: both showed an empty page. Example: Sara scanned a new
café's code before its owner had added a dish, and took the white page for a broken app.

**A place that has not paid (`SUBSCRIPTION_EXPIRED`, SUBSCRIPTION RULE; 2026-12-04):** placing an order, joining a table and making a
wish all say "This place is not taking orders right now. Ask the staff." Why: joining said "Something went wrong", so the
customer scanned the code again and again. Guard for both: `layout-guard.test.ts`.

**Before sign-in is known, and signed out (`app/gate.tsx`, 2026-12-01):** while the device's sign-in is read (and, on a
restaurant's table page, while the place's type is read: `Splash`, 2026-12-04), Fasolya's logo
shows centred on the page colour, fading in after 150ms, as an iPhone app's launch screen. Why: the page was blank white
until the check finished, and a customer who just scanned a QR code on a slow network took it for a broken app. Signed
out, Places (go.fasolya.com, the login's own address) goes to the login page; Orders, History and Account show their own
page with the tab's title, "Sign in to see …", and Sign in (back to the same page after). Why: a visitor on a place's page
who tapped a tab was thrown onto the login with no word of why. Their words are in `app/i18n/`, their help `signedOutHelp`
(`frame-help.ts`).

**Is my face or fingerprint safe? (owner, 2026-12-20, `passkey-about.tsx`):** wherever a customer meets Face ID (the login's
Face ID button, Account's Face ID and fingerprint window) one small link opens one shared window: the face and finger never
leave the phone, Fasolya never gets them, and the phone makes a secret key for Fasolya that they only unlock; with Apple's
and Google's own pages that say so. Its words are in `app/i18n/`, its own "?" in `passkey-help.ts`. Why: people worry an
app keeps their face. Example: Lana stops before Face ID; the link shows Apple's page "Face ID data doesn't leave your device".

**Back from a payment page (2026-12-23, `app/shown-again.ts`):** the two pages that send the customer to a provider's page
(the table's Pay online, Account's Pay debt) mark themselves busy before leaving. When the phone shows the page again exactly
as it was left (Back, without paying), it is unmarked and reads its numbers again. Why: nothing unmarked it. Example: Sara at
table 4 taps Pay mine, sees the ZainCash page and taps Back; Ask for the bill, Leave table and Pay itself did nothing until
she closed the app. `shown-again.test.ts` refuses a page that leaves for another site without it.

**The sign-in could not be read (2026-12-03, `shared/services/sign-in.ts`, shared with the staff app, `gate.tsx`):** when the cloud does not answer (no internet, a
timeout), the app does not know whether someone is signed in, and says so: "Your sign-in could not be checked", why, and Try
again; it also reads again by itself when the internet is back (`online.ts`, used by every page that could not load). Only an
answer ("nobody", or a login the cloud refuses) counts as signed out. On a place's page, Place order and the star say the same
instead of opening the login. Why: Lana opens the app in a lift; she was signed in, but one failed read asked for her email and
a code. Its help is `notCheckedHelp`. Guard: `session.check.test.ts`, `shared/services/sign-in.test.ts`.

**What a type sees** is asked only from `business-types/<type>.ts` (how you order, whether it has tables), never by the type's
name in a page; guard: `business-type.test.ts`.

**Scan (`frame.tsx`, `camera.ts`):** the camera is off as soon as the window closes, also when the phone gives it only after
that; a browser with no camera says so. Why: a customer closed Scan while the phone still asked "Allow camera?", then allowed
it, and the camera stayed on (`camera.test.ts`).

**A page that crashes (`app/error.tsx`, `app/global-error.tsx`, 2026-12-02; CLAUDE.md section 9):** a page that crashes is
replaced by "Something went wrong" in the customer frame, its tabs still there, with "This page did not load", "Try
again, or open another page" and Try again, which draws the page again; the crash is logged in the console for the
developer. If what every page sits in crashes (the providers, or the frame itself), `global-error.tsx` shows the same
message on its own page, in the device's remembered language and theme, and Try again reloads the app. Its help
`crashedHelp` (`frame-help.ts`), its words `crashed.*` (`shared/ui/i18n/`, shared with the staff app's error pages:
docs/staff/error-pages.md). Why: one broken page showed Next.js's own bare
error page, in English, and the customer lost the tabs. Guard: `apps/customer/app/app-status.test.ts`.

**New version ready (2026-12-02; CLAUDE.md section 2, Releases and updates):** each build writes `/version.json` with its
version (the release workflow's `APP_VERSION`, else the git commit; `next.config.ts`, as in the staff app) and puts the
same version into the app. Every page's frame (`customer-shell.tsx`, under the top bar beside the install banner) shows
the shared `NewVersionNotice`: the app asks for `/version.json` when it opens, every 30 minutes and when it comes back to
the front, and offers Refresh; it never refreshes by itself. The service worker always asks the network for that file.
Why: an installed app kept the old screens after a release and nobody told the customer. In development nothing is
compared. Guard: `apps/customer/app/app-status.test.ts`.

**Pages:** [Login](login/README.md) · [Places](places/README.md) · [A place]([slug]/README.md) ·
[Join a table]([slug]/join/README.md) · [Your table]([slug]/(restaurant)/table/README.md) · [Orders](orders/README.md) ·
[History](orders/history/README.md) · [Account](account/README.md)

**Words:** each page's own `i18n/`, plus the app's own words (`app/i18n/`: the frame, the bell, scan, the menu and order parts; added by `withFrame`).

**Shared parts:** `menu-parts.tsx` (the menu and the order, on a place's page and the table's Menu tab), `live-parts.tsx`
(an order on its way and "You're at … · Table N", on Places, a place's page and Orders), with `now.logic.ts` (the seat and
the orders on their way) and `alerts.logic.ts` (the bell; what it keeps between pages is per customer, and a page left before
its live connection opened never opens it: `alerts.keep.ts`, 2026-12-04. Why: Omar logged in on the phone Sara had just left
and saw who wanted to chat with her; and each quick change of page left a connection open). Why shared: the same card in three places must look and act
the same; drawn three times, one would drift.

**A debt a place asks to confirm (DEBT CONFIRMED FIRST RULE, 2026-12-05):** the bell shows one card per request
(list_my_debt_requests): the place, the amount, Deny and Confirm. Confirming shares the customer's name and one of their
saved phones with that place (answer_debt_request, through the cloud API); with several phones the card shows them as chips
to pick from, and with none Confirm becomes "Add a phone", which opens Account. Why: the place must be able to call about
the debt, but only once the customer said yes; until then it knows only their nickname. Example: Sara confirms 60,000 at
Adam Grill and picks her work phone; the cashier sees "Sara Haddad · 0770…" and the bill closes.

**Push notifications (CLAUDE.md section 8):** `public/sw.js`, started by `providers.tsx`, shows the cloud push sender's
notifications (an order ready or cancelled, a debt asked or put on the account to confirm) and opens their page on a tap; `customer-push.ts` is the
switch in Account; `session.tsx` makes the cloud forget the device on Log out (with no internet, the phone
itself gives up its notifications, so the next person on it never gets the last one's). The install state (`InstallProvider`,
audience customer) and its one install window sit in `providers.tsx`.

**Install banner (CLAUDE.md section 6, Install guide):** the shared `InstallBanner` under the top bar of every page, once
the customer has opened a place on this device (`[slug].logic.ts` remembers it as `fasolya:opened-place`), never on the
first screen they land on; "Not now" hides it for 30 days; gone once the app is installed. Why: a banner before the
customer has seen anything is closed without reading.

**No internet (CLAUDE.md section 6):** the worker keeps a copy of the app's own files, so it opens without internet, and
every page shows the shared `OfflineStrap` at its top (`customer-shell.tsx`): one thin "No internet connection" line that
slides away when the connection returns. Why a line, not a screen: the customer keeps reading the menu or their order.
