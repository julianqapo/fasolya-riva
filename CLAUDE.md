# AI RULES — READ THIS WHOLE FILE BEFORE TOUCHING ANYTHING

These rules apply to Claude and to every other AI agent or tool working in this repo.
They are not suggestions. If a request conflicts with a rule here, stop and ask the owner
before doing anything. If a rule here is unclear, ask. Never assume, never guess: read first (section 0, point 14).

**What this app is:** one app for many business types — restaurants, hotels, retailers, clinics,
and any business that sells products and manages inventory. The type is stored per business
(`business_type.name`: `restaurant`, `hotel`, `retailer`, `clinic`) and never changes.

**Business types — same database, different screens:**
- One database, one set of SQL functions and one design system for all types. Only the screens
  differ: a restaurant has a floor plan and kitchen, a hotel has rooms and check-in, a clinic has
  appointments, a retailer has a fast checkout.
  Why: every type sells, takes payment and moves stock the same way underneath; only the front differs.
- Pages are grouped by type with Next.js route groups (a folder in brackets, not part of the URL):
  - `(shared)/` — pages every type uses with the same screen (corrections, customers, expenses,
    history, insights, inventory, logs, menu, online-orders, printers, reports, settings, staff, suppliers).
  - `(restaurant)/`, `(hotel)/`, `(clinic)/`, `(retailer)/` — pages only that type uses.
    Group names are exactly the `business_type.name` values.
- Each type group has one `layout.tsx` guard: if the business is not that type, the user is sent
  to their own home page. The check lives only there, never in each page.
  Why: one check per type cannot be forgotten on a new page.
- Each app has one file per type: `business-types/<type>.ts` (its menu, its home page, and which
  shared pages and buttons it shows). This is the only place that decides what a type sees —
  never scattered `if (type === …)` checks in pages.
- Shared page or own page? If only words and a few buttons differ, it is one `(shared)` page and the
  type file turns those parts on or off. If the screen is really different, the type gets its own
  page in its group.
- Page folder names must be unique across all groups of an app (Next.js fails to build if two
  groups have the same path). Example: not `(restaurant)/bookings` and `(hotel)/bookings`.
- Words that differ by type use a key with the type in it (`place.restaurant` = "Table",
  `place.hotel` = "Room"), and the shared translate function picks the current business type.
  Never hardcode them. Why: a clinic owner who sees "Kitchen" or "Table 4" thinks the app is not for them.
- Each type has its own address for the staff app: `<type>.fasolya.com` (section 1, Web
  addresses). The address picks the type before login (product page, PWA name and icon); after
  login the business's real type is checked and a mismatch is sent to the right address.
- Adding a new business type = one new group folder, one new `business-types/<type>.ts`, its
  translations, in each app, plus its staff subdomain, PWA manifest and its own themes folder in the
  staff app (`apps/staff/themes/<type>/`, section 6, Themes). No existing page changes.
  Its icons: make the folder `apps/staff/public/types/<type>/` (its `manifest.webmanifest` in it), then run
  `python3 shared/ui/brand/make.py`, which writes that type's logo files into it (docs/shared/ui/brand.md).
  Why: the address sends the tab, the installed app and every page's logo to that folder; a type without its files
  shows an empty logo box.
  The shop PC program is one for every type (owner, 2026-12-06): the type gets its own
  `shop-pc/server/src/business-types/<type>.ts` (the words on its tickets) and one line in that folder's `index.ts`.
  Why one program: everything else it does (database, sync, printing, updates) is the same for every type, and four copies
  would drift. Example: a hotel's ticket says "Room 12" from `hotel.ts`; the print worker itself never asks the type.

---

## 0. Before you start any task

1. Read this file completely.
2. Read [docs/INDEX.md](docs/INDEX.md) to find every page, service, table and function involved.
3. Read the docs page for each page you will touch, and the SQL file for each table / function you will touch.
4. Read the existing code the change touches (callers too, not only the file you edit).
5. If you are fixing a problem: explain the problem and the fix first, then **wait for the owner's
   explicit OK** before editing. An OK for one fix does not carry over to the next one.
6. Before you finish, run the consistency checklist in section 12.
7. Every commit runs `scripts/check-consistency.py` automatically (git hook in `.githooks/`). On a
   new computer, turn it on once: `git config core.hooksPath .githooks`. Never skip it
   (`git commit --no-verify`); if the check itself is wrong, fix the check, with the owner's OK.
   Why: the rules in this file are text; an agent that skims or forgets them could otherwise
   commit an edited migration or a reference to a rule that does not exist.
   The hook checks the repo as the commit will hold it (`--staged`: what is committed plus what is staged), never
   another session's unfinished files on disk; run by hand without it, it checks the whole folder (owner, 2026-12-01).
   Its `npm run check` runs the same way, on a copy of the staged files in a temporary folder (owner, 2026-12-01).
   Why: several sessions work in this folder at once, and each commits only its own files; one session's half-written
   migration blocked every other session's commit, and later its half-written error codes failed every commit's tests.
   GitHub runs the same check on every push to `main` or `dev` and every pull request (`.github/workflows/check.yml`, owner
   2026-12-12), so a commit made where the hook is off (another computer, the GitHub website, a Dependabot update) is
   checked too. Dependabot proposes library and action updates weekly as pull requests (`.github/dependabot.yml`); nothing
   changes until the owner merges one.
8. **Cover every case — strict, no exceptions.** The owner never has to spell out the obvious
   consequences of a feature. For every feature, function, rule or change, before calling it
   done:
   - Walk through its whole life in the real world: every state it can be in and how each one
     ends (opened, changed, paid, cancelled, refunded, closed, deleted); every other flow that
     touches the same rows (cancel, close, corrections, returns, online orders, gifts, debts,
     printing, sync, mode switch, account deletion, nightly jobs); and what happens around it
     (two tablets at the same moment, a "Try again" after a slow reply, internet down, sync
     late, a crash halfway).
   - Cover every one of those cases in the same change. A case is never left for the owner to
     discover.
   - If a case cannot be covered, or needs the owner's decision, warn the owner before
     finishing: name the case, show a real-world example of how it would fail, and propose a
     fix.
   - When reviewing, check each finding against the current design and these rules first:
     report only real gaps, say plainly whether it is a bug or a missing safeguard, and never
     invent a feature to make a point.
   Why: a missed case breaks the logic silently, and nobody notices until money or stock is
   wrong. Example: close_bill closed takeaway bills without finishing the order status, so the
   customer's app showed "Preparing" forever and blocked them from deleting their account.
9. **Test every change — strict, no exceptions.** Every database change, update, fix and new feature comes
   with tests in the same change, that prove it does exactly what it was designed to do and nothing else:
   - the allowed case works (the right login, the right state);
   - every case it must refuse is refused, with its error code, and saves nothing (the attack suite's
     `atk.refused` checks every row of every table);
   - a fix gets a test that fails on the old code and passes on the new;
   - when the same mistake could come back in another or a future function, a guard test checks the whole
     database catalog, so a new function cannot skip the rule. Examples: I08 (every function that takes a
     bill or an order line must be listed for closed bills) and P10 (every function that writes leaves a
     Log row, or is listed with its reason).
   - every change to a table or function, and every new one, gets attack tests that try to get around it
     (no permission, another business, the wrong state, bad values, extra inputs, direct writes, a retry);
     every new or changed function input is written on the input list with its kind. The commit check
     refuses a new migration without a new or changed attack test (sql/RULES.md: ATTACK TEST RULE).
   Database tests live in `sql_test/` (attack tests in `sql_test/attack/`); app code gets its tests in the
   app's own test suite. A change is done only when `sql_test/run.sh` and `sql_test/attack/run.sh` pass.
   Why: a rule that no test tries is broken silently by the next change. Example: set_line_done was written
   without the "bill still open" check every other function has, and no test tried it, so a cook could set a
   paid table's burger back to "not ready".

10. **Any screen work starts with section 6's STRICT SCREEN RULES — strict, no exceptions (owner, 2026-11-26).**
   Before designing, building or changing anything a person sees (a page, window, part, email, component), read
   that list, follow every line of it literally, and before reporting, check each line on the real screen at the
   sizes it names. `shared/ui/design-rules.test.ts` checks what a test can see on every commit; the rest is checked
   by hand, every time. Why: the owner had to repeat the same design rules many times (no page scroll, centred,
   containers, help in one fixed place, nothing pops in); a rule an agent skips is a bug like a wrong total.

11. **NO DUMMY DATA RULE — strict, no exceptions (owner, 2026-12-01).** Never use dummy data: no rows written into
   code, no made-up lists, no pretend service that answers in the database's place. Every screen, check and test uses
   real rows read from a database:
   - the apps, in development and when a screen is checked (section 6, STRICT SCREEN RULES 15 and 29), read the
     development database (DEVELOPMENT DATABASE RULE, section 4); a state that needs rows (a full bill, a long list, a
     debt) gets them by doing the real steps in the app or calling the real functions, never by drawing them from code;
   - a test first inserts the rows it needs into the tables of a test database, the way a real business makes them:
     through the real functions, in the order a real day runs (sign up, add the menu, open a bill, send, pay), then
     checks what the database answers. Only what no function makes (the starting businesses and staff in
     `sql_test/01_two_businesses.sql`) is inserted straight into its table, with every trigger running;
   - app code tests (logic hooks, services) run against the development database, their rows made the same way;
   - a stand-in is allowed only for what a test cannot reach for real and that holds no business data: the phone's
     push service, a printer, the browser's install event.
   Why: dummy data answers what its writer expected, not what the database answers, so a test passes while the real
   screen fails. Example: the pretend services fixed 1 USD at 1,310 IQD; after the owner sets a new rate, a test of a
   dollar payment still passes on 1,310 while the real bill shows another total.
   (Replaced 2026-12-01: every service interface had a pretend version so unit tests ran with no database; every
   service is now tested on real rows in `shared/services/supabase/<area>.int.test.ts`, and `shared/services/mock/` is gone.)

12. **TESTS RUN ON ANY MACHINE — strict, no exceptions (owner, 2026-12-10).** Every test passes on any computer with a fresh
   clone of the repo and `npm install`, not only on the computer it was written on. A test checks the cases it is about, never
   how one machine happens to be set up:
   - never how npm laid out `node_modules` (which packages are hoisted or left out): what a program needs is worked out from
     `package-lock.json` itself, never left to npm, whose versions differ there;
   - never one version of Node.js, npm or the system: no test counts what the runtime itself prints (a warning on
     `console.error`), and the supported versions are the ones `package.json` names (`engines`);
   - never a path, user name, port, time zone, language or folder of one computer: a test makes its own temporary folder and
     reads its settings from the environment, as the database tests do (`FASOLYA_DEV_DB_URL`);
   - a test that needs something a machine may not have (the internet, a development database) says so and is skipped there,
     never failed (`skip`, as `shop-pc/installer/build.test.ts` does without npm's registry).
   A test that passes on one machine and fails on another is a bug in the test (or in the code it found), fixed like any bug.
   Why: the commit check runs every test, so a test tied to one machine blocks every commit made anywhere else, and the only
   way past it is skipping the check, which this file forbids. Example: on a fresh clone with npm 10 the installer test failed
   (npm 10 put Next.js in the shop PC's package, which the build had left to npm), and the error log test failed on Node 22
   (it counted Node's own "MockTimers is experimental" warning as a line of the program's text log).

13. **A FIX BREAKS NOTHING ELSE — strict, no exceptions (owner, 2026-12-15).** The parts of the app are connected: a
   function, table, trigger, service or page is used by others. Every fix, and every change, is made with the existing code
   it touches in mind, so it fixes one thing without breaking another:
   - before editing, find everything connected to what you change: every caller (functions, triggers, nightly jobs, sync,
     the shop PC, both apps, the cloud functions), every reader of the rows or values it writes, every test and doc that
     relies on how it works now (search the whole repo for its name, as section 11 says);
   - check that each of them still works after the change: the same inputs still accepted, the same outputs and error codes
     still answered, the same rows still written in the same state, unless changing them is the fix, and then each one is
     updated in the same change;
   - fix the cause once, where it lives, never a patch in one caller that leaves the others wrong;
   - when the explanation of a fix is shown to the owner (point 5), it names what else the change touches and why each keeps
     working;
   - the full test suites (`sql_test/run.sh`, `sql_test/attack/run.sh`, `npm run check`) pass after the fix, not only the new
     test.
   Why: a fix that looks only at the line it changes breaks the code that depended on the old behaviour, and nobody sees it
   until a real bill is wrong. Example: a fix makes a function refuse a closed bill; the nightly recount called the same
   function on closed bills, and from that night on every recount fails.

14. **NEVER GUESS — READ FIRST — strict, no exceptions, followed exactly as written (owner, 2026-12-15).** Every answer about
   this app, and every design or change, is made from what the repo says, never from memory, a name, or what an app like it
   usually does:
   - before saying what a table, field, function, page, button or word means or does, open its file and read it: the
     `sql/tables/` or `sql/rpc/` file, the page's code and its `i18n/` words, the docs README; quote what it says;
   - what a person sees on screen is read from the page's view and `i18n/` files, never inferred from the database name
     (a field called `is_active` is shown as "Sold now" under "On sale");
   - if the repo does not answer it, say plainly "I have not found it", say where you looked, and ask the owner; never fill
     the gap with a likely answer;
   - this holds when talking too (a voice call, a quick question): a short answer is still a read answer, or "let me read
     it" first.
   Why: a guess sounds as sure as a fact, so the owner builds on it, and nobody notices until something is designed wrong.
   Example: asked about the product table, an agent said `is_active` meant "sold out" (the Menu calls it "Sold now", under
   "On sale") and that a recipe would point to `product_finish`, which is a stock batch (one row per delivery), not a dish;
   both came from names, not from reading the files.

15. **REMOVE UNUSED LEGACY CODE — strict, no exceptions (owner, 2026-12-27).** Whenever a change replaces an old flow,
   function, relay, service method, screen branch, style, help mark, translation, test, or doc, remove the unused legacy
   code in the **same change** so it never misleads future developers or AI agents:
   - never leave dead fallback paths, unused wrappers, obsolete UI modals/sections, stale error codes, or replaced comments
     sitting beside the new implementation;
   - search the whole repo for every symbol, key, and mention of the replaced path (section 11) and delete or update every
     hit in the same commit;
   - for database schema and SQL functions: keep tables, columns, and constraints that hold historical data additive
     (section 2, Database rules #1), but remove unused app/server callers immediately; when an obsolete SQL RPC or input is
     replaced, migrate any stranded rows first, drop the unused function in a new numbered migration, and list it in
     `scripts/release/inputs-removed.json` (with the owner's approval when Database rules #1 requires it).
   Why: dead legacy code makes future readers think the old path is still live, causes misdiagnoses during audits, and
   invites new callers to hit obsolete logic by mistake. Example: after 0424 moved closed-bill online overpayments onto
   `reservation_transaction`, leaving the old pre-0424 `give_back_online_payment` / `record_online_payment_given_back`
   `add_take_money` relay and UI path in the repo misled a money audit into treating that legacy path as active.

Reference notes that already exist (read when the task touches their area):
- `ui-instructions.txt` — full UI spec: exact color tokens, modal animation, help system, a11y.
- `pending-issues.md` — problems found and left for later by the owner, each with an example and
  a proposed fix. Read it when the task touches its area; remove an entry in the same change
  that fixes it.
- `future-features.md` — features the owner wants later, each with what it does, why, and what
  to settle before building. Never build one without the owner's OK; remove its entry in the
  same change that builds it.
- `fasolya-offline-first (simple).txt` — the design notes. Since 2026-11-22 they hold only what the
  programs do (database connections, the local server's start, clock and login in the two modes).
  Everything about the database was moved word for word into `sql/` (section 4): each table's
  text into its `sql/tables/` file (in its header, word for word), the shared rules into `sql/RULES.md`, and
  WHERE EACH TABLE EXISTS into `sql/INDEX.md`. Why: two copies of a rule drift apart; `sql/` is
  the one place a database rule is written.

**When two files disagree, always stop and ask the owner.** No file automatically wins: not
this one, not the notes, not `sql/`. Show the owner both places, ask which is correct, build
nothing that depends on the disputed point until they answer, then fix every place (section 11).
Why: the outdated side can be any file. Example: CLAUDE.md once said "no hard deletes except
chats" while the notes already allowed removing a wrong discount; "CLAUDE.md wins" would have
silently thrown away the owner's real decision.

**`parked/`** holds designs the owner set aside on purpose (e.g. `parked/stock-count.md`).
They are NOT part of the app: never build, use or copy from them, and never treat them as a
source of truth. Mention a parked design only when a real need it solves comes up, and then
ask the owner before using it.
One exception (owner, 2026-11-27): `parked/apple-design/` is the owner's **design playground**, kept for future design
work. Every look tried sits on one page (`index.html`, opened through a local server); the look the owner chose,
**"Apple-like + Blanc menu"**, is the app's design (section 6, The look). New looks the owner asks for are added to that
page, so they can be switched and compared. Why: the owner decides a look by trying it on all three devices, not from
a description. Beside it, `studio.html` (owner, 2026-11-27) is the **design studio**: the chosen look as one clickable app
with every page in its menu, where each page is designed and tried before it is built in `apps/staff`. Why: a page
designed alone never shows how it works with the others (Send on the Bill must reach the Kitchen). `customer.html` is
the same for the customer app (go.fasolya.com). Both take their colours and parts from `studio.css`, but the customer app
has its own frame, made as Apple would make it for each device (owner, 2026-11-29): on the phone a floating tab bar at
the bottom, as iPhone apps have; on a tablet the four tabs floating at the top, as iPadOS has; on a large screen a Mac
sidebar (the system grey, the four sections, the customer at its foot, collapsing to icons) with the detail as an
inspector at the end. Never the staff side menu (white, the business's initials, a page per job). Why: a customer must
never feel they opened a tool for staff, and each device should feel like its own Apple app. (Replaced 2026-11-29: a top
bar with the four tabs on every large screen.) The four tabs are
Places, Orders, History and Account (owner, 2026-11-27; replaced: three tabs, before History was added). Why History is a
tab of its own: a customer looks back at the places they visited and what they had there, apart from the order on its
way now. Example: Lana wants the grill she had at Adam Grill last week; History shows it under Adam Grill with Order again.
`logos.html` (owner, 2026-11-28) shows the logo family, from a copy in `logos/` written by `shared/ui/brand/make.py`
(ui-instructions.txt: the logo line).

---

## 1. Folder structure

The repo is grouped by **where each part runs** (owner's decision, 2026-11-26):

| Group | Folder | What it is |
|---|---|---|
| 1. In the browser | `apps/staff/` | the staff + owner app (orders, tables, inventory, printers, reports, …), a Next.js PWA |
| | `apps/customer/` | the customer app (browse, order, track their order), a Next.js PWA; talks only to the cloud |
| | `apps/staff-android/` | the Android staff app (owner, 2026-12-22): one window that shows the staff app the shop PC serves, and reaches it also with no internet, always encrypted (section 2, Local address and HTTPS, step 6). Java, its own build (Gradle), outside the npm workspace; no screen of the staff app is in it (docs/staff-android/README.md) |
| | `apps/website/` | the product website `fasolya.com`: plain pages, no login, no database |
| | `apps/admin/` | the admin app `admin.fasolya.com`, for Fasolya's own team: every business, shop PC, error, alert and backup, and a month added by hand (owner, 2026-12-20; docs/admin/README.md). Why its own app: no owner or waiter ever downloads screens that read every business |
| 2. On the shop's computer | `shop-pc/server/` | the local server program (section 2, Local server jobs) |
| | `shop-pc/installer/` | builds the one-file installer per system (section 2, Installation and pairing) |
| 3. On the internet | `cloud/functions/` | the cloud functions on Supabase: `staff-login`, `customer-api`, `customer-signup`, `push-sender`, `payment-gateway`, `payment-sweep`, `shop-pc-dns`, `admin-alert-sender` (billing/Stripe not built yet) |
| 4. Used by several | `shared/` | design, components, themes, translations and services used by more than one of the above |
| 5. The database | `sql/`, `sql_test/` | the database source of truth and its tests (section 4) |
| 6. For us | `docs/`, `scripts/`, `.github/` | documentation, the repo check, the release workflow |

- The staff app is built as plain files and the customer app runs as a server on the cloud
  (section 2, How each app is served).

Why separate apps: customers must never download or see staff code and screens, and each app can be
changed and deployed without risking the others. Why grouped by where it runs: open one group and you
see everything that runs in one place; a change for the shop PC never hides among the web apps.

**Web addresses:**

| Address | What it is |
|---|---|
| `https://fasolya.com` | Product website only (`apps/website/`, not one of the two PWAs). It links to each business type's address; nobody signs up here. In Arabic at `fasolya.com/`, and each other language at its own address, `/en/`, `/syr/`, `/ku/` (owner, 2026-12-12), so search engines find every language (docs/website/restaurant/README.md, Search engines). |
| `https://<type>.fasolya.com` — `restaurant.`, `hotel.`, `clinic.`, `retailer.fasolya.com` | The staff app (`apps/staff/`), for owners and staff, one address per business type. Logged out: that type's product page and sign-up. Logged in: that type's app. Never shown in search (`noindex`): owners find Fasolya at `fasolya.com`. |
| any other `https://<name>.fasolya.com` | Not a Fasolya app: "Page not found" with the address typed and a link to `fasolya.com` (owner, 2026-11-29; staff app page `app/unknown-address/`). Cloudflare sends it there (a proxied `*.fasolya.com` record and one redirect rule, since Vercel serves a wildcard only when it runs the DNS), and the staff app does the same for any such address that reaches it. Why: a mistyped address must still lead to the app, not to the browser's error. |
| `https://go.fasolya.com` | The customer app (`apps/customer/`), one app for every business: the customer's login page and the place to install it. Signed in: every business of every type, with search (name, type, city, near me) and pinned favourites first (sql/RULES.md: BUSINESS DIRECTORY RULE). |
| `https://go.fasolya.com/<organization_slug>` | One business's own link, e.g. `go.fasolya.com/riva` (QR codes, shared links). Opens that business at once, even before signing in; an account is needed only to order. Extra details for the screen (e.g. which table) go in the query. |
| `https://admin.fasolya.com` | The admin app (`apps/admin/`), only for the emails in `admin_user` (sql/RULES.md: ADMIN TABLE RULE), with an email code. Behind Cloudflare Access (owner, 2026-12-20): nobody off its list receives a single file of it, since the repo and the certificate logs are public and the name cannot be hidden (docs/admin/README.md). Never in search engines (`noindex`). While developing: `http://admin.localhost:3500`. |
| `https://restaurant.dev.fasolya.com`, `https://go.dev.fasolya.com`, `https://dev.fasolya.com`, `https://admin-dev.fasolya.com` | The development copies (owner, 2026-12-21): each app built from the branch `dev`, on the development database, links between them included (each Vercel project's Preview values) and Face ID and the email button set to them on the development project. Never in search engines; `admin-dev` is behind Cloudflare Access like `admin`. Why: a change is tried on the cloud exactly as it will run live before a Release puts it in front of real restaurants. Example: a new Bill button is tried on a phone at `restaurant.dev.fasolya.com` with a test restaurant, while Riva keeps working on `restaurant.fasolya.com`. Why `admin-dev` and not `admin.dev`: Cloudflare's certificate covers one level of name, and the admin app must pass through Cloudflare. |

- **One staff app on several addresses, not several apps.** The same `apps/staff/` code is served
  on every `<type>.fasolya.com`. The app reads the address it was opened on and shows that type's
  pages, words and design (route groups and `business-types/<type>.ts`, see Business types above).
  Subdomain names are exactly the `business_type.name` values, so the address always matches the code.
  - Why: an installed PWA takes its name, icon, colors and splash screen from the address it was
    installed from. One address per type means a restaurant installs "Fasolya Restaurant" with a
    restaurant icon and a hotel installs "Fasolya Hotel": each feels like the app made for them.
  - Each type has its own PWA manifest (name, icon, colors), chosen by the address.
  - **Owners and customers never have a password:** they sign up and log in with their email and a 6-digit code
    sent to it, in both apps (sql/RULES.md: EMAIL CODE LOGIN RULE); customers may also use Face ID or a fingerprint, with
    no email at all (a passkey, sql/RULES.md: PASSKEY SIGN-UP RULE). Only staff (and the owner's POS login) use a
    username and password, checked by the shop's server or the signing function.
  - **Sign-up is the login page's Owner tab:** a new email gets its code, then "Create your business" (name, link
    name, base currency, time zone) on the same page (sql/RULES.md: EMAIL CODE LOGIN RULE point 1). While
    developing, open the staff app as `http://restaurant.localhost:3100`, so the address picks the type as
    `restaurant.fasolya.com` does.
  - **Sign-up happens on the type's address, and the address sets the business type.** An owner
    who signs up on `restaurant.fasolya.com` gets a restaurant business; there is no "choose
    your type" step. Why: the owner already chose by coming to that address, and the type can
    never change afterwards, so asking again could only lead to a wrong choice.
  - Sign-up cannot finish without choosing the business's **base currency**, even for a business
    that uses only one currency; the step explains why (sql/RULES.md: BUSINESS REGISTRATION RULE).
  - Wrong address: a user whose business is another type is sent to their own type's address after
    logging in. A business's type never changes, so nobody ever has to move.
  - Logins are separate per address. Fine: a business has exactly one type. An owner with a
    restaurant and a hotel logs in once on each.
  - Setup per type: Supabase must allow the address as a login return address; one wildcard
    certificate (`*.fasolya.com`) covers all of them.
  - Adding a business type adds its subdomain and manifest (see "Adding a new business type").
- Why one customer app with a path per business, not a subdomain per business: customers have one
  account across all businesses. A subdomain per business would make them log in again and install
  a new app for every business.
- Why the word "go": it fits every business type (order, booking, appointment).
- Link names: a business's `organization_slug` is 3–40 lowercase English letters, digits and
  hyphens, and must never equal a top-level page name of the customer app (`login`, `account`,
  `orders`, `settings`, `help`, …). The database rejects anything else at sign-up. The rule and
  the one reserved list live with the Business table (sql/RULES.md: SLUG RULE; the CHECKs are in
  `sql/tables/business.sql`). Adding a new top-level customer page means first checking no business uses that
  word, then adding it to that list in the same change.
  Why the format: the slug is part of a web address and of the local server's domain name;
  spaces or Arabic letters break the link and block its security certificate.
  Why: a business called "login" would get the link `go.fasolya.com/login`, which opens the login
  page, so its customers could never reach the business.

```
apps/                        1. what people open in the browser
  staff/                     the staff + owner app
    app/                     Next.js routes. One folder per page.
      (shared)/              pages every business type uses
        corrections/  customers/  expenses/  history/  insights/  inventory/  logs/  menu/  online-orders/  printers/  reports/  settings/  staff/  suppliers/
      (restaurant)/          layout.tsx guard + restaurant-only pages: bill/  bookings/  dashboard/  floor/  kitchen/
      (hotel)/               layout.tsx guard + hotel-only pages, e.g. rooms/  check-in/
      (clinic)/              layout.tsx guard + clinic-only pages, e.g. appointments/  patients/
      (retailer)/            layout.tsx guard + retailer-only pages, e.g. checkout/
    business-types/          restaurant.ts  hotel.ts  clinic.ts  retailer.ts
    themes/                  one folder per business type (restaurant/, …), each with one file per theme
                             + index.ts; themes/index.ts lists the types (section 6, Themes)
    services.container.ts    picks the service implementations for this app (section 5)
  customer/                  the customer app
    app/
      page.tsx               go.fasolya.com: Places (its parts in places/), the home list and search; signed out → login/
      login/  orders/  orders/history/  account/   the other tabs and the login
      [slug]/                go.fasolya.com/<organization_slug>
        layout.tsx           on the server: the shared link's preview (the place's name and logo), and what search
                             engines are told it is
        page.tsx             the place's own page: its menu and ordering, open before signing in; a type the app does
                             not show yet says so (business-types/index.ts)
        join/[id]/[token]/   the table's QR link: joins its bill, then opens the table
        (restaurant)/        layout.tsx guard + table/ (go.fasolya.com/riva/table: Menu, Bill, Gifts, Chat)
                             (hotel), (clinic), (retailer) groups come when each type is built (pending-issues.md)
    business-types/          restaurant.ts  hotel.ts  clinic.ts  retailer.ts
    themes/                  this app's themes (section 6, Themes)
    services.container.ts
  website/                   the product website fasolya.com (plain pages: what Fasolya is, each type, price,
                             links to <type>.fasolya.com and go.fasolya.com, privacy policy and terms, contact);
                             its own themes/ folder
  staff-android/             the Android staff app: app/src/main/java (finding the shop PC, the window), assets/start (its first screen)
  admin/                     the admin app admin.fasolya.com, for Fasolya's team (login, overview, businesses,
                             shop-pcs, errors, alerts, settings); plain files like the staff app, the cloud only;
                             its own themes/ folder
shop-pc/                     2. what runs on the shop's computer
  server/                    the local server program (Node.js, TypeScript)
  installer/                 builds Setup.exe, the .deb and the .pkg
cloud/                       3. what runs on the internet
  functions/                 the Supabase Edge Functions (the Supabase CLI is pointed at this folder)
  email-templates/           the emails Supabase Auth sends (the 6-digit code), pasted into each project
shared/                      4. code used by two or more of the above (or by two or more pages)
  ui/                        shared presentational components, layout, motion, the Theme type
  services/                  service interfaces + implementations (section 5)
sql/                         5. database source of truth (section 4)
  tables/  rpc/  triggers/  migrations/
sql_test/                    database tests: attacks that must fail, two businesses with the same ids
docs/                        6. documentation. Mirrors apps/ exactly (section 3)
scripts/check-consistency.py the automatic repo check run before every commit (section 0)
.githooks/pre-commit         runs that check and npm run check (turn on once: git config core.hooksPath .githooks)
package.json, tsconfig.json  the npm workspace and the type check (npm install once, then npm run check)
.github/workflows/           the release workflow (section 2, Releases and updates)
```

Inside each app's `app/` folder, every page looks like this:

```
app/
  <page>/                    a page
    page.tsx                 entry only: reads layout class, wires logic → view. No UI, no logic.
    <page>.logic.ts          state, data loading, actions (a hook: use<Page>()). No JSX, no styles.
    <page>.view.desktop.tsx  UI for large screens. Props in, callbacks out. No data access.
    <page>.view.tablet.tsx   UI for tablets.
    <page>.view.phone.tsx    UI for phones.
    <page>.module.css        styles for this page only. Tokens only, no raw colors.
    <page>.help.ts           help entries for this page and every button on it (section 7).
    i18n/                    one file per language: en.json, ar.json, syr.json, ku.json
    <subpage>/               a sub page: same structure, nested inside its parent page
```

- The apps never import from each other, nor from `shop-pc/` or `cloud/`. Anything two of them need
  goes in `shared/`.
  Why: one app must never break because another one changed.

- Every page is a folder. Every sub page is a folder inside its parent page's folder.
- Everything that belongs to one page — its logic, views, styles, help and translations — lives
  inside that page's folder, next to its `page.tsx`. Never put a page's logic or styles anywhere
  else (no global `features/`, `hooks/` or `styles/` folders for page code).
  Why: open one folder and you see the whole page; delete or move a page and nothing is left behind.
  Only code used by two or more pages goes in `shared/ui/` or `shared/services/`.
- One responsibility per file: logic, view, style, help and text are never mixed in one file.
  Why: changing logic must never break the UI or styles, and the reverse.
- Shared things go in `shared/ui/` (Button, Modal, Table, HelpButton, …). A page never builds its
  own button, input or modal. Use the shared ones so the design stays consistent across all the apps.
  Every modal, sheet and confirm dialog in every app is the one shared `Modal`. If a page needs
  something it cannot do, extend the shared `Modal` — never make a page-only copy. The one thing that is not a window
  is the bell's notification cards (section 8, The bell): one shared component of their own, never built per page.

## 2. Architecture

### Stack

| Layer | Choice |
|---|---|
| Apps | Two Next.js + TypeScript PWAs: staff (`apps/staff/`) and customer (`apps/customer/`), and the product website (`apps/website/`, plain Next.js pages, built into plain files like the staff app: static export). The staff app is built as plain files (static export); the customer app runs as a Next.js server on the cloud only (see How each app is served) |
| Cloud | Supabase (Postgres, Auth, Realtime, RLS, Storage) |
| Local database (hybrid only) | Native PostgreSQL, installed as an OS service. **No Docker.** Why: staff must install it easily on low-RAM machines. |
| Local server | One Node.js (TypeScript) service, used in both modes (`shop-pc/server/`) |
| Local HTTPS | A real Let's Encrypt certificate for `<organization_slug>.local.fasolya.com`; during a long internet outage, a plain emergency address the shop PC announces on the Wi-Fi (see Local address and HTTPS) |

Every table exists on both servers, on the cloud only, or on the local server only. The one list
is in sql/INDEX.md, WHERE EACH TABLE EXISTS. Every table, function, trigger and RLS policy
that exists on both is the **same** on both: one file, never two versions, and correct on its
own on both (it never relies on the local server's business lock, rule 8, nor on the local
database holding only one business, rule 9). All business logic lives in Postgres (section 4).
Choose the least complex approach. If a requirement is unclear, ask.

### Two modes (per business, `Business.sync_type`)

Every business starts in **cloud** mode; sign-up never asks for the mode (sql/RULES.md: CLOUD FIRST
RULE). The owner sets everything up on the cloud, sets the POS usernames and passwords, and only
then switches to hybrid and starts using the local app. The mode changes only through the switch
steps in sql/RULES.md: cloud → hybrid by SWITCH FROM CLOUD TO HYBRID, hybrid → cloud by the
SYNC BARRIER.
Why: in hybrid mode the cloud copy is read-only, so a business that started in hybrid could not
even be created on the cloud. Example: Riva signs up as hybrid; the cloud refuses to create her
owner row, and her sign-up fails.

**Hybrid (`hybrid`) — the local database is the source of truth.**
- The local Postgres is the only writer. The cloud is a read-only mirror (sql/RULES.md: SYNC LOCK GUARD).
- Every write to a synced table adds a `sync_queue` row in the same transaction. A worker pushes
  them to the cloud in order (sql/RULES.md: SYNC RULES).
- If the internet drops, the business keeps working and the queue grows.
- A local server is **required**.

**Cloud (`cloud`) — the cloud is the source of truth.**
- No local database. The cloud is the only writer. Nothing is queued: `sync_queue` exists only
  on the local server.
- A local server is **optional**: it is only needed to use printers.
  Why: a business without printers can start with nothing to install.

### Subscription (per business, sql/RULES.md: SUBSCRIPTION RULE)

- Each business pays a monthly fee for the cloud, after one free month from sign-up. The local version (a hybrid
  business's shop PC) is free and always works fully. Why: the cloud is what costs money to run; the shop's own
  register does not.
- One payment = one calendar month (`business_subscription`), added after the old end while time is left, or from the
  payment day once it ran out. The payment provider is Stripe, on the owner's Stripe account in Canada (the owner's
  billing address), charging in US dollars (owner's decision, 2026-11-25). Why Canada: Stripe does not open accounts for
  businesses based in Iraq. Stripe reaches the database only through one cloud function, called by the billing Edge
  Function.
- Unpaid, the cloud refuses only what starts something new: new bills and bookings, new suppliers, invoices and
  products, online orders, customers joining a table or asking to chat, and sync. What is already open is finished
  as usual. The sync rows wait on the shop PC and are sent after payment; until then the business has no cloud backup.
  The tables themselves refuse it (DATABASE IS THE GATE), on the cloud only.
  The cloud copy is the only backup: no local backup, no export or import (closed decision, sql/RULES.md: NO BACKUP WITHOUT
  A SUBSCRIPTION RULE).
- The customer app shows "not taking orders right now"; the staff app shows the expired-subscription message (a self-service "Pay" button waits for the billing/Stripe function; until then admins record paid months in `apps/admin/`).

### Who talks to what

| Who | Hybrid | Cloud, no local server | Cloud, with local server |
|---|---|---|---|
| Staff at the business | `<slug>.local.fasolya.com` → local database | `<type>.fasolya.com` → cloud | `<slug>.local.fasolya.com` → cloud |
| Owner / staff away from the business | `<type>.fasolya.com`, **view only** | `<type>.fasolya.com`, full use | `<type>.fasolya.com`, full use |
| Customers | `go.fasolya.com` → cloud, always | same | same |

- **Hybrid view-only mode:** when a hybrid business opens its `<type>.fasolya.com`, the staff app runs
  read-only: every button that changes data is disabled, and its help says changes are made on the
  business's local network. Why: the cloud copy of a hybrid business rejects writes (SYNC LOCK
  GUARD), and the data shown is a few seconds behind the local server.
  The cloud-only exceptions stay enabled, because they exist only on the cloud: the planned "Pay" button
  (SUBSCRIPTION RULE, once Stripe is built), the owner's business location setting (Settings → General, Business location;
  sql/RULES.md: BUSINESS DIRECTORY RULE), which search uses, "Show in Google and other search engines" (Settings → General,
  Your link; sql/RULES.md: SEARCH LISTING RULE), the business's own ZainCash, FastPay and Qi Card accounts and whether
  customers may pay with each (Settings → Payments; sql/RULES.md: ONLINE PAYMENT GATEWAY RULE), approving or rejecting a new
  shop PC (Settings → General, Shop PC; SERVER APPROVAL RULE), "Go back to the cloud" while a switch to the shop PC is still
  going on (Settings → General, Shop PC; GO BACK TO CLOUD), "Move back to the cloud" and "Cancel the move" (Settings →
  General, Shop PC; SYNC BARRIER), and a new shop PC password for the owner (Settings → General, Username and password
  login; OWNER PASSWORD FROM THE CLOUD RULE). Why the last four: a hybrid business whose shop PC died is moved
  to its new PC from there, a copy that is stuck is stopped there (until then nobody can take an order anywhere), and the move back and a forgotten shop PC password need the owner's email login, which only
  the cloud has.
- **Which adapter (section 5):** the staff app's container picks it from the address it was opened
  from — `<organization_slug>.local.fasolya.com` (and the emergency page's addresses) → `LocalServerAdapter`, which
  is the Supabase adapter pointed at the shop PC, since the shop PC answers a Supabase project's paths
  (shop-pc/server/README.md); `<type>.fasolya.com` → `SupabaseAdapter`
  (read-only for hybrid businesses). The customer app always uses `SupabaseAdapter`:
  reads (menu, own orders) go straight to Supabase, but every customer **write** (checkout,
  joining a bill, adding a phone or address) goes through the cloud API (a Supabase Edge
  Function). Why: the API catches and logs failures in `system_error_log`; a direct call from
  the phone would fail without any log (sql/RULES.md: WHO LOGS A FAILED ACTION).
- Staff devices on the local server never connect to Supabase directly; the server relays.
- If the local server is down: staff see "server offline". In cloud mode the screen also offers to
  continue at its `<type>.fasolya.com` (without printing). In hybrid mode there is no other way to
  write, so they wait for the server.
- Customers never talk to a local server.

### How each app is served (closed decision, owner 2026-11-25)

- **The staff app is built into one folder of plain files** (Next.js static export:
  `output: 'export'`). Nothing of it runs on a server: the browser draws every screen and calls
  the database through its adapter (section 5). The same folder is served on every
  `<type>.fasolya.com` and by the local server on `<organization_slug>.local.fasolya.com`.
  Why: the shop PC then runs one program (our Node service) instead of two. Example: on a 4 GB
  mini-PC running PostgreSQL, the Node service and a Next.js server, the Next.js server runs out
  of memory at 9 pm on a Friday; printing still works but no tablet can open the staff app. Also,
  what works on the cloud address is exactly what runs in the shop.
- So the staff app never uses server-only Next.js features, and does this instead:
  - no middleware: the login check and the wrong-type redirect run in the browser, in each type
    group's `layout.tsx` guard (Business types, top of this file), which shows a loading screen
    until it knows the business type, so no other type's page flashes;
  - no server pages, API routes or server actions: every write already goes through a database
    function (local server's `/rpc`, or Supabase), and logins through the signing function
    (TOKEN SIGNING RULE in the design notes);
  - no path parts that change per row (`/invoices/412`): the id goes in the query string
    (`/invoices?id=412`). Why: plain files must exist when the app is built, and bill 412 does
    not exist yet then;
  - the type's PWA manifest (name, icon, colors) is not chosen by Next.js: each server serves
    `/manifest.webmanifest`, `/icon.svg`, `/apple-touch-icon.png`, `/badge.png` and `/favicon.ico` from its type's `public/types/<type>/`
    folder, the cloud by the address it was opened on, the local server by its business's type (section 6); a shop PC that
    does not know its type yet, or a type not built yet, serves the neutral Fasolya ones from `public/brand/`;
    Why the icons too: the tab and every page's logo (the shared `AppLogo`) ask for `/icon.svg`; a shop PC that
    served only the manifest would show an empty logo on every tablet;
  - product photos are resized by Supabase Storage, not by Next.js's image optimizer.
- **The customer app runs as a normal Next.js server, on the cloud only.** It never runs on a
  shop PC. Why: its business pages (`go.fasolya.com/riva`) cannot be built ahead of time, since
  businesses sign up every day; and a link shared on WhatsApp shows the business's name and logo
  only if a server builds that page. Its writes still go through the cloud API (Who talks to what).
- A commit check to refuse server-only code in `apps/staff/` (a middleware file, an API
  route, a server action, `output` other than `'export'`) is planned for `scripts/check-consistency.py`
  (`apps/staff/next.config.ts` already enforces `output: 'export'`). Why: one copied snippet breaks the staff app's build without anyone noticing
  until release day.

### Deploying on Vercel (closed decision, owner 2026-11-25)

- **One repo, four Vercel projects**, all connected to this same GitHub repo. Each builds only its
  own app folder (its Root Directory):

  | Vercel project | Root Directory | Domains |
  |---|---|---|
  | `fasolya-staff` | `apps/staff` | `restaurant.fasolya.com`, `hotel.fasolya.com`, `clinic.fasolya.com`, `retailer.fasolya.com` |
  | `fasolya-customer` | `apps/customer` | `go.fasolya.com` |
  | `fasolya-website` | `apps/website` | `fasolya.com`, `www.fasolya.com` (replaces today's Firebase site at the DNS switch) |
  | `fasolya-admin` | `apps/admin` | `admin.fasolya.com` (made 2026-12-20, behind Cloudflare Access: docs/admin/README.md, Deploying) |

  Why not several repos: the apps use the same database, `shared/` code and docs, and one change must
  update all of them in one commit (section 11). Example: a new error code added to a database
  function would reach the staff app's translations and be forgotten in a second repo's customer app.
- **Shared code:** the repo uses workspaces (npm or pnpm), and each app imports `shared/` as a
  package. Vercel includes files outside the Root Directory by default; keep that on.
- **Daily work is on the branch `dev`; `main` is production (owner, 2026-12-21, at launch):** every commit goes to `dev`, and
  each Vercel project builds a preview of it on the development database, served at its development copy's address (section 1,
  Web addresses). Vercel builds production from `main`, and only
  the Release workflow moves `main`, to the commit it released, after production's database and functions have it
  (Releases and updates, step 3). `main` is locked (a GitHub ruleset, owner 2026-12-21): only the Release's deploy key
  `MAIN_DEPLOY_KEY`, kept in the approved `release` environment, may move it; a person's push to `main` is refused. Why: a screen must never go live before the database it calls, and a push must never reach
  real restaurants untested. (Replaced: every push to `main` went live, on the development database, until launch.)
  The development database follows by itself (owner, 2026-12-12; `.github/workflows/dev-database.yml`): a push to `dev`
  that changes a migration, `sql_test/` or a cloud function runs the full database tests and attack suite on a throwaway
  database, then applies the new migrations to the development database and runs the 7 Supabase-specific and catalog checks
  there (`09`, `11`, `19`, `20`, `40`, `51`, `53`, under `REPEATABLE READ`; owner, 2026-12-27; replaced running all ~147
  files over the network against the shared dev DB, which took ~43 min and flaked on concurrent background writes), then
  uploads the cloud functions to the development project
  (when the `dev` environment holds `SUPABASE_ACCESS_TOKEN`). Production never changes on a push: only the Release workflow,
  after the owner's approval. Why: the live screens run on the development database, which changed only when someone ran a
  release by hand. Example: 0291 was pushed and the app asked every new account for its name and nickname, while the
  database still let an account be made without them.
- **Only what changed is rebuilt:** each project has "Skip deployments when there are no changes to
  the root directory or its dependencies" turned on. A change in `apps/customer/` does not redeploy
  the staff app; a change in `shared/` redeploys both. Why: a customer-app fix must never put a new
  staff-app build in front of a restaurant in the middle of service.
- **App name and icon per address:** the staff project's `vercel.json` serves each type's
  `/manifest.webmanifest` by the address it was opened on (host-based rewrites), since the staff app
  is plain files (How each app is served).
- **SECURITY HEADERS RULE (owner, 2026-12-21):** every app sends the same security headers with every file: no other site may
  show it inside its own page (`X-Frame-Options: DENY` and the CSP's `frame-ancestors 'none'`), a file is only what its type
  says (`nosniff`), another site learns only our address, never the page (`Referrer-Policy`), and the camera and the location
  work only in the staff and customer apps, for the app itself (`Permissions-Policy`). HTTPS-only (HSTS) is added by Vercel.
  They are written in `apps/staff/vercel.json`, `apps/website/vercel.json`, `apps/admin/vercel.json`, `apps/customer/next.config.ts`,
  and for the shop PC in `shop-pc/server/src/tablets/static.ts`; `scripts/security-headers.test.ts` holds the one list and refuses
  a commit where one app misses one. Why five places: Vercel reads only plain JSON, and the shop PC serves the app itself.
  Why the rule: another site could hide the staff app under a fake page. Example: a waiter taps "Win a prize"; the Bill lies
  invisible under it, and the tap lands on Pay. Not covered yet: which scripts may run (pending-issues.md: Security headers).
- **Keys per environment (since launch, 2026-12-21):** each project's Production environment holds the production Supabase
  address, publishable key and push key; Preview and Development keep the development ones (DEVELOPMENT DATABASE RULE,
  section 4). Why: a preview of `dev` or a computer running the app must never write a real restaurant's rows. The staff app's values are set when its files are built, so a build is never moved
  between environments.
- **Not on Vercel:** `<organization_slug>.local.fasolya.com` points to each shop's own PC (Local
  address and HTTPS). The shop PC serves the staff app files from its own release, not from Vercel
  (shop-pc/installer/README.md, How an update reaches a shop PC).

### Local server jobs

| Job | Hybrid | Cloud (only if installed) |
|---|---|---|
| Serve the staff PWA on the LAN: hands out the staff app's plain files and the business type's PWA manifest and icons (see How each app is served) | yes | yes |
| Detect printers, route print jobs by section (the line's `id_menu` → `menu_printer` → `printer`) | yes | yes |
| Print, then mark printed (see Printing below) | yes | yes |
| Broadcast live changes to staff devices (WebSocket or SSE) | from `LISTEN/NOTIFY` | from **one** Supabase Realtime subscription per business, not one per device |
| Answer the staff app at a Supabase project's paths (shop-pc/server/README.md): table reads `GET /rest/v1/<table>` as the staff member's login, and function calls `POST /rest/v1/rpc/<fn>` as the same login, for every function the database grants to staff logins (owner, 2026-12-01: no hand-written list; the database's grants and checks decide, as on the cloud). Why: the staff app's one adapter then works unchanged on the shop PC, and a new function works there the day it is released. Example: a hand-written list missed the four stock-loss functions, so a dropped bag of rice could not be recorded at the restaurant | against local Postgres | forwards to Supabase |
| JWT claims shim, so RLS works the same as on Supabase | yes | no |
| Staff login (TOKEN SIGNING RULE in the design notes) | checks it and signs with its own local key | passes it on to the cloud's signing function; signs nothing |
| Sync worker and SYNC BARRIER | yes | no |
| The nightly recount, the monthly figures and the sync queue's cleanup, every hour and once the PC's clock is verified against the cloud (`hourly.ts`, `clock.ts: trusted()`; sql/RULES.md: MISSED NIGHT RULE, SYNC HEALTH RULE). Why: the cloud skips a hybrid business, so without it October's figures are never saved, and waiting for a verified clock stops a fast boot clock from freezing wrong/future monthly snapshots or wiping sync history | yes | no (the cloud does its own) |
| Erase deleted customers' delivery data, every hour (`hourly.ts`; sql/RULES.md: CUSTOMER ACCOUNT DELETION RULE) | yes | no (the cloud erases its own) |

- **Cloud mode with a shop PC (built 2026-12-01, shop-pc/server/src/tablets/proxy.ts, lifecycle.ts):** a PC approved for a business
  that works on the cloud serves at once: every database read and call, the owner's email login, photos and the staff login
  (only for its own business) are passed on to the cloud as they came, with the cloud's publishable key; it checks the
  cloud's own staff logins with the cloud's public keys for its live updates and pages; it prints from the cloud
  (list_print_jobs_cloud); and one cloud subscription per table feeds every tablet. No internet: the tablets show "no
  connection" (CLOUD_UNREACHABLE) and may continue at `<type>.fasolya.com` without printing.
  A PC whose business moved back to the cloud becomes this by itself (owner, 2026-12-02; sql/RULES.md: SYNC BARRIER, AFTER THE
  MOVE): same address, no new approval, staff only log in again. Why: otherwise the kitchen's tickets stop the day after.
- **Which printers (owner's decision, 2026-11-25):** receipt printers that speak ESC/POS, connected
  either way: network printers (cable or Wi-Fi to the router, so the kitchen and the bar can be far
  from the PC) first, then USB printers plugged into the shop PC (e.g. the cashier's). No Bluetooth:
  it drops the connection and reaches only a few metres. Both kinds appear on the Printers page and are
  given a name and their sections the same way.
- **Printers are known by name, never by address (owner, 2026-12-03; sql/RULES.md: PRINTER RULE):** nothing is set on the
  router and nobody types an address. The shop PC knows each printer by its factory number; staff tap Print test to see which
  one it is, name it ("Kitchen"), choose its paper (80 or 58 mm, each printer its own) and its sections. All of it is in the
  database, so a new shop PC prints as soon as it is approved.
  Why: the router changes a printer's address. Example: after a power cut the kitchen's printer gets the bar's old address;
  it still gets the kitchen's tickets.
- **Printing:** print first, then set `is_printed = true` only after the printer accepts the
  ticket. Why: marking it first loses the ticket when the print fails (paper out, printer
  off), so the dish is billed but never cooked.
  - Built (2026-12-01, shop-pc/server/src/printing/print.ts, ticket.ts, printers.ts). The time on a ticket is in the business's own time
    zone, never the computer's setting (owner, 2026-12-02, zone.ts). Tickets print as a picture (owner, 2026-12-01),
    so Arabic, Kurdish and Syriac dish names print joined and right to left on any ESC/POS printer; the ticket's words are
    Arabic, the app's default, from the business type's file (`shop-pc/server/src/business-types/<type>.ts`), and each dish shows its Arabic name, else the first it has. Network printers on every
    system and USB printers on a Linux or Windows PC (Windows: owner, 2026-12-22, usb-windows.ts, sent straight to Windows' USB printer
    driver, never through its print queue, which says "accepted" for a printer out of paper); USB on macOS later.
  - One ticket per bill and per printer: the worker prints all the unprinted lines of a bill
    that go to that printer together, then marks them all printed in one call (sql/RULES.md:
    PRINT TICKET RULE). It works because a waiter's "Send" and an approved app order save all
    their lines in one transaction (SEND ORDER RULE). Why: a ticket per item makes the kitchen
    match chicken, beef and drink back to one table by hand.
  - One local server per business means one print worker (sql/RULES.md:
    ONE ACTIVE SERVER RULE). It remembers the lines it is printing right now, so a line that
    arrives twice (the live update and the re-fetch after a reconnect) is printed once.
  - The only possible duplicates, one ticket each, which is better than a lost ticket: a crash between "printer
    accepted" and "marked printed" (each bill is marked at once, never the whole round), and a printer whose paper ends
    in the middle of a ticket.
  - A network printer is asked whether it is ready before anything is sent, and one printer that is off never holds the
    others back (sql/RULES.md: PRINT TICKET RULE).
  - A line still not printed one minute after it was added shows "Printer problem: table 5's
    order didn't print" on staff screens (from `is_printed` and `created_at`).
  - In cloud mode, marking it printed runs inside a cloud function, because the local server
    is a login there (sql/RULES.md: RPC ONLY RULE).
  (Replaced: an older line marked the line printed first and printed only if that one row
  changed.)
- **Bills and receipts (owner, 2026-12-06; sql/RULES.md: BILL PRINT RULE):** staff choose one printer for bills on the Printers
  page. It prints the bill when the waiter or the customer's app asks for it, so the table sees how much to pay, and the receipt
  when the bill closes: the dishes, the total, the discount, the payments by method and currency, the change, what was forgiven,
  the debt with the customer's name (never their phone), the tips. "Print" on the Bill page prints either again. Printed like a
  ticket: print first, then mark (shop-pc/server/src/printing/bill.ts). Why: the customer must see what they owe and keep what
  they paid. Example: table 4 pays 20,000 IQD and $20; the receipt shows both and the change.
- **Resync:** on every reconnect, clients re-fetch rows changed since the last seen `updated_at` or `id`.
- **Tenant scope:** the device token limits the server to one `id_business`.

### Customer orders — `reservation_order_pending`

- Customers always write to the cloud. Their orders go into `reservation_order_pending`, and staff
  approve them: one tap approves the whole order, through `approve_online_order` (one bill per
  order, one transaction), which puts each line on the bill with the same sale logic as
  the waiter's `send_order` (SEND ORDER RULE). No login calls `approve_online_order` with values of its own: in hybrid the
  local server calls it after reading the order from the cloud, and in cloud mode staff call
  `approve_online_order_cloud`, which reads the order itself (sql/RULES.md: WHO MAY CALL IT).
  Why: a waiter who could send those values could put a dish on a bill in any customer's name.
- Each waiting line keeps the price its payer was shown; if the price changed before approval,
  approval is refused and staff reject the order, so the customer orders again (sql/RULES.md:
  SHOWN PRICE RULE). Why: otherwise a customer who ordered at 5,000 could be billed 6,000.
- This table exists **only on the cloud**: the local server has no such table, and it is never
  synced. The local server watches it through Realtime and, after a reconnect, re-fetches it to learn
  which orders were accepted or rejected. Why: one writer per table, so it can never conflict.
  In hybrid the cloud answers first (owner, 2026-12-07): an accepted order is marked approved on the cloud, and only then do
  its dishes go on the shop PC's bill and print; no internet, nothing goes on a bill and the order keeps waiting. A reply
  lost on the way back is finished by the shop PC after every reconnect (sql/RULES.md: Approval order, APPROVAL CHECK).
  Why: the cloud is the source of truth for an app order. Example: with the bill first, a burger accepted as the internet
  dropped was cooked and served, the cloud expired the order, and the shop PC then took it off the bill.
- A debt put on a customer's app account counts only once the customer confirms it in the app;
  the question and the answer live in `debt_confirmation`, cloud only, made by a cloud trigger
  that also runs for synced debts, so a debt written by hand on the shop's PC is asked about too
  (sql/RULES.md: DEBT CONFIRMATION RULE).
- A debt on a customer with the app is asked before it exists (owner, 2026-12-05): staff choose a guest seated at the
  bill by nickname, never a phone or an email, and ask an amount; the customer confirms on their phone with a phone of
  their own the business may call, or denies; the bill closes on them only once they confirmed, and staff see their name
  and phone only then. The requests live in `debt_request`, cloud only (sql/RULES.md: DEBT CONFIRMED FIRST RULE).
  Why: joining the table proves someone sat there, not that they agreed to pay later. Example: four friends leave table 5;
  the cashier cannot put the 60,000 bill on Sara unless Sara's phone says yes.
- Customer writes never touch money tables directly; they only go through this table.
- `join_table` is also created only by the cloud (sql/RULES.md: JOIN TABLE OWNERSHIP RULE).
- Customer chat (`customer_chat`, `customer_chat_message`, `customer_block`) is cloud only,
  never synced, and no business can read it: only the two customers in a chat. One to one,
  starts with a request the other person accepts, restaurant only, deleted for both people as
  soon as either one leaves (their join ends: the bill closes, or they leave early); blocks
  last until the blocker removes them (sql/RULES.md: CUSTOMER CHAT RULE).

### Database rules

1. Schema changes are additive only (add, never remove or rename). The same holds for function inputs
   from one release to the next (Releases and updates, Going back). Only the owner makes an exception, by name: the
   theme_id columns of staff and customer were removed (owner, 2026-12-01; 0196, 0197), because color_mode alone holds
   the three choices; the functions keep their p_theme_id input, accepted and not saved, so going back stays safe.
   And create_product's p_is_prepared (owner, 2026-12-15; 0357): the Menu page only adds prepared products and a bought
   one comes in on a supplier's paper, so the input is gone (sql/RULES.md: MENU MAKES PREPARED RULE); the release check
   lets it go because it is listed in `scripts/release/inputs-removed.json`, and a shop PC back one version cannot add a
   product from its Menu until it updates again.
   And product_finish.source with receive_stock's p_source (owner, 2026-12-19; 0372): since 0371 every new batch comes on
   a supplier's invoice, so whether it was bought is whether it has its invoice (id_invoice); p_source is listed in
   `scripts/release/inputs-removed.json` the same way.
   And the legacy pre-0424 late online payment RPCs (`list_late_online_payments`, `list_late_online_payments_server`,
   `give_back_online_payment`, `give_back_online_payment_server`, and local `record_online_payment_given_back`; owner,
   2026-12-27; 0438, 0439): since 0424/0425/0426 all reservation overpayments live on `reservation_transaction`
   (`type = 'overpayment'`) and are returned via `refund_overpayment` (`list_overpaid_bills`); listed in
   `scripts/release/inputs-removed.json` the same way.
   And the 14 dead legacy SQL functions (plus storage policy `products_read_menu`) with zero callers in `HEAD` or any
   released version (`v1.0.0`–`v1.0.4`): cloud `read_bill_joins`, `find_or_create_app_business_customer`, `fn_menu_photo`,
   `get_sync_checksum` (0440); local `remove_app_line_after_cancel`, `list_removed_app_order_lines`,
   `start_sync_comparison`, `finish_sync_comparison`, `sync_barrier_compare`, `sync_barrier_requeue`,
   `fn_sync_compare_columns` (0441); and both-server `fn_business_has_records`, `fn_jsonb_trim_scale`,
   `fn_sync_checksum` (0442; owner, 2026-12-27); the four formerly granted cloud RPCs are listed in
   `scripts/release/inputs-removed.json` the same way.
2. Every schema change is applied to the **cloud first**, then each local server pulls and applies
   it (sql/RULES.md: SCHEMA DEPLOYMENT RULE). Why: a local server can then never push a column the
   cloud does not have.
   Changes reach live databases as numbered migrations in `sql/migrations/` (section 4).
3. Each table exists where it is used: on both servers, on the cloud only, or on the local server
   only. The ONE list is in sql/INDEX.md, WHERE EACH TABLE EXISTS, and each table's `sql/`
   file says the same on its `EXISTS ON` line. Never remove a table.
   Why: a table that can never hold a row on a server is clutter there, and an empty copy invites
   code that reads it on the wrong server and silently finds nothing (an approval that looks for
   pending orders on the local server would find none, and every online order would fail).
   **SYNC QUEUE GUARD — strict, no exceptions (owner, 2026-12-06):** a test checks every table of both
   databases against that list: a new table in no group, a synced table without its sync queue trigger,
   or a not-synced table without its reason written on its line fails (sql/RULES.md: SYNC QUEUE GUARD).
   Why: a table the queue forgets keeps its rows on the shop PC only, and nobody sees it until the move
   back to the cloud. Example: printer without its trigger; a new shop PC would know no printer.
   **Every new table that both servers hold and the shop PC writes goes in group 1, with its sync queue trigger, in the
   same change that creates it (owner, 2026-12-19).** The commit check refuses, on every commit and with no database, a
   group 1 table whose trigger no shop PC migration creates (`scripts/check-consistency.py`); the database test also
   refuses a trigger that skips changes (off, or not after every insert, update and delete of each row). Why: the queue
   is the only thing that copies the shop PC to the cloud; an empty queue must mean the cloud has everything.
4. Each money or state operation is one stored function in one transaction. No login (staff,
   owner, customer, or a local server on the cloud) ever writes a table directly, on either
   server: logins only read and call the functions granted to them, and only the functions
   write (sql/RULES.md: WRITE-FLOW RULE, RPC ONLY RULE). Why: the permission check lives inside
   each function; with write rights on a table, anyone could skip it, e.g. set a saved order
   line's price to 0 without any check.
5. Cache columns are written only by their triggers.
6. No hard deletes, except a short fixed list. Rows are soft-deleted (`is_deleted`) or get a
   status. Only the tables on the "may be hard-deleted" list may be deleted, each only in
   its stated case, e.g. removing a discount from an open bill, a product photo, old
   finished `sync_queue` rows, customer chats when either person leaves. Logins have no DELETE
   privilege at all; the role that owns the functions has it only on those tables. Full list: sql/RULES.md,
   SOFT-DELETE RULE. Why: bills, payments, stock and reports point to these rows; deleting
   the product "Burger" would leave last month's bills pointing to nothing.
   A business itself is never deleted; it is closed and keeps its data (sql/RULES.md: CLOSED
   BUSINESS RULE).
7. Only the source of truth accepts writes. The mirror accepts writes only from sync. Exceptions:
   the cloud-only tables above.
8. **LOCK BEFORE READ — strict, no exceptions.** Every INSERT or UPDATE whose result depends
   on another value in the database (a status, total, balance, stock level, counter, "is the
   bill still open", "does it already exist") locks what it depends on **before** reading it,
   in the same transaction: `SELECT … FOR UPDATE` on the row, or on the one parent row every
   writer of that group locks; a UNIQUE constraint for "only one may exist"; or a one-statement
   compare-and-set (`UPDATE … WHERE status = 'pending'`). Locks are always taken in the same
   order (business lock → a booking's place → booking → bill → business_customer → order tracking → product → its menu section → batch →
   product price → invoice → supplier → supplier summary → business summary; see sql/RULES.md). It applies in both
   modes, and every function and trigger file lists what it locks (`LOCKS:` in its header).
   Why: without it, two actions at the same second both act on the old value: two cashiers
   sell the last can, a refund lands on a closing bill, an order is marked "done" twice.
   Full rule: sql/RULES.md, LOCK BEFORE READ RULE.
9. **BUSINESS ISOLATION — strict, no exceptions.** A request made for one business reads and
   changes only that business's rows: nothing done for business A ever touches business B.
   - Every table that belongs to a business has `id_business`. The few global tables are
     listed in the rule; the commit check refuses any other table file without it.
   - Every link between two business tables is a two-column foreign key `(id_business, id_x)`.
   - Every lock, read and write in a function, trigger or job filters by `id_business`. A
     staff, owner or local-server request takes it from its login, never from an input; a
     trigger from its own row; a job from its `p_id_business`. An id that is not in that
     business raises `NOT_FOUND`.
   - A customer request changes only that customer's own rows (joins, pending orders, chats,
     blocks), never a business's records.
   Why: on the cloud the same id belongs to many businesses (every local server numbers from
   1), and RLS does not apply inside functions, so one missing `id_business` mixes businesses:
   Adam's bill 412 would add up Riva's bill 412.
   Full rule: sql/RULES.md, BUSINESS ISOLATION RULE.
10. **REQUEST VALIDATION — strict, no exceptions.** No request is ever trusted. Every
    function, for every table, first locks and reads the actual rows it acts on and checks
    every condition the action needs (the row exists in this business, its current state
    still allows the action, referenced rows exist, values are in range). Only then does it
    write; otherwise it raises an error code and saves nothing. Why: two tablets or a
    "Try again" can send a request that no longer fits the row, e.g. a second cancel of an
    already-cancelled item. Full rule: sql/RULES.md, REQUEST VALIDATION RULE.
11. **MINIMUM INPUT — strict, no exceptions.** A function takes only what the user alone can
    know: which row they picked, how many, the money handed over (amount, currency, method),
    their choice, and a note. Everything else (prices, costs, totals, rates, batches, the
    business, staff, customer, dates, flags) is read from the database or the login, never
    taken as an input, and every input is still checked (rule 10). A cost or a batch is an
    input only where the user alone knows it: the supplier's price when stock is received or
    corrected, and the batch staff found damaged, expired, returned or used; a sale never
    takes one. Example: an order line takes only the bill, the product, the quantity and a note. Why: every extra input can be
    faked; an order that took the price could bill a 15,000 IQD grill at 1,000. Full rule:
    sql/RULES.md, MINIMUM INPUT RULE. Enforced by the input list test: a function or input not on it
    fails, and a price, cost or rate is allowed only where that rule names it (ATTACK TEST RULE).
12. **THE DATABASE IS THE GATE — strict, non-negotiable (owner, 2026-11-23).** The database is the
    real boss and the gate for everything. Every rule about what may be saved is held by the tables
    themselves wherever Postgres can express it: NOT NULL, CHECK, UNIQUE, EXCLUDE, two-column foreign
    keys, and guard triggers for rules across rows or tables. The database functions check the same
    rule first only to give a friendly error code; the apps (Next.js) and the local server program
    check only to help the user (disable a button, show a message early) and are never trusted.
    A rule held only by a function, or only by app code, is a bug. The only rules a table cannot hold
    are "who may do it" (the login and its permissions) and "what the request may contain": those
    live in the database functions and RLS, never in app code. Every new rule gets its table rule in
    the same change, and an attack test that writes the bad row straight into the table, past the
    function, and is refused. Why: a function can be skipped or broken by the next change; a table
    rule cannot. Example: the "no overlapping bookings" check lived only in create_booking; a future
    "move booking" function that forgot it would have let room 12 be booked twice. Full rule:
    sql/RULES.md, DATABASE IS THE GATE RULE.

### Installation and pairing

- **The installer (closed decision, owner 2026-11-25):** one file per system, no Electron: a
  `Setup.exe` for Windows, a `.deb` for the Linux mini-PC, a `.pkg` for macOS. Windows and Linux are
  built first (most shops use Windows; the Linux mini-PC is the recommended one); macOS later. Each
  sets up PostgreSQL and our server program as services that start with the computer, then opens the
  browser at `/setup`.
  Why not Electron: it runs only while its window is open, so a closed window would stop every tablet,
  and it carries a whole browser that low-RAM PCs cannot spare.
- **The minimum shop PC (owner's decision, 2026-11-25; a starting point until measured):** 4 GB of
  memory, 64 GB of storage on an SSD (not an old hard disk), Windows 10 or 11, or Linux. The installer
  checks the PC first and warns "This PC is too weak" before installing. Once the server program is
  built, it is measured on a cheap mini-PC with 6 tablets and 3 printers working at once, and this
  line is updated to the real number.
  Why: a PC that runs out of memory at the busiest hour slows every order. Example: on a 2 GB PC on a
  Friday night, with 6 tablets, 3 printers and the sync running, orders take 10 seconds to send.
- **Every shop PC, hybrid or cloud (owner, 2026-12-01):** one installer bundles PostgreSQL and the Node service, both
  registered as OS services with auto-restart (Windows restarts our program, and our program restarts PostgreSQL within
  seconds, `shop-pc/server/src/database/database-watch.ts`; on Linux systemd restarts both). First run: create the database and roles, run all migrations, open
  `/setup`. Every app update runs any new migrations before the server starts. If one fails, it is rolled
  back, the server starts on the version it had, and the failure is reported (SCHEMA DEPLOYMENT
  RULE): a failed update never stops the business.
  Why PostgreSQL also for a cloud business: the PC keeps its own database ready, so "Switch to the shop PC" never needs a
  second install. Example: a cloud restaurant with a printer PC decides to work offline; without PostgreSQL there,
  someone would have to reinstall the PC on that day. (Replaced: "Cloud with printers: install only the Node service".)
  On Windows, Setup also brings Microsoft's Visual C++ files, which PostgreSQL cannot start without (owner, 2026-12-03). Why: a
  clean Windows does not have them. Example: on Riva's new mini-PC the database could not be made, and Setup failed every time.
  Built (2026-12-01, shop-pc/installer/README.md): Setup.exe for Windows and a .deb for Linux (x64 and arm64), with the
  launcher that swaps versions and goes back from a version that will not start. Not yet tried on a real Windows PC or
  Linux mini-PC; the macOS .pkg is later.
- **A shop PC never sleeps (owner, 2026-12-02):** not when nobody touches it, not with its lid closed, not on battery; the
  screen may turn off and a person may shut it down. Windows: the program sets it at every start (`shop-pc/server/src/computer/awake.ts`);
  Linux: a file in the package (`shop-pc/installer/deb/fasolya-sleep.conf`).
  Why: everyone works on tablets, so the PC looks unused and goes to sleep, and then no tablet is answered and nothing
  prints. Example: Riva closes the lid of her laptop under the counter at 17:00, and every tablet shows "server offline".
- **A shop PC's clock is right, or the owner is told (owner, 2026-12-02; LOCAL CLOCK RULE in the design notes):** the PC sets
  its time by itself (Windows: `shop-pc/server/src/computer/clock.ts` at every start; Linux: the package) and compares it with the
  cloud's; more than 5 minutes apart, the owner sees a line on every screen on the shop PC's address until it is right, and
  the developer's log gets SYNC_CLOCK_DRIFT. It never blocks work. Why: every bill,
  payment and expense gets its time from that clock. Example: the power goes out at night and Riva's PC wakes up on
  1 January 2020; she sells all day, and the evening's report of "today" shows 0.
- **Pairing:**
  1. Any staff member (or the owner) logs in on the setup page with their normal login. The PC
     only waits for approval: it is not the server yet, and the current one keeps working
     (sql/RULES.md: SERVER APPROVAL RULE). The PC sends its secret, made from its own key; the cloud keeps only its
     fingerprint, and only the owner can change which one counts (sql/RULES.md: SHOP PC SECRET RULE; owner, 2026-12-03).
     **Zero-permission pairing note (owner, 2026-12-25):** the Download window (`fasolya.com/#download`), the shop PC's
     setup page (`/setup`), and Settings → General → Shop PC all advise the business owner to create a dedicated active
     staff account with **no permissions** to pair the shop PC and keep it with no permissions. Why: if someone setting
     up the PC sees or steals those credentials (or they are written down beside the PC), they cannot change any orders,
     money, stock, or settings.
     Why: no other computer can pretend to be the shop's PC. Example: Omar reads the PC's id in the Log and tries it from
     his laptop at home; it opens nothing, and with his own login the laptop only waits for the owner.
  2. Only the owner approves it, from their own account, from anywhere, or rejects it.
     Approving a server makes it the business's one active server and switches an older one
     off for good; the approve screen first warns that anything the old one has not sent is
     lost (sql/RULES.md: ONE ACTIVE SERVER RULE).
  3. The cloud's signing function issues the server's device token and sync token; the server
     keeps them in memory, asks again at every start, and connects. It saves no file about its business: its own database says
     which one it serves, or the cloud does. The key that signs cloud logins never leaves that one cloud
     function: no app, browser or shop PC holds it (TOKEN SIGNING RULE in the design notes).
     Why: it can sign a login for any business; copied from one shop PC, it would open every
     business on the cloud.
  4. The server lists the printers it finds (Printers page); staff name each one and choose its sections (PRINTER RULE). A
     new PC for the same business finds them already named.
- **Disconnecting and signing out a shop PC (owner, 2026-12-25):**
  - **From the cloud (Settings → General → Shop PC):** when the business works on the cloud (and no switch is under way), the
    owner's email login can tap **Disconnect** (`disconnect_local_server`, `0409`): it clears `business_sync.id_local_server`
    and cuts off that PC's cloud logins at once (in hybrid mode the owner moves back to the cloud first).
  - **On the shop PC itself (`/setup`):** the owner taps **Sign out this PC** (`POST /setup/v1/sign-out`), enters their
    username and password (checked locally in hybrid mode so it works offline; skipped at `localhost` when the business is
    already closed because closed businesses refuse all logins), confirms any unsent changes, and the PC stops every worker,
    wipes its local database, photos and `<data>/tls` certificate, closes its HTTPS and emergency listeners, and returns cleanly
    to **unpaired** without re-requesting pairing.
- Tablets and phones open `https://<organization_slug>.local.fasolya.com` and install the staff
  PWA. A small Linux mini-PC is recommended for low-RAM sites.

### Releases and updates (closed decision, owner 2026-11-25)

- **One GitHub Actions workflow makes every release, always in this order:**
  1. run the new migrations on the development database and pass `sql_test/` (DEVELOPMENT DATABASE RULE);
  2. run them on the production cloud database (SCHEMA DEPLOYMENT RULE: the cloud first), and upload every cloud function
     (`cloud/functions/`) to the development project, then to production, each after its migrations
     (`scripts/release/deploy-functions.ts`; owner, 2026-12-12). Why: the cloud runs its own uploaded copy of a function,
     and a push never changes it. Example: staff-login's fix was committed, but the cloud kept the old one, so the staff app
     on `restaurant.localhost` could not sign in;
  3. only then publish the apps (staff, customer, website, admin) to Vercel production: the Release is run on `dev` and moves
     `main` to the released commit, and Vercel builds production from `main` (owner, 2026-12-21; Deploying on Vercel);
  4. upload the shop PC package (the local server, the staff app's files and the migrations) to Supabase Storage under
     its version number, and add it to `releases.json` there: every version with its file name and checksum. Every
     version is kept. The installers (Setup.exe, the .debs) go into the same bucket, listed with their version, so a shop
     downloads them from Supabase Storage (owner, 2026-12-01). Why: the repo was private then, so a GitHub release could not
     be downloaded by a shop (it is public now; the installers stayed in Storage); they are over 50 MB, so the project's Storage upload limit is raised on Supabase Pro.
     (Replaced: the installers on the version's GitHub release.)
  A release where only screens changed since the last one (nothing in `sql/`, `sql_test/`, `cloud/functions/` or
  `scripts/release/`) skips every database step and the functions (owner, 2026-12-20), and no release runs the attack suite
  on the development database again (`dev-database.yml` already runs the full suite on a throwaway database and the
  Supabase-specific checks on dev). Why: a screen change waited an hour for database tests that
  could not find anything new, and that shared database's "nothing changed" checks failed on writes that were not the test's.
  A release where only the customer app, the website or the admin app changed (with their notes: `docs/`, the `*.md` files at
  the top) also builds and publishes no shop PC package, and is still tagged (owner, 2026-12-21): shop PCs stay on their version.
  Why: the package holds none of those apps, and building it took about 4 minutes of every release. Example: a new line on the
  customer's Account page goes live in about 8 minutes instead of 12; a change in `shared/` still builds the package, since the
  staff app inside it uses it.
  Built (2026-12-01): `.github/workflows/release.yml`, `scripts/release/`, `shop-pc/installer/`
  (shop-pc/installer/README.md). Step 3 since launch (2026-12-21).
  Why this order: new screens must never reach anyone before the database they call. Example: release 1.9 adds
  search; if Vercel published the customer app on the push while the cloud was still on 1.8, every customer who
  opened search would get an error until the migration ran.
- **No release table:** the installed apps and shop PCs learn about a new version from files (`version.json`,
  `releases.json`), not from the database. Why: only the workflow writes them and only the apps and shop PCs read
  them; the database never acts on a version, because the cloud is always updated first.
- **Shop PC:** checks `releases.json` every hour and downloads a new version in the background. It deletes its old
  version only after the new one has started and works. Why: a broken download that already deleted the old version
  would leave the shop with no server. The staff app files come in the same package, so tablets always get exactly the
  version of their own server.
- **When the shop PC installs (owner, 2026-12-03):** it downloads any time, without holding up orders or printing, but never
  installs by itself: a person decides when. Once the version is downloaded, the owner sees a line on every screen on the shop
  PC's address ("Version 1.9 is downloaded…") and installs it with "Update now" in Settings → General. Installing
  restarts only our server program (the computer keeps running): it finishes the tickets it is printing,
  runs the new migrations, and starts the new version, usually in a few seconds. Tablets show "server offline" for
  those seconds and reconnect by themselves.
  A new PC that does not work yet (its program too old to copy the business) has nobody who can log in: "Update now" is then on
  its setup page, for whoever sits at that PC, never from a tablet. Example: Riva sets up a PC with last month's Setup file.
  Why a person: only they know when the shop is quiet; the same seconds at 9 pm on a Friday stop the kitchen's tickets.
  The cost, told to the owner: a shop that never taps stays on its old version, also without its security fixes.
  (Replaced 2026-12-03: it installed by itself at 4 am in the business's time zone. Example: a bar open until 5 am was
  updated in the middle of its night.)
- **Every release is signed, and the shop PC checks it:**
  - The workflow signs each shop PC package and `releases.json` with a private signing key. The shop PC holds the
    matching public key from its install and refuses any package or list whose signature does not match.
  - It refuses a version older than its own unless the signed `releases.json` marks the newer one "withdrawn" (Going
    back, below). Why: otherwise someone could push an old version with a known bug.
  - The signing key is a GitHub Actions secret, never in Storage, Supabase or any shop PC, and the release job waits
    for the owner of Fasolya's approval (a GitHub environment with them as the required reviewer).
  - Only the workflow writes the release files in Storage; shop PCs only read them.
  - The installer and the server program are code-signed for Windows (a code-signing certificate) and macOS (an Apple
    Developer account, with notarization), so the system never shows "unknown publisher" or blocks them. (The workflow
    signs Setup.exe once the owner's certificate is in its secrets; until then Windows shows "unknown publisher".)
  Why: the shop PC runs the package with full power over the shop's database and keys. Example: a Supabase key leaks
  and someone uploads a fake "1.9" that copies every shop's bills; without the signature, every shop would install it. A checksum alone does not help: whoever changes the package changes the checksum too.
- **Phones, tablets, laptops:** the installed app (both apps) compares its own version with the `version.json` of the
  address it was opened from, when it opens and every 30 minutes. A new one shows "New version ready" with Refresh; it
  never refreshes by itself. Why: a refresh in the middle of an order loses what the waiter typed.
- **Upgrading PostgreSQL itself on the shop PC:**
  - A small update (e.g. 17.2 → 17.3, security fixes) comes with a normal release and PostgreSQL restarts within
    minutes of the owner's "Update now", in seconds (built 2026-12-01, shop-pc/installer/README.md, Node.js and PostgreSQL updates). On Windows the
    release carries PostgreSQL's program files and the version that names them moves the service to them when it starts,
    going back to the old ones if they do not start. On Linux the system's PostgreSQL gets its fixes from apt, but
    only when the shop PC asks, once a version the owner just installed has worked for 2 minutes (apt's own automatic updates
    are kept away from it; replaced 2026-12-03: every night at 4:30). Node.js the same way: each
    release names the one it runs on and brings it. Why: a shop PC that never gets PostgreSQL's security fixes stays open
    to a known hole; one that gets them at the hour apt picks restarts the database in the middle of dinner.
  - A big upgrade (e.g. 17 → 18) never comes inside a normal update. It is its own release, every few years: the shop
    PC first saves a full copy of the database on its own disk, then upgrades into a new data folder and leaves the old
    one untouched. If anything fails, it starts again on the old version and reports it, as a failed migration does
    (SCHEMA DEPLOYMENT RULE).
    Why: a big upgrade converts the whole database folder. Example: support for PostgreSQL 17 ends in 2029, so shops
    must move; an upgrade that failed halfway with no copy would open the shop on Friday with no database.
  - Supabase upgrades the cloud's PostgreSQL itself, so every release passes `sql_test/` on both the shops' version
    and the cloud's version.
- **Going back:**
  - Going back to an older version changes only the program and the screens, never the database: a migration is
    never undone. A bug in a database function is fixed going forward, by a new migration in a new release.
    Example: 1.9 breaks close_bill; a shop PC back on 1.8 still has 1.9's close_bill, because it lives in its database.
  - Going back one version is always safe: a release never removes or renames a function input that the version
    before it sends, and a new input always has a default. The release workflow refuses a release that breaks this,
    by comparing the input list test (sql_test/attack/11_input_list.sql) with the previous release's. Example: 1.9
    renames send_order's p_note; a shop back on 1.8 still sends p_note, and every "Send" fails.
  - Only the owner of Fasolya decides to go back: they mark the version "withdrawn" in `releases.json`, and every shop
    PC on it downloads the version before again from Storage and tells the owner in red "This version has a problem"; it goes
    back when they tap "Update now", never by itself (owner, 2026-12-03). Business owners never
    choose versions, only the moment. Why: an owner cannot tell which version is safe, and a shop alone on its own version is hard to
    help.
  - The apps on Vercel go back with Vercel's "Instant Rollback" to the deployment before.

### Local address and HTTPS (closed decision)

**Why it is needed:** browsers allow installing the PWA, push notifications and offline use
only on HTTPS. On a bare LAN address like `http://192.168.1.20` the staff app can do none of
them. A self-made certificate would show "Not secure" on every tablet until someone installs it
by hand; a real certificate is trusted everywhere, but only for a real name on a domain we own.

**How it works** (built 2026-12-01: shop-pc/server/src/network/https.ts, cloud/functions/shop-pc-dns; steps 1-4):
1. **Name:** each local server gets `<organization_slug>.local.fasolya.com` (e.g.
   `riva.local.fasolya.com`). Staff always use this address, even if the server's IP changes;
   only during a long internet outage do they use the emergency page (step 5).
2. **Certificate:** after pairing, the local server requests a Let's Encrypt certificate for its
   name. The private key is created on the local server and never leaves it. Let's Encrypt asks
   for proof that we own the name (a DNS TXT record); the local server asks the cloud, with its
   device token, to create that record. The DNS provider is Cloudflare (owner's decision, 2026-11-26; the domain
   stays registered at Namecheap, whose DNS cannot be changed by our cloud functions). Only the cloud holds the
   DNS provider's key (a Cloudflare token limited to fasolya.com's records), and it only
   creates records for that device's own business name, never more than one of each kind: a new value takes the old
   one's place (2026-12-22). Why: the domain holds a limited number of records (200 on Cloudflare's free plan).
   Example: one PC asking for a certificate again and again filled it, and no other shop could get one.
   One shop PC asks at most 60 times within an hour (sql/RULES.md: DNS CALL LIMIT RULE, 2026-12-22). Why: every shop's
   records are written with that one key, which Cloudflare limits; a PC asking in a loop stopped every other shop's.
   Why: the same idea as the SYNC CREDENTIAL RULE: the local PC never holds a key that could
   change other businesses' records.
3. **Renewal:** automatic, about every 60 days (certificates last 90). Internet is needed only
   at renewal, so an outage shorter than about a month changes nothing. The PC always serves the certificate it holds
   first and renews beside it (owner, 2026-12-02), unless it is another business's (a PC given to a new one: its program starts once
   more by itself and gets its own; owner, 2026-12-03); a renewal still failing with fewer than 20 days left writes
   CERTIFICATE_NOT_RENEWED to the developer's `system_error_log` once a day. Why: a PC restarted by an update while
   renewals failed served nothing in the morning, with 25 good days left. A PC with no certificate yet tries again after 15
   minutes, not an hour, and every try is given up after 10 (owner, 2026-12-04). Why: a new PC whose internet dropped for a
   moment while it asked could not be opened by any tablet for an hour.
4. **Public record:** on start, and whenever its IP changes, the local server asks the cloud to
   point the name to the address of the network card the tablets are on (owner, 2026-12-02; shop-pc/server/src/network/network.ts):
   one card, that one; several (Windows' Linux tools, VirtualBox, a VPN add hidden ones), the owner chooses on the
   setup page, the card that leads to the router used meanwhile. The card is remembered, not its address, so a new address
   from the router (DHCP) is followed. Why: the first address the PC listed was taken before; Riva's laptop listed its
   Linux tools' 172.20.48.1 before its Wi-Fi's 192.168.1.20, and every tablet showed "server offline".
5. **Emergency mode, when the name cannot be found (owner, 2026-11-29; hybrid only).** Tablets turn the name into
   an address through the internet's public record, so during a long outage (exactly when hybrid matters) they cannot
   find the shop PC, although it is on the same Wi-Fi. Then staff keep working on a plain `http` page of the shop PC.
   Why: the owner wants no router touched, no setting on any tablet and no box, and outages are rare.
   On Android tablets the Android app (step 6) makes this page unnecessary; it stays for iPads, iPhones and computers.
   Example: Riva's internet drops on Friday at 9 pm for 3 hours; the waiter taps "Internet is down: keep working
   here", logs in, and orders and kitchen tickets keep going on the shop PC.
   (Replaced: the shop PC answered the name itself as a small DNS server, and the router was set once to send every
   device to it, with a fixed address for the PC. Rejected first: the PC's own certificate on every tablet, a fixed
   address the PC takes without the router, a list of addresses the app searches, a store app, a Wi-Fi box. "A store app" was
   reopened by the owner on 2026-12-22, as an Android app downloaded from the staff app, not from a store: step 6.)
   - **The announced name:** the shop PC announces itself on the Wi-Fi as `<organization_slug>-fasolya.local`
     (mDNS, the way printers are found), with its current address, so the name follows the PC to any address. Only
     the active server announces (sql/RULES.md: ONE ACTIVE SERVER RULE). If another device already uses the name, the
     network renames it (`riva-fasolya-2.local`), and the shop PC shows and hands out the name it really got.
     Why the suffix: a printer or laptop called "riva" must not take the shop PC's name.
   - **The door opens only when needed:** every minute the shop PC asks the router for its own name, as a tablet
     does. Once the answer was missing or wrong 3 looks in a row (an outage, or a router that blocks public names
     pointing to local addresses), it serves the staff app on plain `http` at `http://<slug>-fasolya.local` and at its
     address; otherwise those addresses only send staff to the normal one. Why: a plain page is the one unprotected way
     in, so it stays shut on normal days. Why 3 in a row (owner, 2026-12-05): one answer the router dropped opened it for
     6 minutes on a normal Tuesday; a real outage still opens it in about 3 minutes. A router that always blocks the name
     keeps the shop in emergency mode; the shop PC's screen then says so.
   - **The link:** while connected, the installed app keeps the shop PC's address and announced name. When it cannot
     reach the shop PC, its "server offline" screen shows "Internet is down: keep working here" with the `.local`
     link, and under it the saved address, for a tablet that does not understand `.local` names (some older Android).
     Cloud businesses never see it: without internet there is nothing to reach.
     The app's offline worker keeps only the app's own files on the tablet, never the shop PC's answers (`apps/staff/public/sw.js`;
     its test tries every door of the shop PC). Why: the shop PC answers on the app's own address, so a kept copy spoke in its
     place. Example: the PC is off at 9 pm; the tablet shows the tables of 8 pm as if they were now, and this screen never comes.
   - **The shop PC's own screen** (its page, after any staff login) shows the address staff open and a QR code that
     opens it, following the internet (owner, 2026-12-05): `https://<slug>.local.fasolya.com` while the name can be found,
     the PC's number on the Wi-Fi while the door is open (docs/staff/setup/README.md, The app's address). Why: a new
     tablet must install the app from the https name, and only the number reaches the PC during an outage.
   - **The emergency page** shows the business's name in big letters and "Emergency mode", so staff see they reached
     the right PC. Staff log in again (another address keeps its own login; theme and language return from the
     account). It is the normal staff app against the shop PC, printing included, but a browser tab: no install, no
     push, no offline (browsers allow those only on padlock pages). Emergency logins work only through this door
     and only while it is open.
   - **When the name works again:** the page shows "Internet is back. Finish what you're doing, then go back to the
     app", and the emergency logins end 5 minutes later, never at once. Why: a waiter with dishes tapped but not sent
     would lose them. On Android the page often closes back into the app; on iPad and iPhone the message says to
     close it and open Fasolya from the home screen (Safari cannot open a home-screen app from a link). The installed
     app reconnects and re-fetches what changed (Resync), so nothing is typed twice.
   - **The risk, accepted by the owner (2026-11-29):** on a plain page the password and the orders cross the Wi-Fi
     unprotected; someone on the same Wi-Fi with the right tools could read or change them during an outage, e.g. a
     customer who knows the shop's Wi-Fi password. Customers on a different Wi-Fi from staff removes most of it. A
     stolen login ends with the outage; a stolen password does not, so that staff member changes it.
   - **What the code must do for it:** everything the staff app needs works on a plain page. The request key
     (sql/RULES.md: REQUEST KEY RULE) is made with `crypto.getRandomValues`, never `crypto.randomUUID`, which
     browsers allow only on padlock pages (shared/services/request-key.ts: newRequestKey; a test refuses any
     crypto.randomUUID in the apps).
     Copy link, push and the offline worker already switch themselves off there. The container (section 5) picks
     `LocalServerAdapter` for a `.local` name or a LAN address, which only the shop PC serves.
   - **Built (2026-12-01):** shop-pc/server/src/network/emergency.ts (the name check every minute, the announced name with
     multicast DNS, the plain door on port 80, its own logins, 5 minutes "back"), apps/staff/app/shop-pc-emergency.tsx
     (the "cannot be reached" screen with the saved link, the emergency page's line), the shop PC's setup page (its
     address and QR code). Not yet tried on real devices: **test first** on real devices with the internet off: an
     older Android tablet opening the `.local` name, how the page opens over the installed app and closes back on
     Android and iPad, whether Chrome shows a "not secure" page before a plain address, and a staff phone with
     mobile data on still reaching the shop PC.
6. **The Android app (owner, 2026-12-22; `apps/staff-android/`, docs/staff-android/README.md; hybrid and cloud with a shop PC).** It shows the
   staff app at its normal secure address and finds the PC by itself when the public name cannot: it asks the Wi-Fi for the PC's
   announced name (step 5) and uses only the machine that proves it holds the certificate of step 2. So in an outage staff go on in the same
   page, encrypted, with no new login, and the emergency page never opens in it (plain http is refused).
   Why: anyone on the shop's Wi-Fi can make the name fail, open the plain door and read a password there. Example: a customer does it on
   a Friday; the waiter with this app notices nothing, the one in a browser types his password on the unprotected page.
   - Staff download it inside the staff app: on an Android device the install window shows two cards, the Android app ("for tablets in the
     shop, works with no internet, and rings with the screen off") and the web app ("for your own phone, alerts reach you anywhere"), and the login on a
     shop PC's address has "Get the Android app". Why two: the Android app hears the shop PC only on the shop's Wi-Fi.
     Not in the Play Store (owner). It is offered only once a version is published (`android.json` in the `releases` bucket).
   - It rings with the screen off (owner, 2026-12-22: "option one"): it stays connected to the shop PC by itself, as the person signed in on the
     device, for a new online order and an app order that is ready (the two staff get as a push, PUSH RULE point 6), with a small
     permanent notice Android asks for. Turned on with the same switch as everywhere ("Notifications on this device"); blocked, a button
     opens the device's own settings. Why not Google's push: that needs a Google project, its key in our cloud, and internet. The cost, told
     to the owner: some battery, and one "Allow" so Android does not put it to sleep (docs/staff-android/README.md, Alerts).
   - It is made by its own workflow (`.github/workflows/android.yml`), not by the Release: it holds no screen, so it changes rarely.
   - Written 2026-12-22, its connection tested against real encrypted servers and the shop PC's own announcing code; built by GitHub
     since 2026-12-23 (its tests and a build to try, on every push that changes it); not yet published nor tried on a real tablet.

### Build order

1. SQL, tested on native Postgres and on Supabase, with two businesses that use the same ids
   (rule 9: with one business, a missing `id_business` never shows). Done.
2. The shared design (`shared/ui/`): the `Theme` type and its build checks, the two themes, the
   shell, the shared components, the shared `Modal`, help, the four languages and RTL.
3. Staff app in cloud mode, with `SupabaseAdapter` (including hybrid view-only mode).
4. Customer app. (Built for restaurants, checked against `parked/apple-design/customer.html` on 2026-12-02: every page
   and every customer function; hotels, clinics and shops later: pending-issues.md.)
5. Local server: RPC, JWT shim, `LISTEN/NOTIFY` and WebSocket broadcast; the staff app's
   `LocalServerAdapter`. (Started 2026-11-29: table reads, function calls, the POS login with the local
   key, migrations at start, the adapter, live updates, app orders in hybrid, pairing, the first copy of the business and
   the sync worker are built (steps 7 and 9's pairing with it); the installer and the updates followed on 2026-12-01
   (step 9); next: shop-pc/server/README.md.)
6. Printer service with duplicate-print protection.
7. Sync worker and SYNC BARRIER (hybrid).
8. Cloud-mode Realtime relay.
9. Installer and device pairing. (Built 2026-12-01: shop-pc/installer/README.md.)
(Owner's decision, 2026-11-26: the screens come before the shop PC. Why: the owner sees and tries
real screens early, with nothing to install, and the shop PC part is then built against screens
that already work. Replaced: the local server came second, before the staff app.)

Restaurant first (owner's decision, 2026-11-25): steps 3 and 4 build the `(restaurant)` group and the
shared pages for a restaurant only; hotel, clinic and retailer come later, each as its own group and
`business-types/<type>.ts` (Business types, top of this file). Why: one type finished end to end
shows what the shared pages really need before the other types depend on them.

### Known risks

- The release signing key can make every shop PC install anything. It lives only as a GitHub Actions secret behind the
  owner's approval (Releases and updates); if it ever leaks, a new key needs a new install on every shop PC, since the
  old public key is the one they trust.
- The local JWT claims must use exactly Supabase's claim names, or RLS behaves differently.
- The Android app is installed outside the Play Store: Android updates nothing by itself (the staff app says when there is a new one), its
  signing key must never be lost, and from 2027 Google wants its maker registered (docs/staff-android/README.md). Some makers' tablets
  (Xiaomi, Huawei, some Samsung) end apps that work in the background whatever Android allows, so its alerts are tried on the
  shop's own tablets first.
- During a long internet outage, hybrid staff without the Android app work on a plain `http` page (emergency mode, Local address and HTTPS,
  step 5): someone on the same Wi-Fi could read a password then. Older Android tablets may not understand the
  announced `.local` name, and a Wi-Fi that keeps devices apart (often a guest Wi-Fi) blocks the shop PC entirely.
  Test on the tablets and routers customers commonly have.
- The shop PC calls any function granted to staff logins: a function granted by mistake is open to every tablet. The
  guard tests (`shop-pc/server/src/tests/server.int.test.ts`) check that what only the PC runs (`approve_online_order`, the
  login and sync functions) is never granted.
- The key that signs cloud logins can sign a login for any business. It lives only in the
  cloud's signing function (TOKEN SIGNING RULE in the design notes); if it ever leaks, it is
  replaced, and every staff device logs in again and every local server is approved again.
- The local server is a single point of failure for staff on it. Use a mini-PC with auto-restart
  services and a UPS (uninterruptible power supply).
- Memory savings from not using Docker have not been measured. Test on the target hardware (the minimum
  shop PC above is a starting point until then).

## 3. Documentation (docs/)

- `docs/INDEX.md` is the map of every app: every page, sub page, service, table, RPC and
  trigger, each with one line and a link. Every new thing is added to it in the same change.
- `docs/` mirrors `apps/` folder for folder, route groups included:
  `apps/staff/app/(hotel)/rooms/` → `docs/staff/(hotel)/rooms/README.md`,
  `apps/staff/app/(shared)/inventory/` → `docs/staff/(shared)/inventory/README.md`,
  `apps/customer/app/[slug]/(restaurant)/table/` → `docs/customer/[slug]/(restaurant)/table/README.md`.
  Each type file is documented in `docs/<app>/business-types/<type>.md`.
  Shared components and services: `docs/shared/ui/<component>.md`, `docs/shared/services/<service>.md`.
- Each page's README explains: what the page is for, which business types see it, who uses it,
  every button and what it does,
  which logic hook and services it uses, which RPCs / tables it reads and writes, and how it
  looks on desktop, tablet and phone.
- Every rule or design choice written in the docs carries its **why** next to it, with a short
  example of what goes wrong without it.

## 4. SQL (sql/) — the database source of truth

- `sql/tables/<table_name>.sql` — one file per table.
- `sql/rpc/<function_name>.sql` — one file per RPC / stored function.
- `sql/triggers/<trigger_function_name>.sql` — one file per trigger function.
- `sql/migrations/<NNNN>_<what_changed>.sql` — numbered update steps (e.g. `0007_add_note_to_booking.sql`).
- `sql/INDEX.md` lists every file with one line on what it does.
- Every table of the admin app (Fasolya's team watching every business) is named `admin_<what>`, is cloud only, and no login
  has any right on it (owner, 2026-12-20; sql/RULES.md: ADMIN TABLE RULE). Why: they are told apart from the businesses'
  tables at a glance. The commit check refuses a table pointing to an admin that is not named so.

**Two kinds of files, two jobs:**
- `tables/`, `rpc/`, `triggers/` show what the database looks like **now**, fully documented.
  They are the ones people and AI read.
- `migrations/` are the steps that take a live database from one version to the next. A
  `CREATE TABLE` file cannot be re-run on a database that already has the table; a migration
  (`ALTER TABLE … ADD COLUMN …`, `CREATE OR REPLACE FUNCTION …`) can.
- Running every migration meant for a server, in order, on an empty database must give exactly
  what the `tables/`, `rpc/` and `triggers/` files describe for that server. If they differ, it
  is a bug.

**Migration rules:**
- Every database change (table, column, constraint, index, function, trigger, RLS policy) gets a
  new migration with the next number, in the same change as the `tables/` / `rpc/` / `triggers/` edit.
- Each migration starts with a comment: what it changes, why, which `sql/` files it matches, and
  where it runs: `RUNS ON: both`, `RUNS ON: cloud` or `RUNS ON: local` (it follows the group of
  the tables it touches, sql/INDEX.md: WHERE EACH TABLE EXISTS). One migration never mixes groups.
  Each server runs only the migrations meant for it and records the others as not for it.
  Why: a cloud-only table created on the local server is exactly the empty copy rule 3 forbids.
- Never edit or delete a migration once it has run on any database. Fix mistakes with a new one.
  Why: a database that already ran it will never run it again, so an edit would make databases differ.
  Only the owner makes an exception, by name (`APPROVED_MIGRATION_EDITS` in `scripts/check-consistency.py`, tied to the
  file's exact content): 0018 (owner, 2026-12-20) granted every function in the `extensions` schema; a new Supabase project
  keeps functions of its own there that the migration role may not grant, so the production project could not be built.
  It now grants only pgcrypto's, all it was for; databases that ran it before keep the same grants on pgcrypto.
- Migrations are additive only (section 2, Database rules).
- **SAFE CONSTRAINT RULE — strict, no exceptions.** A new rule on a table that already exists
  (a CHECK, a foreign key, a NOT NULL) must never fail because of rows already saved:
  - The same migration first repairs every row that breaks it, then adds it as `NOT VALID`
    (it checks every new or changed row, but not the old ones; a later migration may
    `VALIDATE` it). A NOT NULL is written as `CHECK (col IS NOT NULL) NOT VALID`. A new UNIQUE
    first removes the duplicates in the same migration.
  - On a synced table it comes in two updates: first the functions refuse the bad value (so no
    shop creates one any more); only a later update adds the table rule. Why: the cloud is
    updated first, and a shop still on the old version would keep saving rows the cloud now
    refuses; each such row would stop that shop's whole sync (RETRY RULE).
  - The commit check refuses a migration from 0045 on that adds a CHECK or foreign key to an
    existing table without `NOT VALID`, or a `SET NOT NULL`.
  Why: an update that fails stops the shop. Example: an update adds "a phone has 11 digits";
  Riva's shop already saved one with 10; on Friday evening the update fails, the server does
  not start and the restaurant cannot take orders.
- Each database records which migrations it has run (in a tracking table, defined in `sql/tables/`
  like any other). It runs only the missing ones, in number order, each in one transaction.
- A new database (fresh install, new local server) is built by running all migrations from `0001`.
  Why: one way to build a database means the install path is always the tested path.

**Order of every database change — never skip or reorder:**
1. Change the file in `tables/`, `rpc/` or `triggers/`, and add the matching migration.
2. Then update the app code that uses it.
3. Then update the docs (`docs/`, `sql/INDEX.md`, `docs/INDEX.md`).
4. Run the migration on the **development database** and pass `sql_test/` there (DEVELOPMENT
   DATABASE RULE, below): a push to `dev` does this by itself (`.github/workflows/dev-database.yml`, section 2,
   Deploying on Vercel).
5. Only then run the migration on the production **cloud first**, then publish the update so each
   local server runs it (section 2: SCHEMA DEPLOYMENT RULE).

**SQL FIRST RULE — strict, no exceptions.** The files in `sql/` are the source of truth for every
database: development, the cloud, and every local server. No change of any kind reaches any database
(a table, column, constraint, index, function, trigger, policy, grant, role or seed row) unless it was
first written in its `sql/` file together with a new numbered migration, and it reaches the database
only by running that migration.
- Never by hand: no query in the Supabase dashboard's SQL editor, no `psql` session on a live
  database, no "quick fix", no edit to a migration that already ran.
- Data rows change only through the functions (RPC ONLY RULE); a data repair is itself a function or
  a migration written in `sql/` first, never a hand-typed `UPDATE`.
- If a live database and `sql/` disagree, `sql/` is right, and the difference is removed with a new
  migration.
Why: a change made on one database only is gone the next time a database is built from the
migrations, and the other servers never get it. Example: someone changes a CHECK on the cloud by hand
to let one row in; every local server still has the old CHECK, so the cloud now accepts what the
local servers refuse, a new shop PC that copies the business stops at that row, and the next new local
server is built without the change at all.

**DEVELOPMENT DATABASE RULE — strict, no exceptions.** Building and testing the app uses completely
separate databases that hold no real business's data, never the production ones:
- a separate Supabase project for development, with its own address and keys;
- a separate local PostgreSQL database for development (e.g. `fasolya_dev`), never a business's
  local server;
- `sql_test/run.sh` builds its own throwaway database (`fasolya_test`) and refuses to run against
  anything but this computer.
The apps in development (`npm run dev`, preview builds) reach only the development databases: the
connection is chosen from the environment in `services.container.ts` (section 5), never written in
code. Production keys, the production database password and real businesses' data never go onto a
developer's computer, into the repo, or into a development environment; development data is test
businesses made in the development database through the app and its functions only (NO DUMMY DATA RULE, section 0). Every migration runs on the development database and passes `sql_test/` before it
runs on production (order above, step 4).
Why: code being written has bugs, tests drop and rebuild databases, and a wrong command is easy to
run. None of that may ever touch a real bill or payment. Example: `sql_test/run.sh` starts with
DROP DATABASE; pointed at the production cloud by mistake, it would erase every business.

Daily check: a background cron job recalculates everything every night (every bill, invoice,
batch, product, debt and drawer, not only what changed that day) and fixes wrong values
automatically, so by the end of the day everything is correct. A night the server was off is
made up as soon as it is back, monthly snapshot included (sql/RULES.md: MISSED NIGHT RULE).
Its exact design is in `sql/RULES.md` (Daily Reconciliation, MISSED NIGHT RULE) and `sql/rpc/run_daily_jobs.sql`.

**Every table file starts with this header, in this exact format** (see `sql/tables/_template.sql`):

```
-- table_name:
-- -id
-- -id_parent_table      (a foreign key starts with id_ + the table it points to)
-- -field_name
--
-- EXISTS ON:     both, synced | both, not synced | cloud only | local only
--                (must match sql/INDEX.md: WHERE EACH TABLE EXISTS)
-- PURPOSE:       what this table stores and why it exists
-- USED BY:       which pages / logic hooks / RPCs read or write it
-- RELATIONSHIPS: every connected table, the exact field names that connect them
--                (other_table.id → this_table.id_other_table), and
--                one-to-one / one-to-many / many-to-many
-- FIELDS:        each field: data type, what it stores, when it is used, where the value is used
-- TRIGGERS:      every trigger on it, its trigger function, and when it fires
--                (BEFORE/AFTER INSERT / UPDATE / DELETE). Write "none" if it has no trigger.
-- FUNCTIONS:     every RPC / function that reads or writes it
-- RULES:         constraints and business rules, each with its why
```

Then the `CREATE TABLE` code. Table and field names are lowercase `snake_case`.
RPC and trigger files use the same idea: a header that explains purpose, where it runs
(`RUNS ON: both | cloud only | local only`; a function on both never touches a cloud-only or
local-only table), inputs, outputs, which tables it touches, who calls it, and what errors it
raises.

## 5. Dependency injection (services)

- Every outside dependency (database, auth, printer, storage, notifications, …) is an
  **interface** in `shared/services/`, with one or more implementations
  (example: `Db` → `SupabaseAdapter`, `LocalServerAdapter`). The `LocalServerAdapter` is the Supabase adapter given
  the shop PC's address, because the shop PC answers the same paths (shop-pc/server/README.md).
- Development builds connect only to the development databases (section 4, DEVELOPMENT DATABASE
  RULE): `services.container.ts` reads the address and keys from the environment, and a development
  environment holds only development values.
- Each app chooses its implementations in **one place**: its own `services.container.ts`
  (`apps/staff/services.container.ts`, `apps/customer/services.container.ts`).
  Switching a service = changing that one file. Nothing else changes.
  The customer container only ever uses cloud implementations (never `LocalServerAdapter`).
- Logic hooks get services through `useServices()`. They never import an implementation,
  Supabase, `fetch`, or SQL directly. Views never touch services at all.
- In the staff app every service call runs in the browser, because the staff app has no server
  code (section 2, How each app is served). Its `services.container.ts` picks the adapter from
  the address the page was opened on, and the development or production cloud address is set
  when the files are built, from the environment.
- No interface has a pretend implementation that holds business data: the apps and their tests use the development
  database, with real rows made through the real functions (NO DUMMY DATA RULE, section 0; owner, 2026-11-27: "no more
  dummy data, use data from the database"). A stand-in is allowed only for a device a test cannot reach (push service,
  printer, install event). Why: a screen or test on pretend data hides what the real database answers.
  (Replaced 2026-12-01: "every interface has a mock implementation so the unit tests run without a real backend";
  `shared/services/mock/` was removed the same day.)

## 6. UI: three layouts, smooth motion

**STRICT SCREEN RULES — read before any screen work, follow literally, check each before reporting (owner,
2026-11-26, extended 2026-11-27).** The owner must never have to check these again: the agent checks every line itself.
One line each; the full rule with its why is below in this section (and section 7, 9) and in
`ui-instructions.txt`. A screen that breaks one is not done: it is a bug.
1. **THREE APPS, ONE PER SCREEN:** phone, tablet (upright and sideways) and large screen each get their own design,
   arrangement and navigation; never one design stretched, squeezed or stacked.
2. **FITS THE SCREEN:** on every size, phones included, the page never scrolls; sizes follow the screen's height
   (`dvh`, `clamp()`), less important lines step aside on short screens, and each part scrolls inside itself.
   One exception (owner, 2026-12-13): the product website `fasolya.com` (`apps/website/`) scrolls as one page, its
   Fasolya header fixed at the top and the phone's tab bar at the bottom. Why: it is read like a website, not used like an
   app, and a page whose middle part alone scrolled felt stuck and not smooth.
3. **COLLAPSES TO FOCUS:** the side menu collapses to its icons (shared `AppShell`), remembered on the device and
   animated, and the page widens into its space. Each page's parts follow its design in `parked/apple-design/` with
   fixed parts split by `1px` hairlines.
4. **CLEAR CONTAINERS:** related things sit together in a clear container (a column, section, or card)
   split from its neighbours by a hairline; a lone form is centred on the screen; nothing floats loose on the page.
5. **CLEAR HEADERS:** every page has its slim top bar: title and a one-line subtitle (its icon is in the side menu);
   every window has icon, title, where you are, Back when opened from a window, Close, and a footer band for its buttons
   (a window of one field may hold its one button inside the field instead, as the note's Save: owner, 2026-12-07).
   The bell's notification cards are not a window and have none of these (section 8, The bell).
6. **HELP AT THE END OF THE TOP BAR:** the shared `HelpButton` (`?`) is the last thing in the page's top bar, at its
   reading end, on every page and size; it opens the page's "How do I …?" questions (owner, 2026-12-13); every button
   carries its help mark, or `data-help="obvious"` for a plain one; only the shared windows keep a `?` of their own.
   One exception (owner, 2026-12-20): a visitor not signed in on a customer place page (`go.fasolya.com/<slug>`) gets only
   Fasolya's bar (icon, name, Sign in, Install): no `?`, sidebar or tabs, which do nothing for them (docs/customer/[slug]/README.md).
7. **DEPTH AND SHADOWS:** soft, thin shadows (`--elev-1..4` only, with the `1px` hairline); hover lifts a card a
   little, press sinks it; no 3D tilt, no gradients, no raw shadows.
8. **NOTHING POPS IN:** every appear, disappear, grow, shrink or switch animates (`Reveal`, `SmoothHeight`, motion
   tokens; only `transform` and `opacity`); `prefers-reduced-motion` respected.
9. **CHOICES EVERYWHERE, REMEMBERED:** theme and language can be changed on every screen (signed in: the user card at
   the bottom of the side menu, or More on the phone; the login: its own row), saved in the browser (and on the account
   once signed in).
10. **TOKENS AND LOGICAL SIDES:** colors and shadows only from tokens; `inline-start/end`, never `left/right`; works
    in LTR and RTL; all text from `i18n/` in en, ar, syr, ku.
11. **CLEAR ERRORS:** every failure has its own code and a message that says what happened and what to do now.
12. **USE THE SPACE:** on a tablet and a large screen, a screen with more than a short form uses the width: side by
    side (form beside its explanation, list beside its detail), chosen by a container query on the part, never one
    narrow column running off the bottom with empty sides. Example: "Create your business" in a 440px card pushed its
    button off a 1280×800 screen; side by side in 960px it fits with room to spare.
13. **NO WALLS OF TEXT:** text on a screen is short: one fact per line, with its icon, in its own card with a title
    bar; the advice the person must act on is set apart. A paragraph is never longer than about two lines; the long
    explanation belongs in the page's help. Example: the base-currency reason was one 9-line paragraph; now it is four
    short lines and one highlighted line.
14. **NOTHING OVERFLOWS, NOTHING CUT, NOTHING COVERED — strict, no matter what (owner, 2026-11-30):** nothing on any
    screen ever spills out of its place, is cut partly or sits under something else, in any state: not a value or label
    ("Choose your currenc…", "rica/Toronto"), not a card, not its shadow when it lifts on hover, not a focus ring, not a
    part in the longest language or with the most rows. Text wraps or gets shorter words (a city for a time zone,
    "Choose…" under a label that already says what), never an ellipsis; a box that scrolls or clips leaves the room its
    content's lift and shadow need; nothing sits under the `?`. Example: the customer app's "You're at … · Table 1" card
    had 4px of room in its list; on hover its shadow became a grey box and its top edge was sliced off.
15. **MEASURED BEFORE REPORTED, EVERY STATE:** before saying a screen is done, open it and measure every state it has
    (each form step, an error shown, each part open and closed, the longest language), not only the first screen: the
    page's `scrollHeight` equals the window height, the last element's bottom is inside the window, and no part has to
    scroll on a 390×844 phone or bigger (a smaller phone may scroll inside one part, never the page). Sizes: every size
    the design test checklist lists (docs/shared/ui/test-checklist.md, section 3), English and Arabic, light and dark.
    A state the agent cannot reach with real data is reached by setting it in the test browser; never left unchecked.
    Then compare the screenshots with REJECTED BEFORE below and pass the rest of that checklist.
16. **ADD AND CHANGE IN A WINDOW:** adding or changing something (a product, a payment, an expense, an invoice, a
    supplier, stock, a table, a staff member) happens in a window (the shared `Modal`; a sheet on the phone), never in a
    form kept open on the page; the page shows the things themselves. One exception, the Bill (owner, 2026-11-27, as
    designed in `parked/apple-design/`): its dishes are added by tapping them in the menu beside the bill; each tap puts
    one under "Not sent yet", and Send sends them all in one go (SEND ORDER RULE). Why: a waiter taking an order taps
    dish after dish; a window per order would hide the bill they are building. Each window is designed for what it records (a
    number pad for money, cards to pick from, the total in view) and fits every screen (owner, 2026-11-27: "keep the
    screen as clean as possible").
17. **WORD-WIDE BUTTONS:** no button is wider than its words or taller than 34px (36px on touch, its 48px touch area
    invisible: owner, 2026-12-07, a 48px-tall button looked bigger than the header it sat in); a window's buttons sit
    at the reading end of its footer, the phone's sheet too (owner, 2026-12-07: a stretched Save looked ugly), a page's buttons at the reading end of
    their row, the phone's action bar included (a lone button under a centred form, as on the login, is centred: owner,
    2026-11-28, since at one side it looked off), the number pad stays compact (at most
    264px) and a wide window is at most 760px (owner, 2026-11-27: "no button should be that big"). Example: "Add to
    stock" stretched across a 930px window, with 140px number keys beside it, looked like a banner; "Add expense" and
    "Cash in or out" stretched across their whole column.
18. **TABLES: SORTED, 50 AT A TIME, COUNTED (owner, 2026-11-27):** data with many values is shown as a table (the shared
    `Table`; cards on the phone), every column heading lined up with its values (numbers at the end). Tapping a heading
    sorts the whole table by it, tapping again turns the order around, and the heading shows an up or down arrow; the
    table's own order shows its arrow from the first load. 50 rows load at first, 50 more each time the person scrolls
    to the end, and at the last row it says that everything is loaded. The person always sees how many are loaded of
    how many there are ("50 of 312"). The database sorts and counts (sql/RULES.md: TABLE READ RULE), never the screen.
    Why: a sorted, counted table is understood at a glance. Example: sorting only the 50 rows loaded would show the
    dearest of those 50 as the dearest product, while a dearer one waits in the next 50.
    The admin app reads 20 at a time (owner, 2026-12-20: "load latest 20 at a time"); only Fasolya's team reads it, newest
    first, and a smaller page answers sooner.
19. **ROOM BETWEEN THINGS — strict (owner, 2026-11-30):** separate things never touch or crowd each other: at least 8px
    between two things side by side or stacked inside a part (12px between cards), more between groups than inside a
    group, and on touch their 48px touch areas never meet. The parts of a page still touch, split by their hairline
    (The look), and the rows of one list (a sidebar, a grouped list) sit together as Apple draws them. Why: crowded
    things read as one, and a finger meant for one lands on its neighbour. Example: the
    Places search's touch area reached into the chips', so a tap on its bottom edge could choose a chip.
20. **SECTIONS SPLIT THE SCREEN — strict (owner, 2026-11-30):** a screen with more than one kind of thing splits them
    into sections, each under its own short grey title and set apart from the next by space or a hairline, so a person
    sees at a glance what is there and where one group ends; never one long list mixing kinds. Example: Account puts
    Choices, Your orders and Your data each in its own titled group; Places puts its places under "All places".
21. **IN PROPORTION — strict (owner, 2026-11-30):** every button and part is sized in proportion to what sits around
    it, as Apple sizes its controls on each device: things in one row share one height; a button is never bigger or
    bolder than the title or card it serves, nor tiny beside it; an icon matches the size of its words; a control's
    48px touch area grows invisibly (rule 17) instead of making it look big. Why: one thing out of scale pulls the eye
    and makes the screen look homemade. Example: on the phone, scan, the bell and `?` stay 32px circles beside the
    32px row of Back, and each takes its 48px touch without growing.
22. **NOTHING SQUASHED — strict (owner, 2026-12-01):** what sits in a part that scrolls keeps its own height: the part
    scrolls, its cards never shrink (a scrolling list's children get `flex-shrink: 0`, built once in the app's shared
    list style). A card with round corners clips (`overflow: hidden`), so in a column too short for it the browser
    shrinks it to a strip instead of scrolling. Example: Account's profile card was a thin strip on a 375×667 phone and
    gone on 360×600.
23. **ONE WAY TO SAY "NOTHING", "LOADING" AND "FAILED" — strict (owner, 2026-12-01):** a page with nothing to show,
    or unable to load, shows the app's one shared part for it (customer app: `Empty`, `PageFailure` in
    `apps/customer/app/ui.tsx`), returned straight into the page's body and centred in it, never inside a list, which is
    only as tall as its rows. While it loads, it shows placeholder shapes of what is coming, where it will appear, gently
    pulsing (the shared `Skeleton`; customer app: `Loading`), never a blank page and never a bare "Loading…" line (owner,
    2026-12-01: "placeholder shapes"). Example: Orders' empty state sat at the top while History's was centred, and
    loading was a bare line in four different styles.
24. **ONE SPACING SCALE — strict (owner, 2026-12-01):** two gaps only: one between the cards and rows of one group
    (12px), one between groups (24px; 16px on a phone): under the title, tools or band before the content, above every
    section title, between groups side by side. A page never invents its own number (customer app: `--space-item`,
    `--space-group` in `customer.css`). Example: the first card on Places sat 10px under the chips while other gaps ran
    from 2 to 26px, so the screen looked crowded and unplanned.
25. **WINDOWS BREATHE TOO — strict (owner, 2026-12-01):** a window's stacked parts (fields, a list, a note, an error)
    sit 12px apart in one column (customer app: `ui.form`), since the shared window body adds no space by itself; a list
    of choices inside a window opens only when it is needed (a city list once the person types). Example: the address
    window's three fields touched, and its city list stood open before anyone typed, like a stuck dropdown.
26. **ONE KEYBOARD RING — strict (owner, 2026-12-01):** everything that can be pressed shows the same 2px accent ring for
    keyboard focus, never on a tap, set once for the whole app; a row inside a card or list that clips draws the ring
    inside itself so it is never cut. Example: the app's own cards showed the browser's thin 1px ring while the shared
    buttons showed the 2px one, and Account's rows had theirs cut off by their card.
27. **NO BLANK VALUES — strict (owner, 2026-12-01):** a label whose value can be missing (a table number, a name, a
    count) has its own words for the missing case, never a sentence with a hole in it. Example: Places said "You're at
    Meeting Point · Table" for a seat with no table number; it now says "You're at Meeting Point".
28. **ONE LOOK FOR ONE THING — strict (owner, 2026-12-01: "so the user knows it is the same app"):** the same thing looks
    the same on every page and in every window: a dish without a photo, an error line, a section title, a card, an
    empty state. A part is drawn once and reused, never restyled on one page. Example: the wish window drew a dish
    without a photo as an orange tile while the menu drew a grey one.
29. **SWEPT BEFORE REPORTED — strict (owner, 2026-12-01: "I don't want to keep on telling you"):** before saying any
    screen work is done, run `scripts/ui-sweep.js` in the browser on every page, every tab and every window the change
    can reach, signed in with real data, at every size of the design test checklist (section 3), in Arabic and English.
    It must report no page scroll, no sideways scroll, no squashed part, no parts on top of each other, no cut text, no
    control off the screen, no crowded fields in a window, no buttons touching and no `?` under its title. An answer `moving` means a part was
    still sliding in and nothing was measured: show the browser and run it again (2026-12-02). Then look at every screenshot against REJECTED BEFORE. Why:
    checking only that the page does not scroll let a squashed card, touching fields and a blank table number reach the
    owner, who found them one at a time. A screen not swept is not done.

**REJECTED BEFORE — the owner has already refused each of these; never show one again:** the desktop design squeezed
onto a phone; a login off to one side instead of centred; things floating loose with no container or dividing line;
a page that scrolls, or a part cut off at the bottom of the screen; a narrow column with empty sides on a wide screen;
a wall of text; a cut value or label; the `?` anywhere but the end of the top bar, or covering text; anything that appears,
grows or switches at once; a page or window without its header; a phone screen where the button is under the fold; a button stretched across a window or a page, or giant number keys; a column heading not lined up with its values; a
table that cannot be sorted, shows no arrow, loads everything at once or does not say how many are loaded of how many; anything that spills out of its
place or is cut partly (an ellipsis, a card or its shadow cut by its list on hover); things crowded together, or touch areas
that meet; different kinds of things mixed in one list with no section titles; a button or part out of scale with what sits
around it; a card squashed to a strip in a short column; an empty, loading or failed message placed differently from one
page to the next; gaps with no rule (one card 10px under the chips, another 26px); window fields touching; a list of
choices standing open before it is needed; an error that pops in; two different keyboard rings, or one cut by its card;
a label with a blank where its value should be ("Table "); the same thing drawn two ways on two pages.

Checked automatically on every commit (`shared/ui/design-rules.test.ts`): no raw colors or shadows in a style file, no
`left`/`right` sides, no `transition: all`, no text cut with an ellipsis in a style file or a view (rule 14), no
on-screen text longer than 140 characters outside help (rule 13), no
stretched window or page button and a compact number pad (rule 17), and
every page folder has its `page.tsx`, logic, three views, help and the four languages. In the customer app also
(`apps/customer/app/layout-guard.test.ts`, `table-label.test.ts`): a scrolling list's cards never shrink (rule 22), no
error line pops in (rule 8), a window with two fields spaces them (rule 25), and no table label has a blank number (rule
27). The rest is measured by `scripts/ui-sweep.js` (rule 29) and checked by eye, every time.

- **Customers use their own separate app (`apps/customer/`) as a Progressive Web App (PWA)**: they open
  `go.fasolya.com` or a business's own link (`go.fasolya.com/<organization_slug>`) and can install it on
  their phone's home screen like a normal app, with its own icon, opening full screen, and receiving push
  notifications (section 8).
  - It is one general app for every business, named "Fasolya", with one icon. Its manifest always starts at
    `go.fasolya.com/`, wherever it was installed from. Why: a customer who installs it on Riva's page must
    still reach every other business; a "Riva" app would trap them there.
  - The customer PWA talks **only to the cloud** (Supabase adapter), never to a business's
    local server. Why: customers order from anywhere (delivery), not only inside the business network.
  - Customers mostly use phones, so the phone layout is the most important one for customer
    pages — but tablet and desktop layouts are still required.
  - When the network drops, the PWA still opens (its service worker keeps a copy of the app) and shows one thin line at
    the top of the page, "No internet connection", never the browser's error page and never a whole screen; the page
    moves down under it, and it slides away by itself when the connection returns (shared `OfflineStrap`; owner,
    2026-12-01). Why a line: a customer reading a menu or following an order keeps seeing it while the internet is gone.
    (Replaced: a "no connection" screen.)

- **The staff app (`apps/staff/`) is also a Progressive Web App (PWA)**, installed on staff
  tablets, phones and computers like a normal app, with its own icon, opening full screen.
  - Why: staff must get push notifications (section 8) — when a customer places a pending order,
    and when an order is done — even when the app is in the background or the screen is off.
  - Where staff open it: `https://<organization_slug>.local.fasolya.com` when the business has a
    local server, otherwise its type's address (`restaurant.fasolya.com`, `hotel.fasolya.com`, …).
    A hybrid business on its `<type>.fasolya.com` is view only (section 2).
  - It installs with its type's name, icon and colors ("Fasolya Restaurant", "Fasolya Hotel"),
    from one PWA manifest per type chosen by the address (section 1, Web addresses).
    On the local server address, the manifest of the business's own type is served.
  - Push and installing only work on HTTPS with a certificate the device trusts. The local
    server gets a real certificate for its name. No setup on any tablet. During a long internet outage tablets
    cannot find that name; hybrid staff then keep working on the shop PC's emergency page, a browser tab without
    install or push (section 2, Local address and HTTPS, step 5).
  - Push still needs internet: the notification travels through the browser's push service
    (Apple / Google), even on the local network. When the internet is down, staff rely on the
    realtime on-screen update from the local server instead.
  - When the network drops, the app still opens and shows a clear "server offline" screen,
    and recovers by itself when the connection returns.

- **Install guide (both apps): installing takes one tap where the browser allows it, and a short
  guide for this exact browser where it does not.** It is one shared component in `shared/ui/`
  (`InstallGuide`, shown in the shared `Modal`), never built per page or per app.
  Why: browsers install PWAs in different ways, and some have no install button at all. A
  waiter told "install the app" on an iPhone looks for a button that Safari does not have and
  gives up, and that tablet then never gets push for new orders.
  - Where it shows:
    - an "Install app" item that is always in the menu (staff: the side menu; customers: the
      account menu, and on a large screen the sidebar's foot too, owner 2026-12-20), with its help entry (section 7);
    - one small banner, after the user's first action in the app (staff: after login;
      customers: after opening a business), never on the first screen they land on.
      "Not now" hides the banner for 30 days on that device (`localStorage`); the menu item
      stays. Why: a banner before the user has seen anything is closed without reading.
  - Never shown when the app is already installed (opened as the installed app: display mode
    `standalone`, or `navigator.standalone` on iPhone/iPad), and the banner hides itself right
    after the install finishes (`appinstalled` event).
  - How it decides what to show: first by what the browser can do, then by which browser it is.
    Why: the browser's name text (user agent) can be wrong; the install event is exact.
    | Browser | What the user sees |
    |---|---|
    | Any browser that offers the install event (`beforeinstallprompt`): Chrome and Edge on Windows, Mac, Linux and ChromeOS; Chrome, Edge and Samsung Internet on Android | One "Install" button. It opens the browser's own install window. |
    | Safari on iPhone / iPad | Steps with pictures of the real icons: tap Share (square with an arrow) → "Add to Home Screen" → "Add". |
    | Chrome, Edge or Firefox on iPhone / iPad | Same steps from that browser's Share icon. If "Add to Home Screen" is not in the list (older iOS), it says: "Open this page in Safari" with a "Copy link" button. |
    | Safari on Mac (macOS 14 or newer) | Steps: File menu → "Add to Dock". On older macOS: "Open this page in Chrome or Edge" with "Copy link". |
    | Firefox on Android | Steps: menu (⋮) → "Install" (or "Add to Home screen"). |
    | Firefox on a computer | "Firefox on computers cannot install apps. Open this page in Chrome or Edge" with "Copy link". |
    | An app's built-in browser (WhatsApp, Instagram, Facebook, Telegram, …) | "Open this page in your phone's browser": the steps to that app's "Open in browser" item, and "Copy link". Why: customers often tap the business's link inside WhatsApp or Instagram, and those built-in browsers can never install anything. |
    | Anything else | "Open this page in Chrome, Edge or Safari" with "Copy link". |
  - An iPad in Safari reports itself as a Mac. The guide treats "Mac + touch screen"
    (`navigator.maxTouchPoints > 1`) as an iPad. Why: otherwise an iPad user gets the Mac's
    "File menu" steps, and an iPad has no File menu.
  - Staff app, where to install from: on a hybrid business's `<type>.fasolya.com` (view only,
    section 2) the guide first says: "At your business, install from
    `<organization_slug>.local.fasolya.com` to take orders. The app installed from here can only
    view." Why: a waiter who installs from the cloud address gets an app where every button that
    takes an order is disabled.
  - Staff on Android choose between the web app and Fasolya's own Android app, one card each with when to use it (owner, 2026-12-22;
    section 2, Local address and HTTPS, step 6). In that app nothing about installing shows, except a newer version of it.
  - After installing on iPhone / iPad, the guide reminds the user to open the app from the home
    screen icon to turn on notifications (section 8). Why: on iPhone, push works only in the app
    opened from the home screen, never in the Safari tab.
  - All text in en, ar, syr, ku; RTL mirrors the steps but never the browser's own icons. The
    guide is checked in all three layouts like any page.

- **The look: "Apple-like + Blanc menu" (owner's decision, 2026-11-27, chosen in `parked/apple-design/` over every
  other look tried; replaced the bright look of 2026-11-27):** Apple's own app style, edge to edge, wasting no space.
  - The **side menu** (Blanc's): white, a hairline on its edge; at the top the business's initials in an orange square
    beside its name, its type and city under it; small grey section titles; each page with its icon in a small grey
    square, the chosen page tinted orange with its icon square in orange; counts as orange pills; the user card at the
    bottom (who is signed in; tapped, it opens theme, language and Log out).
  - Each **page**: a slim top bar (title, one line on what the page is for, the page's own tools such as a filter or
    search, and the `?` at its end), then its parts **edge to edge**: no outer margin, no gaps, no floating cards;
    parts side by side are split by a hairline (a list beside its detail column). Content inside a part (dishes,
    tables, tickets) sits as small cards (`bg-card`) on the part's own colour (`bg-surface`), and lists run edge
    to edge, rows split by hairlines: one colour under every page, never a grey frame around a rounded card (owner,
    2026-12-20: "same colour, the app should be consistent"). (Replaced: small white cards on the grey page colour.)
  - Apple's **controls**: segmented switches (a grey strip, 4px of room around and between the options, the chosen one solid orange: owner,
    2026-12-20, replaced the chosen one raised in white), small grey chips, the
    chosen one orange; buttons with `10px` corners, the main one orange, the others grey with dark text and a 1px hairline edge (owner, 2026-12-07; the hairline 2026-12-08: in dark the grey
    blended into the cards; a hairline, never a glow).
  - **One accent, a premium orange** (`#CC4B0B` light, `#FF7A2E` dark): it only means "press here" or "open now".
    The highlight (waiting, "wants bill", late) is raspberry, so it never looks like a button.
  - The **device's own system font** (SF on Apple devices, Segoe on Windows, Roboto on Android), with Noto Sans Arabic
    and Noto Sans Syriac after it (ui-instructions.txt section 1). Why: it is what makes an app feel native on each
    device, and it costs nothing to load. (Replaced: Plus Jakarta Sans, bundled.)
  - Soft thin shadows and `1px` hairlines (DEPTH AND SHADOWS, below), no gradients, no decorative images. The only
    images allowed are content the user uploads and needs: product photos in the menu; the customer's own photo (owner,
    2026-11-27: on Account, the phone's Account tab and the large screens' top bar; the customer can remove it, and their
    initials show instead); and Fasolya's own logo on the website, login and the app icon. Why the customer's photo: the
    app is theirs, and their own face says at a glance whose account is open. Built (0148): the customer table's
    `photo_choice` and `photo_path`, the private `customer-photos` bucket, saved through `set_my_photo`.
    Icons: Lucide, `1.8px` stroke. Full spec: `ui-instructions.txt` sections 1–3.
  - Why: the owner tried eleven looks on all three devices and chose this one: it uses every pixel (Mono and
    Apple-like wasted no space where the others did), and it feels like the apps people already know.
- **THREE APPS, ONE PER SCREEN — strict, non-negotiable, followed literally (owner, 2026-11-26).** Every
  screen of every app is designed three times, as if Fasolya were three apps, each made only for its
  screen: one for the phone, one for the tablet, one for the large screen. Never one design stretched,
  squeezed or stacked to fit; each layout gets its own arrangement, sizes, navigation and placement of
  actions, chosen for how that device is held and used, and must give the best possible experience on it.
  - Every screen has animation, hover effects (on devices with a pointer), smooth transitions on every
    change, and depth: things lift, sink and sit in front of or behind each other with their shadows
    (DEPTH AND SHADOWS, below); never gradients. Phones and tablets, which have no hover, get the same
    life from touch: a press sinks under the finger. (Replaced 2026-11-27: 3D tilt with `perspective`.)
- **DEPTH AND SHADOWS — strict, non-negotiable, followed literally (owner, 2026-11-26).** Every component is
  built as a real object in 3D: it has a soft, layered shadow that says how high it sits, and the shadow
  moves with it. Every agent designing anything applies this before it starts.
  - Four heights, the only shadows allowed (CSS variables in `shared/ui/base.css`, made from each theme's
    `shadow` token, stronger in dark themes): `--elev-1` resting (cards, panels, buttons, tiles), `--elev-2`
    lifted (hover, the selected row, a dragged item), `--elev-3` floating (toasts, menus, tooltips),
    `--elev-4` on top of everything (modals, sheets). Never a raw shadow value in a page.
  - It moves: on hover (pointer) a card rises a little (`translateY(-2px)`) and its shadow grows to the next
    height; pressed (mouse or finger) it sinks back (scale 0.97) and its shadow shrinks. Shadow and transform change
    together, with the motion tokens. The shadows are soft and thin, as in Apple's apps: a hairline does most of the
    work. (Replaced 2026-11-27: a tilt on hover.)
  - A shadow is always paired with the `1px` hairline border, so edges stay sharp in every theme; never a
    coloured glow (except the focus ring), never on text, never a gradient.
  - Why: depth tells a person at a glance what is on top and what can be pressed; flat cards with no
    shadow read as flat paper. Example: an open window with no shadow blends into the page under it, and a
    waiter taps the page behind it by mistake.
  (Replaced 2026-11-26, owner's decision: "no drop shadows; depth only from transforms and tone".)
  - A screen without them, or one that only works on one size, is not done; it is a bug, like a
    wrong total.
  - Why: the owner sells a premium product; a waiter, a cook and an owner each judge the app on their own
    device, and a phone page that is just the desktop page shrunk feels cheap and slows them down.
    Example: a bill with four columns of buttons on a phone forces sideways scrolling in a rush; the phone
    version puts "Send" under the thumb and the lines in one column.
- **FITS THE SCREEN, SCROLLS INSIDE, COLLAPSES TO FOCUS — strict, non-negotiable, followed literally (owner,
  2026-11-26; phones included, owner 2026-11-27).** On EVERY size, phone, tablet and large screen, a page always
  fits the screen exactly: the page itself never scrolls. Its sizes (images, gaps, padding, type) adapt to the
  screen's height, and on a short screen the less important lines (a tagline, a second line) step aside first, so
  the important parts always fit. Each part of it (a list, a bill, a form, the sidebar) has its own fixed space and
  scrolls inside itself when its content is longer: what is inside one part never changes the size or place
  of another. The sidebar collapses to its icons (and expands back smoothly, remembered on that device) in the shared
  `AppShell`; the page's own parts are fixed and split by `1px` hairlines (`Panel` was removed once every page moved
  to the Apple-like layout). On the phone the top bar, the page and the bottom action bar share the screen's height.
  - Why: scrolling the whole page up and down to reach the bill, then back to the menu, is slow and annoying
    in a rush, and a waiter loses their place. Example: on the bill screen, the menu list scrolls in its own
    column while the bill and "Send" stay in view; collapsing the sidebar gives the menu and bill more room.
- **CLEAR HEADERS — strict, non-negotiable, followed literally (owner, 2026-11-26).** Nothing on screen may
  leave a user wondering what they are looking at, where they are, or how to go back. Every page and every window
  has a clear header, set apart from its content by a line:
  - a page: its slim top bar: its title, one short line saying what the page is for, its own tools, and its help
    button at the end; the page's icon is the one lit in the side menu (owner, 2026-11-27: no coloured band); on the
    phone, the large title on the same row as the page's buttons and its `?`, with that line under it; when the page
    was opened from another, Back takes the title's place on that row and the title sits under it (owner, 2026-12-08: an empty row above the
    title only wasted the phone's height. Example: Account's title sat a full row under the scan, bell and `?`);
  - a window (modal or sheet): an icon for what kind of window it is (a book for help, a warning, an order…), with a red one
    when it leads to something that cannot be undone, its title, one line saying where you are (the page, or the
    window it was opened from), Back when it was opened from another window, its own `?` (section 7, EVERY WINDOW
    EXPLAINS ITSELF; not on a help window), and Close; its buttons sit in a
    footer band of their own;
  - a part of a page: the working area is named by the page's top bar and the detail column by its own heading
    (what is chosen: "Bill — Table 5", "Chicken breast"), split by a `1px` hairline.
  It is built once in the shared `AppShell` and `Modal`, and the page's subtitle and the window's icon and
  context are required props: a page or window without them does not compile.
  - One exception (owner, 2026-11-27): the bell's notification cards are not a window, so they have no header, no
    Close and no footer band; each card says itself what it is (section 8, The bell). Why: a notification wrapped in a
    window with a title bar looked strange; people know notifications from their phone, as separate cards.
  - Why: a title alone in plain text does not look like a header. Example: a waiter taps "?" and then "Approve"; a
    window titled only "Approve" opens, and they cannot tell whether they approved something or are reading help.
- The three layouts:
  - **Desktop:** the white side menu (the business's initials, navigation, the user card) and the page: its top
    bar, then its parts edge to edge (a list or grid, and a detail column on the right split by a hairline); dense
    tables, hover states, keyboard shortcuts.
  - **Tablet:** the same; in portrait the side menu narrows to a rail of icons with their names under them;
    list + detail split view, touch-first.
  - **Phone:** the large title at the top, on the row of the page's buttons (Back there instead, and the title under
    it, when opened from another page), one column, full-screen
    sheets, the page's main action in a floating bar above a frosted tab bar with the first four pages and More (the
    rest, theme, language and Log out); the chosen tab sits on an orange pill; touch targets at least 48px.
- The breakpoints live in one place (`useLayoutClass()` in `shared/ui/`). `page.tsx` picks the
  view file. View files contain no breakpoint checks.
- Every page must work on any screen size with no overflow, no clipped text, no horizontal
  scroll, in LTR and RTL. Check all three layouts before calling a page done.
- Motion is smooth and premium, like a high-graphics game: every state change (open, close,
  add, remove, reorder, page change, theme change) animates with a smooth transition — nothing
  jumps or pops. Strict, literally: nothing on screen ever appears, disappears, grows, shrinks,
  expands, collapses or switches at once — a message or field that comes and goes uses the shared
  `Reveal`, a box whose content changes height uses `SmoothHeight`, a form or step that switches
  slides and fades (`shared/ui/components/Reveal.tsx`); a plain `{condition && …}` that makes
  something pop in is a bug (owner, 2026-11-26, repeated); hover and 3D depth as in THREE APPS, ONE PER SCREEN above. Use the shared motion
  tokens only. Animate only `transform` and `opacity`, and
  stay at 60fps on low-end tablets. Respect `prefers-reduced-motion`, the device's own
  setting (the app has no switch of its own: owner, 2026-12-13). Full spec: `ui-instructions.txt` section 6.
- Modal animation (shared `Modal`, every modal): it starts as a tiny point of light, stretches
  into a thin line of light, then expands into the full modal, like a sci-fi movie; closing plays
  it in reverse, faster. Exact timings: `ui-instructions.txt` section 5.
- Tables (STRICT SCREEN RULES 18): every table sorts by any column heading tapped (an up or down arrow on the sorted
  one, shown from the first load), loads 50 rows at a time as the person scrolls, says when everything is loaded, and
  shows how many are loaded of how many; the database sorts and counts (sql/RULES.md: TABLE READ RULE). Every future
  table follows this, and every existing list of many values becomes such a table when its page is designed in
  `parked/apple-design/` (owner, 2026-11-27).
- Tables (planned — not yet built into `shared/ui/components/Table.tsx`): column reordering by dragging the header (mouse and
  touch), or with "move left / move right" in the column menu (keyboard users), built once into the shared `Table`, never per page,
  saved in `localStorage` (`columns:<page>/<table id>`), dropping unknown columns / appending new ones on update, with a "reset column order" option and matching phone card field order.
- Animation library: **Framer Motion** (`motion` package), loaded through `LazyMotion` to keep it small.
  Why: the modal light-point sequence, rows sliding into place (layout animation) and exit
  animations (closing modal, toast leaving) cannot be done cleanly with CSS alone.
  Simple hover / press effects stay in CSS, because CSS is cheaper for those.
- Styling: **CSS Modules** + CSS variable tokens, not Tailwind.
  Why: Tailwind puts styles inside the view code, which breaks the "style in its own file" rule.
- Colors come only from theme tokens (CSS variables). Never a raw hex value in a page.
- **Themes are plug-in files. The app is never tied to one theme.** (Owner's decisions, 2026-11-26: each app
  keeps its own themes, and in the staff app each business type has its own themes, so a restaurant's app
  looks completely different from a hotel's.)
  - Each app has a `themes/` folder (`apps/customer/themes/`, `apps/website/themes/`) with one file per
    theme. The staff app has one folder per business type inside it (`apps/staff/themes/restaurant/`,
    later `hotel/`, `clinic/`, `retailer/`), named exactly like `business_type.name`, and
    `apps/staff/themes/index.ts` lists them; a business sees only its own type's themes. Example theme
    file, `apps/staff/themes/restaurant/light.ts`:
    ```ts
    // Light: the restaurant's light theme and its default.
    export default {
      id: "light",
      name: { en: "Light", ar: "…", syr: "…", ku: "…" },
      scheme: "light",                       // light or dark: what "Automatic" picks from
      tokens: { "bg-canvas": "#F2F2F7", "bg-card": "#FFFFFF", "text-primary": "#1D1D1F", /* every token */ },
    } satisfies Theme;
    ```
  - Each theme folder's `index.ts` lists its themes and names its default light theme and its default
    dark theme.
  - **Adding a theme = add one file + one line in its folder's `index.ts`. Removing one = delete the
    file and its line.** No component, page or style file changes. Why: components only use the token names
    (`var(--accent-primary)`), never colors, so any theme that fills every token works everywhere.
  - The token names are fixed by the one `Theme` type in `shared/ui/` (the full list is in
    `ui-instructions.txt` section 1), shared by every app. A theme that misses a token fails the
    build. Why TypeScript and not JSON: the build catches a missing or misspelled color before
    anyone sees a broken screen.
  - A build check (`npm run check`, also run before every commit) computes the contrast of every
    theme's text pairs and input borders, and fails if any is below WCAG AA (4.5:1 for text, 3:1 for input borders). Why: a new theme can
    never make text unreadable. Example: white text on the bright orange #F26B1D measured 3.0:1, so
    Light uses the deeper #CC4B0B (4.8:1) and Dark puts near-black text on its orange.
  - The chosen theme's colors are written as CSS variables on the page (`data-theme`) before it is
    first drawn, so there is no flash of the wrong colors. Switching theme only changes those
    variables, with a 0.25s color transition.
  - The restaurant's themes: one look in two themes, **Light** (the default) and **Dark** (the default dark), the
    owner's choice of 2026-11-27 ("Apple-like + Blanc menu"; `ui-instructions.txt` section 1 has their exact values and
    checked contrast). Each other type gets its own when it is built. (Replaced 2026-11-27, owner: Violet, Violet Night,
    Stone, Charcoal, MacBook Light, MacBook Space Gray and MacBook Amber; anyone who had chosen one gets "Automatic".)
  - **Each user chooses Light, Dark or "Automatic"** from the user card at the bottom of the side menu (More on the
    phone; on the login, its own row). Staff and owners:
    saved on their `Staff` row; customers: on their `Customer` row, in one column, `color_mode`:
    'light', 'dark', or 'system' for "Automatic", which follows the device: the app's default light theme by day, its
    default dark theme when the device is dark. (Replaced 2026-12-01, owner: a `theme_id` column beside it, which said
    the same thing twice and could disagree with it.) The language they choose is saved the same way, in `language`
    on the same row ('en', 'ar', 'syr', 'ku'; empty = never chosen, the device keeps its own; owner, 2026-12-01, 0198,
    0199), and applied when they sign in. Why on the account and not the device: staff share tablets;
    when Sara logs in, the tablet switches to Sara's theme, and her choice follows her to any device.
  - Before login (and to draw the first frame without a flash) the device uses the theme it
    showed last, remembered in the browser; with nothing remembered, "Automatic". The language the same way; with nothing
    remembered, the device's own language when the app has it, else Arabic (owner, 2026-12-12; `deviceLanguage` in
    `shared/ui/i18n.ts`, drawn by the boot script). Why the device's language and not the country of the internet address:
    it is the one the person reads (an Arabic speaker in Toronto, an English visitor in Erbil), and the staff app and the
    website are plain files with no server to ask. Nothing is remembered until the person chooses.
  - A theme remembered on the device that is not in the business's list (a removed theme, or a theme only another app
    or type has) falls back to "Automatic". Why: removing a theme file must never leave someone with a broken screen.
- No hardcoded text in views: every string comes from the page's `i18n/` files. Each page has
  its own translations, and each language is its own file (`i18n/en.json`, `ar.json`, …).
  Every file has the same keys; a key missing in any language is a bug.
- Multi-currency: the app supports several currencies. Every money amount on screen shows its
  currency, formatted by the user's locale. Every money write passes its currency explicitly —
  never "empty means base currency" (sql/RULES.md: CURRENCY RULE). It never passes an exchange
  rate: the database uses the rate the owner set (sql/RULES.md: EXCHANGE RATE RULE).
  Languages: English (en), Arabic (ar, default), Syriac (syr), Kurdish Sorani (ku, Arabic script).
  ar, syr, ku are RTL; en is LTR.
  Use CSS logical properties (`margin-inline-start`, never `margin-left`).

## 7. Help on every page (zero training)

Goal: anyone can understand any page in a few seconds, with no training.

- **HELP AT THE END OF THE TOP BAR — strict (owner, 2026-11-27).** Every page has its `?` (shared `HelpButton`) in
  exactly the same place on every page and every size: the last thing in the page's top bar, at its reading end (right
  in English, left in Arabic, Syriac and Kurdish); on the phone, at the end of the large title's row. The shared
  `AppShell` puts it there, so no page can move it. Why: help that moves from page to page has to be searched for, and
  a person who needs help is exactly the one who will not find it. One exception: a visitor on a customer place page
  (owner, 2026-12-20; STRICT SCREEN RULES 6). (Replaced 2026-11-27: fixed in the screen's top
  corner, floating over the page; the new look has a top bar for it.)
- **ONLY WHAT MATTERS — replaced 2026-12-13 by HELP IS QUESTIONS, below; kept for its why (owner, 2026-11-27).** Clicking it makes the icon rotate, then opens a help modal that
  never overwhelms: what this page is for in one line, how to use it in at most 3 steps, at most 2 things good to know
  (a limit, what cannot be undone), and **every button on the page** folded behind one row ("Buttons on this page")
  until the person opens it. Clicking a button opens a second modal: what it does in one line, at most 2 steps, and its
  warning. Every help line is at most 120 characters. Why: a window with four lists and nine buttons is not read at
  all. Example: the Online orders help showed 3 "can do", 4 steps, 3 "cannot do" and 9 buttons with a line each.
  (Replaced: "what you can do here … and what you cannot do here", every button listed open.)
- **EVERY WINDOW EXPLAINS ITSELF — since 2026-12-13 only the shared windows (owner, 2026-12-08).** Since every page's help
  became questions, a page's own windows pass `help={null}` and its steps walk through them; this rule now holds only for
  the windows drawn by shared parts (the customer app's menu: note, delivery, photos; its frame; the error windows). Every window (the shared `Modal`) has its own `?` in its
  header, just before Close. It opens help for that window only: what it is for in one line, at most 2 steps, and only the
  buttons inside it, with Back to the window. The page's `?` then explains only the page itself, never a window's buttons.
  A help window has no `?` and never shows a question mark: its icon is an open book (owner: "it is describing something,
  why would it contain a question mark"). The bell's cards have no `?` (section 8). Built: the Modal's `help` prop takes
  `{ of: <page>Windows.windows.<name>, t }` (`ModalHelp`, `shared/ui/help.ts`), a required prop, so a window without it
  does not compile. A part drawn both on the page and in a window (the dish photos, the Bill's column on a phone) is
  explained by the page's `?` only. A staff window's help reuses the title and line of the button that opens it, so its
  words are already checked in four languages. Why: one help explaining every window at once overwhelmed people.
  Example: Account's help listed 27 buttons from eight windows.
- **PLAIN BUTTONS NEED NO HELP — strict (owner, 2026-12-08).** A button whose meaning is plain (Cancel, Stay, Not now,
  Keep, Save, Close, Back, Copy link, Previous and Next, Remove, Unblock, picking one item from a list) carries
  `data-help="obvious"` (`OBVIOUS`, `shared/ui/help.ts`) and has no help entry. It still carries the marker, so every
  button is a decision the check sees, never forgotten. Why: "some buttons are obvious; explaining simple things makes it
  overwhelming". Example: the delete window explained "Keep my account".
- **HELP LISTS ONLY WHAT NEEDS EXPLAINING — replaced the same day by HELP IS QUESTIONS, below (owner, 2026-12-13).** Formerly listed only the complicated buttons that opened no
  window (using an `unlisted` marker on `HelpEntry`, now removed since every page moved to `HELP IS QUESTIONS`). Why: "it is describing everything, even the
  simplest things". Example: the Bill's help listed 15 buttons, "Sections", "A dish" and "Take payment" among them.
- **HELP IS QUESTIONS — every page of every app (owner, 2026-12-13: Expenses first, then "do it for all the pages and all
  the apps").** A page's help lists "How do I …?" questions; each opens
  only its steps in order, with Back: what to tap, which field, in what order (at most 8 questions of at most 6 steps;
  the other questions step aside, since they are not what the person needs now). Nothing obvious is said (no "collapse the
  sidebar"), and no button is described one by one. It opens in the shared `HelpPanel`, not the shared `Modal`: it never
  blocks the page, so the person keeps working while following the steps. On a tablet and a large screen it is dragged by
  its header anywhere and resized from every edge and corner; on a phone it is a sheet at the bottom whose top edge sets
  its height. It opens again exactly where and as big as it was left (remembered on the device). When a window opens
  while it is open, both glide apart to sit side by side, the help on the side it was nearer (on a phone the help glides
  to the top and the window sits under it), and the help glides back to its place when the window closes
  (`help-dock.ts`). Why: read one, do it in the other (owner, 2026-12-13). Its buttons keep only their mark (`data-help` id and `needs`,
  no words), and its windows pass `help={null}`: no `?` of their own, since the steps walk through them. Built in
  `PageHelp.questions` (`shared/ui/help.ts`); checked by `shared/ui/help-check.test.ts`. Why: "describing the button does
  not help much"; people need how to do the complicated things and the right order. Example: "How do I record money I
  spent?": tap + Expense, choose the kind, write who got it, type the amount, Save expense. Every page of the staff app,
  the customer app and the website has it; the shared windows keep their own `?` (EVERY WINDOW EXPLAINS ITSELF, above), and
  PLAIN BUTTONS still holds for the marks.
- **WHAT YOUR LOGIN CAN'T DO — the same on every staff page (owner, 2026-12-09).** A button that needs a permission is
  marked in its help entry (`needs`, `OWNER` for the owner's own), and so is a page whose rows need one; every page's logic
  hook calls `usePageAllowed` with its help. A login without it sees those buttons faded and one line under the top bar
  naming what it lacks ("Your login can't: Receive stock. Ask the owner if you need it."). The database still checks every
  action. Why: buttons only looked usable. Example: a waiter filled a whole invoice, then got "no permission". Full:
  docs/staff/not-allowed.md; checked by `apps/staff/app/allowed.test.ts`.
- Buttons that cannot be undone (delete, void, refund, close day) also show a clear warning.
- Help content lives in `<page>.help.ts` (structure) and the page's `i18n/` files (text), in
  all four languages. Short, simple sentences for a non-technical person.
- Adding, removing or changing a button means updating its help mark (or its `obvious` mark), and the questions whose
  steps name it, in the same change.
- Checked before every commit (`npm run check`, `shared/ui/help-check.test.ts`): every button, link and tappable
  thing in a page's view files carries a `data-help` id its `<page>.help.ts` marks, or `obvious`; a page's own window passes
  `help={null}` only when its page asks questions, and a shared window passes its own help with every button in it; no mark is left for a
  button that is gone; a page that uses the shared `AppShell` lists its help (`sidebarHelp`, `installHelp`
  in `shared/ui/help.ts`); every help text exists in en, ar, syr and ku; and every page has 1 to 8 questions of 1 to 6
  steps. The buttons the shared parts draw for
  themselves (a modal's ×, the "?", the theme swatches) are explained once in their own place.
  Why: a button added without help is found at commit time, not by a waiter who cannot tell what it does.

## 8. Push notifications

Both apps (staff and customer) are PWAs and receive push notifications (Web Push), so people
know without watching the screen.

| Event | Who gets it | Source |
|---|---|---|
| A customer places an online order (new row in `reservation_order_pending`) | Staff of that business | cloud |
| An order is done (new `order_status` row with status `done`) | The customer who ordered, and staff | cloud |
| Staff cancel an approved order (new `order_status` row `cancelled`, with the reason) | The customer who ordered | cloud |
| Staff ask a seated customer to confirm a debt before it exists (new `debt_request` row, "confirm or deny"; sql/RULES.md: DEBT CONFIRMED FIRST RULE) | That customer | cloud |
| A debt is put on a customer's app account (new `debt_confirmation` row, "confirm or deny") | That customer | cloud |
| A customer denies a debt (`debt_confirmation` row becomes `denied`) | The owner, and staff who handle debts | cloud |
| The business's paid time ends in 7, 3 or 1 days (`business.subscribed_until`, SUBSCRIPTION RULE) | The owner | cloud |

- Sending goes through a `PushService` interface (section 5), never called from views.
- Push subscriptions are stored in `staff_push_subscription` and `customer_push_subscription`
  (cloud only), defined in `sql/` first (section 4).
- Sent from the cloud. Why: `reservation_order_pending` exists only on the cloud, and customers
  only talk to the cloud.
- Hybrid businesses too (owner's decision, 2026-11-25; sql/RULES.md: PUSH RULE): in hybrid mode the
  kitchen's "Done" or a cancel is saved on the shop PC and reaches the cloud through sync, where the
  cloud's normal triggers skip. The cloud's push triggers are the exception: they also run for synced
  rows, so the customer still gets "Your order is ready". A status that reaches the cloud more than
  30 minutes after it happened (the shop was offline; measured on the shop PC's own clock, 0335) sends no push; the customer still sees it in
  the app. Example: Riva's (hybrid) kitchen taps "Done" on Sara's takeaway; the shop PC syncs it,
  and Sara's phone shows "Your order is ready". Without this, Sara would wait at home not knowing.
- Notification text is translated into the receiver's language, and tapping it opens the order.
- iPhone / iPad only receive push when the app is added to the home screen (iOS 16.4+). When push
  is turned on from an iPhone or iPad in the browser, the app opens the shared install guide
  (section 6, Install guide).
- Inside Fasolya's Android app there is no Web Push: the app itself stays connected to the shop PC and rings for a new online order and a
  ready one (section 2, Local address and HTTPS, step 6; `shared/services/android-push.ts`).
- Push is a bonus, not the only signal: the order also appears on screen in realtime.
- **The bell (owner, 2026-11-27, designed in `parked/apple-design/customer.html`):** in the app, what waits for the person
  (a chat request, a chat accepted, a gift received, a debt to confirm) is counted on a bell in the top bar, just before
  the `?`. Tapped, it shows them like the phone's own notifications, never as a window:
  - each one is its own solid card (never see-through): its icon, what happened in one bold line, when, one short line
    more, and its own answer buttons (Accept / Decline, Confirm / Deny, Open chat); answering removes it and lowers the
    count;
  - the cards stack from the top: under the status bar on the phone, under the bell on large screens;
  - they grow out of the bell when it is tapped and settle one after another, and shrink back into it when the person
    taps outside; only opening animates, not each answer; `prefers-reduced-motion` turns it off;
  - no header, no Close, no footer band (the one exception to CLEAR HEADERS, section 6);
  - built once in `shared/ui/` as its own component (not the shared `Modal`), used by every page.
  Why: people know notifications from their phone; a window around them, or cards rising from the bottom, looked
  strange. Example: Sara at table 4 asks Lana to chat; Lana sees one card "Sara wants to chat" with Decline and Accept,
  the same way her phone shows a message.
  Why: push can be late, blocked or turned off by the user.

## 9. Error handling — never fail, never get stuck

- **CLEAR ERRORS — strict, non-negotiable, followed literally (owner, 2026-11-26).** Every function,
  endpoint, database function, cloud function, service call and page action handles its failures, and
  every failure tells the person exactly what went wrong and what to do now:
  - each different cause has its own error code and its own message; two causes never share one
    message (example: "you asked within the minute" and "the email sender's hourly limit is used up"
    were both shown as "wait a minute", and waiting never helped the second);
  - the code is the real cause as the server reported it (the database's `fn_raise` code, the auth
    service's own error code, the cloud function's `code`), never a guess from the wording when the
    code is there;
  - "Something went wrong" (UNKNOWN) is only for a cause nobody foresaw; a cause that can be named is
    never shown as UNKNOWN, and an UNKNOWN that happens is logged for the developer
    (`system_error_log` on the server, the console in the app) so it gets its own code next time;
  - the message says what happened and the next step, in plain words, in all four languages.
  Checked before every commit (`shared/ui/error-messages.test.ts`): every code the services and cloud
  functions can answer is handled by a page or has a shared message, and every code a page handles has
  its words in en, ar, syr and ku.
  Any staff save may also be refused for a closed business, a shop PC locked for its move to the cloud, a replaced shop PC,
  or a hybrid business's cloud copy (BUSINESS_CLOSED, SYNC_LOCKDOWN, SERVER_REPLACED from fn_block_on_lockdown, and
  HYBRID_READ_ONLY from fn_mirror_guard): every staff page knows all four from one list, `EVERY_PAGE` in
  shared/services/errors.ts, with shared words (owner, 2026-12-18). Why: no page had them, so a tablet still open after the
  owner closed the business or switched to hybrid said "Something went wrong" on every save.
  Why: a wrong or vague message sends a person to do the wrong thing, or to call support. Example: Riva
  waited a minute five times for a code that could not come for an hour.
- **NOTHING STOPS THE PROGRAM — strict, non-negotiable, followed literally (owner, 2026-12-03).** Everything that comes
  from outside is checked before it is used, and everything that can fail is handled, in every program and app, with no
  exception: one bad request, message, file or job never stops anybody else's work.
  - **Every door:** a request, a live connection and each message on it, a name looked up on the Wi-Fi, a change the cloud
    sends, an uploaded file. Each expects anything: empty, broken, the wrong type, far too long, sent a thousand times.
    What is wrong is refused with its own code (CLEAR ERRORS); nothing is read out of it before it is checked.
  - **Every background job** (a timer, a worker, a listener): a round that fails is logged and the next round comes; a job
    never ends by itself, and never ends the program.
  - **A net under all of it:** what nobody foresaw refuses only that one caller, the program goes on for everyone else, and
    the developer hears it (PROGRAM_ERROR in `system_error_log`, once an hour per cause, sent to the cloud, never only a line in a
    file on the shop's computer: owner, 2026-12-03), so it gets its own check. The net
    never replaces the checks. On the shop PC it is `guarded()` for the doors and `jobFailed()` for the background jobs (shop-pc/server/src/tablets/guard.ts); in the apps, each page's error
    boundary (below). Only a failure while the program starts may end it: the launcher then starts it again or goes back.
  - **Tested with garbage:** every new door gets a test that sends it what no real app sends, then checks that a real
    person is still answered. Checked before every commit (`shop-pc/server/src/tablets/guard.test.ts`): a door of the shop PC
    opened without `guarded()` refuses the commit.
  Why: in Node one failure nobody catches ends the whole program, so the one door somebody forgot takes the whole shop
  down. Example: the live connection read a login before checking that its first part was there; anyone on Riva's Wi-Fi,
  without a login, could send one empty part on a Friday night and every tablet showed "server offline", again and again.
  All its tests had sent only fakes that look real.
- Every service call in a logic hook handles failure. The user sees a short, translated,
  plain-language message that says what happened and what to do next — never raw error text,
  stack traces or SQL errors.
- No endless loading: every request has a timeout. After it, show the error with a "Try again" button.
- Every page has an error boundary: if one page crashes, it shows "Something went wrong" with
  "Try again", and the rest of the app keeps working.
- Never lose what the user typed: on failure, the form keeps its values.
- **ONE RECORD, ITS OWN ANSWER — strict (owner, 2026-12-09: "everything should belong to the same record").** What a
  page shows for one record (a customer's debts, a supplier's invoices, a product's batches, a closed bill's money) is read
  with the shared `useRecord` (`shared/ui/record.ts`): each answer is kept with the record it was read for and shown only
  under that record, else its placeholders, and a window saves on the record it was opened for, never whoever is on screen
  at Save. A list does the same: a filter, tab, period, search or sort switched empties it to its placeholders until its
  own rows come, only the newest request may answer, and the next 50 join only the list they were asked for. Checked
  before every commit (`shared/ui/record.test.ts`): every read that takes a record's id, found in the service interfaces,
  goes through `useRecord` or is listed with why it cannot mix, and every paged list clears and counts its requests.
  Why: each page kept "the latest answer". Example: a slow answer for Sara, tapped just before Ali, listed Sara's bills
  under Ali, and Pay debt mixed the two; on Reports a slow Today showed its sales under "This month".
- Buttons that send data are disabled while their request runs, so one tap = one request.
  Why: a double tap must never create two orders or two payments.
  "Try again" after a timeout sends the same random request key as the first try (kept in
  memory only), so an action whose reply was lost is never saved twice (sql/RULES.md:
  REQUEST KEY RULE). After a save fails, its fields freeze: "Try again" sends the exact same
  request, and changing anything means cancelling (closing the window; on the Bill, Clear) and
  starting fresh with a new key (FREEZE RULE, owner, 2026-12-16, sql/RULES.md; owned in
  `RequestKeys`, shared/services/request-key.ts, drawn by Modal's `frozen` prop). Why: the key
  does not carry the typed values, so a changed retry was answered with the first try's result
  and the screen said "saved" for a change never saved. Only when no answer came: a refusal saved nothing, so its fields
  stay open with a new key (owner, 2026-12-18; `RequestKeys.failed`).
- Offline / server down: show a clear "server offline" state and recover by itself when the
  connection returns. No page reload needed.
- Database functions raise specific error codes/messages (sql/RULES.md: ERROR LAYERS RULE); the
  app maps each one to a translated message. Server-side errors are logged to `system_error_log`.
- `system_error_log` is for the developer only. Neither app has a screen for it, and no app
  role can read it. Owners and staff see only the change history (`Log`): all of it with view_reports,
  otherwise only their own actions (sql/RULES.md: LOG READ RULE). Anything the owner
  must act on (a lost photo, a sync login problem) is shown on its own screen, never as a log.
  Why: it holds technical details and data from every business; the owner needs a clear action.

## 10. Code comments

- Every file starts with a comment: what this file is, and which page / service / table it belongs to.
- Every function, hook, component and non-obvious block gets a comment that says what it does
  and why, in plain words. Nothing vague: no "handles stuff", "misc", "helper".
- SQL: every table, field, constraint, trigger and function gets a comment with its why.
- When code changes, its comments change with it. A wrong comment is a bug.

## 11. No drift — code, SQL, docs, help and translations must always agree

**STRICT RULE — EVERY MENTION, EVERY FILE, SAME CHANGE.** This is a law for every AI model and
every person working here, with no exceptions:

Any change to the app — a table, field, function, trigger, rule, page, button, address, name,
number or decision — must update **every file in the repo that mentions it**, in the same
change, so the code, the SQL and the documentation never disagree.

How, every time:
1. **Search before you finish.** Search the whole repo (all files and folders, not only the
   ones you edited) for every name you touched, the old wording, and the rule names involved
   (e.g. `grep -rn "id_reservation_gifter"`, `grep -rn "go.fasolya.com"`).
2. **Update every hit:** `CLAUDE.md`, `AGENTS.md`, the sql/RULES.md, `ui-instructions.txt`,
   `sql/` (table, rpc, trigger and migration files, the templates, `sql/RULES.md`, `sql/INDEX.md`), `docs/`
   (page READMEs and `docs/INDEX.md`), the code, code comments, help entries, all four
   translation files, and any other notes file. `parked/` designs are updated too when the
   change affects what they describe, so they stay usable.
3. **Old wording is a bug.** Never leave an old sentence next to the new one. Replace it, or
   mark it clearly as replaced and point to the new rule.
4. **Say what you checked.** When reporting the change, list what you searched for and which
   files you updated, and anything you could not check.
5. **The automatic check is a floor, not the rule.** `scripts/check-consistency.py` (section 0)
   refuses a commit with an edited migration, a reference to a rule that does not exist, a `sql/`
   file without its header lines or `sql/INDEX.md` line, a table outside WHERE EACH TABLE
   EXISTS, or a table file without `id_business` that is not on the BUSINESS ISOLATION RULE's
   list. It cannot see two files that say different things in meaning; steps 1–4 are the
   only guard for that.

One change updates **everything** it affects, in the same commit:
- the `sql/` file (if the database is affected),
- the code (logic, view files for all three layouts, styles),
- the help entries and all four translation files,
- the page's docs README, `docs/INDEX.md` and `sql/INDEX.md`,
- the code comments,
- every other file the search in step 1 finds.

If you find two places that say different things, do not pick one silently.
Stop, show the owner both, and ask which is correct. Then fix every place.
Why: a rule written one way in one file and another way in a second file means whoever
builds from the second file builds the wrong thing, and nobody notices until it breaks.

## 12. Consistency checklist (run before saying a task is done)

- [ ] Searched the whole repo for every name and rule I touched, and updated every file that
      mentions it (section 11, STRICT RULE). No old wording left anywhere.

- [ ] SQL changed first, and the table header (fields, relationships, triggers, functions) matches the code.
- [ ] Every database change has a new numbered migration; no old migration was edited.
- [ ] No database was changed except by running a migration written in `sql/` first (SQL FIRST RULE),
      and development and tests used only the development databases (DEVELOPMENT DATABASE RULE).
- [ ] Every table is in exactly one group of WHERE EACH TABLE EXISTS (sql/INDEX.md), and its
      `EXISTS ON` line, its migrations' `RUNS ON` line and `sql/INDEX.md` say the same group.
- [ ] Every insert/update that depends on another value locks it first (LOCK BEFORE READ), and
      its file's `LOCKS:` line says what it locks.
- [ ] Every table that belongs to a business has `id_business`, every link is
      `(id_business, id_x)`, and every lock, read and write filters by `id_business`
      (BUSINESS ISOLATION, rule 9).
- [ ] Logic, view and style are still in separate files; views have no data access.
- [ ] Services used only through interfaces + `useServices()`.
- [ ] Desktop, tablet and phone views all updated and checked; LTR and RTL both work. Each is designed
      for its own device (THREE APPS, ONE PER SCREEN), with animation, hover, smooth transitions and 3D depth.
- [ ] Every page, window and part has its clear header: title, what it is or where you are (a window also its icon), Back for a
      window opened from a window (CLEAR HEADERS). The bell's notification cards are the one exception (section 8).
- [ ] On every size (phone included) the page fits the screen with no page scroll; each part scrolls inside itself, and
      the sidebar collapses cleanly (FITS THE SCREEN, SCROLLS INSIDE, COLLAPSES TO FOCUS).
- [ ] Every button has its help mark or is marked `obvious`, and the page's "How do I …?" questions still match the
      screen; help text and all strings exist in en, ar, syr, ku.
- [ ] Only the shared `Modal` and `Table` are used; tables sort by every heading with its arrow,
      load 50 at a time and say how many are loaded of how many (STRICT SCREEN RULES 18).
- [ ] The page is in the right business-type group, and what each type sees is decided only in
      `business-types/<type>.ts`; type-specific words use type keys in all four languages.
- [ ] Every failure shows a clear message and a way out; nothing can spin forever or lose input. Each
      cause has its own code and message (CLEAR ERRORS).
- [ ] Everything from outside is checked before it is used, every door and background job handles its failures, and a
      new door has a test that sends it garbage (NOTHING STOPS THE PROGRAM, section 9).
- [ ] Docs README for the page, `docs/INDEX.md` and `sql/INDEX.md` updated.
- [ ] Comments match what the code does now.
- [ ] Every claim I made about the app was read from its file, not guessed from a name or from memory (NEVER GUESS — READ
      FIRST, section 0, point 14); anything I could not find is reported as not found.
- [ ] Removed all unused legacy code, dead fallback paths, obsolete wrappers/UI/i18n/help/tests/docs left behind by this
      change so nothing misleads future developers (REMOVE UNUSED LEGACY CODE, section 0, point 15).
- [ ] Found every caller and reader of what I changed, and each one still works, or was updated in the same change (A FIX
      BREAKS NOTHING ELSE, section 0, point 13).
- [ ] Walked through every state, every connected flow and the real-world situations (two
      tablets, retry, offline, late sync, crash); every case is covered, or reported to the
      owner with an example and a proposed fix (section 0, point 8).
- [ ] No dummy data anywhere: screens and tests use real rows from a database, made through the real functions
      as a real business would (NO DUMMY DATA RULE, section 0).
- [ ] Every change has its tests: allowed case, every refusal, a failing-before test for a fix, and a
      guard test when the mistake could come back elsewhere (section 0, point 9). All tests pass.
- [ ] Every new or changed table and function has attack tests, and every function input is on the
      input list with its kind (sql/RULES.md: ATTACK TEST RULE).
- [ ] For a screen: every line of STRICT SCREEN RULES (section 6) checked on the real screen.
- [ ] For a screen: `scripts/ui-sweep.js` run on every page, tab and window it touches, signed in, at every checklist
      size, in Arabic and English, and it reports nothing (STRICT SCREEN RULES 29).
- [ ] For a screen: the design test checklist passes (docs/shared/ui/test-checklist.md), and its "Last run" says
      what was checked and what was not.
- [ ] Nothing contradicts anything else. Report anything you could not check.
