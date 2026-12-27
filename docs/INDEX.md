# Documentation index

The map of every app. Every page, sub page, shared component, service, table, RPC and trigger is
listed here with one line and a link. Rules: see [CLAUDE.md](../CLAUDE.md) section 3.

`docs/` mirrors `apps/` folder for folder, route groups included:
`apps/<app>/app/(<group>)/<page>/<subpage>/` → `docs/<app>/(<group>)/<page>/<subpage>/README.md`.
Groups: `(shared)` for every business type, or `(restaurant)`, `(hotel)`, `(clinic)`, `(retailer)`.

## Staff app pages (`apps/staff/`)

Add one line per page, under its group, when it is built:
`- [Page name](staff/(<group>)/<page>/README.md) — what it is for`

- [What your login can't do](staff/not-allowed.md) — on every page, the buttons a login may not press are faded and one line under the top bar names the missing permissions
- [Fresh screens on the shop PC](staff/fresh-screens.md) — every page reads again when it comes back, the network or the shop PC returns; "the shop PC is not answering" said within seconds, by its name; the pressed button spins; empty lists name only buttons the login may press
- [Error pages](staff/error-pages.md) — a crashed page shows "Something went wrong" in the shell with Try again; a crash of the whole app its own page

Built:
- [Login](staff/login/README.md) — Owner tab (email and 6-digit code, no password), Staff tab (link name, username, password; on a shop PC only username and password), the guard that closes every other page, a sign-in that could not be checked, the shop computer app's download, log out
- [Set up this shop PC](staff/setup/README.md) — on a new shop PC: a staff member asks for it, the owner approves it, the business is copied; then the login
- [Page not found](staff/unknown-address/README.md) — an address on fasolya.com that is no Fasolya app: the address typed and a link to fasolya.com
- [Bill](staff/(restaurant)/bill/README.md) — one bill: dishes tapped in the menu beside it and sent to the kitchen in one go, cancel an item, discount, payments with a number pad, closing (pay, debt, write-off), printing the bill or receipt again
- [Dashboard](staff/(restaurant)/dashboard/README.md) — today at a glance as cards (sales, owed to suppliers, owed by customers, floor, kitchen, online orders, latest changes), each opening its page (the restaurant's home)
- [Kitchen](staff/(restaurant)/kitchen/README.md) — every dish still to cook, a ticket per table, oldest first; tap a dish or All ready
- [Floor](staff/(restaurant)/floor/README.md) (Wants bill, Reserved, Move) — every table and takeaway bill as a card; tap to open or continue a bill; add or change a table in a window
- [Online orders](staff/(shared)/online-orders/README.md) — approve or reject app orders, leave items out with a reason, live; follow approved ones to delivered or cancel them
- [Bookings](staff/(restaurant)/bookings/README.md) — a day's bookings as a sorted table beside the one picked; deposits, arrival, cancel (windows)
- [Staff](staff/(shared)/staff/README.md) — the team beside the chosen person; Can log in and each permission a switch saved at once
- [Settings](staff/(shared)/settings/README.md) — four tabs: General (where it is, your link & search listing, the owner's POS login, the shop PC: approve it, switch to it, updates; closing the business), Preferences (theme, language, notifications), Currencies (a sorted table beside the one picked, rates), Payments (the business's own ZainCash, FastPay or Qi Card accounts); saved order notes live on Menu
- [Change history](staff/(shared)/logs/README.md) — who changed what and when, as a sorted table 50 at a time; by period and person; each change field by field
- [Printers](staff/(shared)/printers/README.md) — which printer prints which section, as a sorted table beside the printer picked; the sections no printer prints; the one that prints bills and receipts; the one "Print cancelled dishes" switch
- [Reports](staff/(shared)/reports/README.md) — four cards (sales of a period, cash, what you owe and are owed) over the month-end table (reads only)
- [Insights](staff/(shared)/insights/README.md) — the stock forecast (with holidays and expiry), the cheapest supplier and price rises, waste, profit by item and busy hours; the owner and advanced_reports (reads only)
- [Expenses](staff/(shared)/expenses/README.md) — the expenses as a sorted table, 50 at a time, beside the cash drawer and tips; every change in a window
- [Inventory](staff/(shared)/inventory/README.md) — stock per product with section, bar, cost, value and expiry, sorted by any column and loaded 50 at a time; batches with supplier and the stock outs, each 50 at a time; stock out (damaged, expired, used) and the Low limit (windows); every batch comes on an invoice and is fixed there (STOCK FROM AN INVOICE RULE)
- [Suppliers](staff/(shared)/suppliers/README.md) — suppliers searched by name or email, in a table sorted by any column and loaded 50 at a time; a tap opens the supplier's own page
  - [Supplier](staff/(shared)/suppliers/supplier/README.md) — one supplier: what you owe, their invoices coloured overdue / not paid / paid with a filter and every column sortable, the invoice beside them (products as a compact list with what is left, the barcode and the returns; a line tapped to correct, return or delete it; discount, payments, due day); a new invoice with the whole paper in one window: known or new products, expiry, barcode by camera or scanner gun
- [Customers](staff/(shared)/customers/README.md) — your customers in a table sorted by any column and loaded 50 at a time, what each owes per bill; add, edit, pay a debt, write off (windows)
- [Corrections](staff/(shared)/corrections/README.md) — the closed bills as a sorted table beside the one picked; money back, items back, fix a payment (windows); overpaid bills, returned in cash or card
- [Reservation History](staff/(shared)/history/README.md) — every closed bill as a sorted table filtered by paid / unpaid, a name, days, total, dish or a customer's scanned QR code, beside the one picked: who joined, items, payments and debts (read only)
- [Menu](staff/(shared)/menu/README.md) — sections as chips, every product in a table sorted by any column and loaded 50 at a time, prices, kitchen costs, on sale, photos (up to 3, turned, cropped square and coloured in the photo editor first)

Built for restaurants (all pages above); hotel, clinic and retailer pages come later (CLAUDE.md Build order, pending-issues.md).

## Customer app pages (`apps/customer/`)

Built exactly as the customer studio's Fresh layout (owner, 2026-11-27); the frame and its rules: [Customer app](customer/README.md) (with the error pages and "New version ready").
- [Login](customer/login/README.md) — sign up and log in with an email code, then your name and nickname
- [Places](customer/places/README.md) — every place, pinned first; search, type, near me, pin (shown at go.fasolya.com)
- [A place](customer/[slug]/README.md) — a place's own link: its menu and ordering, open before signing in; in search engines and go.fasolya.com's sitemap unless its owner turned it off (0294)
- [Join a table](customer/[slug]/join/README.md) — the table's QR link: joins its bill, then opens your table
- [Your table](customer/[slug]/(restaurant)/table/README.md) — seated at a restaurant: Menu, Bill, Gifts and Chat tabs
- [Orders](customer/orders/README.md) — your orders on their way and where each one is now
- [History](customer/orders/history/README.md) — every closed bill you were on, newest first: paid / unpaid (your own debt), days, and a QR code staff scan
- [Account](customer/account/README.md) — photo (placed in the photo editor), name, nickname, theme, language, phones, addresses, debts (confirm, and pay online: 0319), blocks, delete

The top-level pages use only names already on the reserved list (sql/RULES.md: SLUG RULE: login, account, orders), so
no business link can hide them. Built for restaurants (the list above); hotels, clinics and shops later (pending-issues.md).
(Replaced: the planned list of 2026-11-26, with `[slug]/(restaurant)/menu/`, `cart/`, `my-bill/` and `people/`. As
built, the menu and the order are on the place's own page, and the bill, gifts and chat are tabs of
`[slug]/(restaurant)/table/`.)

## The Android staff app (`apps/staff-android/`)
- [Android staff app](staff-android/README.md) — shows the shop PC's staff app and reaches it with no internet, always encrypted; its alerts with the screen off; its first screen, its key, trying and publishing it; downloaded from the staff app's install window and fasolya.com's Download window (`shared/ui/android-app.ts`)

## Website pages (`apps/website/`)

The product website fasolya.com: plain files, no login, no database. Add one line per page.
- [Restaurant page](website/restaurant/README.md) — fasolya.com (and /en/, /syr/, /ku/, /restaurant/): what Fasolya does for a restaurant, its features, its two apps with their links, and the price; what search engines read (Search engines); Google Analytics on fasolya.com only (Visitor counts); the Privacy window at fasolya.com/#privacy; the Download window at fasolya.com/#download, opened from the top bar and The apps (the shop computer's installers)

## Admin app pages (`apps/admin/`)

The app of Fasolya's own team at admin.fasolya.com: [Admin app](admin/README.md) — what it is, its address, login and deploy steps.
- [Login](admin/login/README.md) — email code, for the emails in `admin_user` only
- [Overview](admin/overview/README.md) — businesses counted (all or one type), backups, alerts, shop PCs with a problem
- [Businesses](admin/businesses/README.md) — every business, its status and months; add a month paid by hand, take one back
- [Shop PCs](admin/shop-pcs/README.md) — every shop PC's version, last contact, unsent changes, errors and health
- [Errors](admin/errors/README.md) — `system_error_log` grouped by code and business, each group's last rows
- [Alerts](admin/alerts/README.md) — what the alert job raised; the ones shown are marked seen
- [Settings](admin/settings/README.md) — admins, alert emails, this device's notifications, what every admin did

## Business types

One line per type file in each app:
- [restaurant](staff/business-types/restaurant.md) — its menu and home page (staff app)

## Shared components (`shared/ui/`)

Add one line per component: `- [Name](shared/ui/<component>.md) — what it does`

- [Logo](shared/ui/brand.md) — the F of four: its files, which one each place uses, how to make them again
- [Themes](shared/ui/themes.md) — the Theme type, each app's themes/ folder, which theme is shown, the contrast check
- [Motion tokens and base styles](shared/ui/motion.md) — every duration and easing, the font, page colors and the 0.25s theme change
- [Languages and direction](shared/ui/i18n.md) — the four languages, right to left, the translate function with type words, money and dates, the key check
- [Test checklist](shared/ui/test-checklist.md) — what every screen must pass: automatic checks, themes, layouts, languages, motion, accessibility, failures; and its last run
- [Components and providers](shared/ui/components.md) — the shell (Blanc side menu, Apple top bar, phone tab bar, Install app), the install guide and banner, the offline screen and New version ready, Tile strip (segmented switch), the user card's look window, Modal (light opening, modals on top), Notifications (the bell's cards), Table (sorts by its headings, 50 rows at a time, loaded of total, pages joined once each by joinPage), Help button, Help panel (the movable "How do I…?" help, docked beside an open window by help-dock), Button, Back link, Search field, Checkbox, Section title, Icon, Monogram badge, Input, Password rules (the ticking password checklist), Progress bar (percentage and time left), StatusPill, AnimatedNumber, ListRow, Toast, Skeleton; Photo editor (crop, turn, looks: the Menu's photos and the customer's own) and its maths (photo-edit.ts); appearance, language, reduced-motion (`prefers-reduced-motion`) and screen-size providers

## Services (`shared/services/`)

Add one line per service interface: `- [Name](shared/services/<service>.md) — what it does, which implementations exist`
- [Services](shared/services/README.md) — Db, useServices, error codes and timeouts, tests on real rows
- [Online orders](shared/services/online-orders.md) — the waiting app orders, approving and rejecting, live updates; Supabase version, tested on real rows
- [Bills](shared/services/bills.md) — places, open bills, a bill's items and money, the kitchen list; Supabase version, tested on real rows
- [Staff](shared/services/staff.md) — staff, permissions; Supabase version, tested on real rows
- [Settings](shared/services/settings.md) — currencies, rates, closing, the online payment account; Supabase version, tested on real rows
- [Logs](shared/services/logs.md) — the change history, filtered and paged; Supabase version, tested on real rows
- [Printers](shared/services/printers.md) — the printers by name, their paper and sections, the bills printer, what the shop computer finds and a test print; Supabase version, tested on real rows
- [Bookings](shared/services/bookings.md) — a day's bookings, places, and the booking functions; Supabase version, tested on real rows
- [Corrections](shared/services/corrections.md) — closed bills, corrections, and overpaid bills; Supabase version, tested on real rows
- [History](shared/services/history.md) — every closed bill for Reservation history, and who joined with the app; Supabase version, tested on real rows
- [Reports](shared/services/reports.md) — sales, totals, month-ends; Supabase version, tested on real rows
- [Insights](shared/services/insights.md) — forecast, suppliers, waste, profit, busy hours; Supabase version, tested on real rows
- [Expenses](shared/services/expenses.md) — expenses, kinds, the drawer and cash moves; Supabase version, tested on real rows
- [Inventory](shared/services/inventory.md) — stock, batches, losses, corrections; Supabase version, tested on real rows
- [Suppliers](shared/services/suppliers.md) — suppliers, invoices, stock received, invoice money; Supabase version, tested on real rows
- [Customers](shared/services/customers.md) — the business's customers and their debts per bill; Supabase version, tested on real rows
- [Customer services](shared/services/customer.md) — the customer app's sign-in, account and places; reads direct, writes through the customer cloud API; chats locked on the phone (`chat-lock.ts`, CHAT ENCRYPTION RULE, 0298); tested on real rows
- [Login](shared/services/auth.md) — who is signed in, the owner's email login, log out, a login taken away; tested on real rows
- [Menu](shared/services/menu.md) — sections, products, prices, kitchen costs, what is on sale and why not; Supabase version, tested on real rows
- [Shop PC](shared/services/shop-pc.md) — the owner's Shop PC card (approve, reject, switch, go back to the cloud during a switch, move back to the cloud) and the shop PC's setup page; Supabase version, tested on real rows
- [Push](shared/services/push.md) — notifications on this device: on, off, following whoever signs in; Supabase version, tested on real rows
- [Admin](shared/services/admin.md) — the admin app's login (email code, a fresh code for a change) and one call per `admin_*` function; Supabase only, tested on `fasolya_dev_cloud` (`supabase/admin.int.test.ts`)

## Cloud functions (`cloud/functions/`)

- [Cloud functions](../cloud/functions/README.md) — `staff-login`, the signing function for staff logins; `customer-api`; `customer-signup`, a customer account made with Face ID and no email; `push-sender`, the push notifications; `shop-pc-dns`, the shop PC's DNS records and Let's Encrypt challenge; `payment-gateway`, a business's own ZainCash, FastPay or Qi Card account, checked with the provider and its secret kept in the Vault; `payment-sweep`, every minute asks the provider about online payments whose customer never came back; `admin-alert-sender`, emails and pushes admin alerts
- [Email templates](../cloud/email-templates/README.md) — the 6-digit code emails, each in the person's own language, and the code that adds an email to a Face ID account

## Shop PC (`shop-pc/`)

- [Server program](../shop-pc/server/README.md) — the local server: the staff app's files, its table reads and function calls against the local database as the staff member's login, the POS login signed with the local key, live updates from LISTEN/NOTIFY, app orders in hybrid (read and answered on the cloud with the PC's device token, the bill here), pairing, the first copy of the business, the sync worker, the hourly jobs (the nightly recount, the monthly figures, the clean-ups), the move back to the cloud, migrations at start, the updates (checked and downloaded every hour, installed only by the owner's Update now)
- [Installer and updates](../shop-pc/installer/README.md) — Setup.exe for Windows and a .deb for Linux (PostgreSQL and the program as services), the launcher that swaps versions and goes back from one that will not start, the signed release list, the release workflow (`.github/workflows/release.yml`, `scripts/release/`), the development database brought up to date on every push (`.github/workflows/dev-database.yml`), the release key

## Database

See [sql/INDEX.md](../sql/INDEX.md) for every table, RPC and trigger function.
