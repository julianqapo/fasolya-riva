# Pending issues

Problems we found and decided to fix later. Each one says what goes wrong, a real example, the
proposed fix and what it would change. When an issue is fixed, remove it from this file in the
same change that writes the fix into `sql/` (or into the design notes, for what a program does).

Other open issues kept in `sql/` or the design notes themselves: none.

---

## Customer app: hotels, clinics and shops have no pages yet (owner, 2026-12-01: later)

- **What goes wrong:** the customer app shows only restaurants. A hotel, clinic or shop appears in Places, but its own
  page (go.fasolya.com/<slug>) only says it is "not open in the app yet" (apps/customer/business-types/index.ts lists
  restaurant only).
- **Example:** Shifa Clinic is on Fasolya; a customer finds it in Places, taps it, and cannot book anything.
- **Proposed fix:** for each type, design its customer pages in parked/apple-design/customer.html first (a hotel: rooms
  and a stay; a clinic: appointments; a shop: products and a cart), then add its route group under
  apps/customer/app/[slug]/, its business-types/<type>.ts and its line in business-types/index.ts, as CLAUDE.md "Adding
  a new business type" says. Restaurant first was the owner's decision (Build order); the staff side of each type comes
  first too.
- **What it changes:** the customer app only, one type at a time; the database already holds every type.

---

## Iraqi cards declined by Stripe

- **What goes wrong:** the subscription is paid only through Stripe, on the owner's account in Canada (SUBSCRIPTION
  RULE). Many cards issued in Iraq are declined for foreign online payments, or cannot pay online at all, so a business
  in Iraq may have no way to pay.
- **Example:** Riva's restaurant in Erbil reaches the end of its free month and taps "Pay" with a Qi Card; Stripe
  declines it. Her cloud stops taking online orders and new bills, and nothing offers her another way to pay.
- **Proposed fix:** a second way to pay, e.g. a local payment service, or a payment the owner of Fasolya records after a
  bank transfer. Each goes through record_subscription_payment like Stripe, with its own payment reference, so one
  payment still adds exactly one month.
- **Why it waits (owner, 2026-11-25):** launch with Stripe only and see how many Iraqi cards are really declined. The
  owner has people in Iraq who will collect payments by hand; when that starts, a payment they collected is recorded
  the same way (one payment = one month). To settle then: who may record such a payment, and how it is proven.
- **What it changes:** the billing Edge Function (or a second one), possibly a second database role allowed to call
  record_subscription_payment, its attack tests, and the SUBSCRIPTION RULE. Saudi and Canadian cards are not affected.

## A refused "Send" does not say which item was wrong (note or shape)

- **What goes wrong:** send_order refuses the whole send when one item's note is longer than 500 characters or an
  item is badly formed, but the error names only the bill (`'reservation'`, the bill id), not the item. The SEND
  ORDER RULE says the waiter sees which item was refused. The other refusals (out of stock, unknown or removed
  product, no price, quantity 0) already name the product.
- **Example:** a waiter picks 8 items for table 5 and pastes a 600-character message into one burger's note; "Send"
  is refused with "a note has at most 500 characters", and the tablet cannot highlight the burger, so she opens
  every note to find it.
- **Why it waits (owner, 2026-11-25):** a working app checks the note length as the waiter types and never sends a
  badly formed item, so the database refusal shows only when the app has a bug.
- **Proposed fix:** in those two checks of send_order, report the item's position in the list as sent
  ("item 3 of 8") in the error, so the tablet can highlight it; same code (INVALID_VALUE).
- **What it changes:** send_order and a new migration (both servers), one attack test (a send whose 3rd item has
  a long note points to item 3), one line in the SEND ORDER RULE. No table change.

## Move fasolya.com's DNS to Cloudflare (owner: last phase, 2026-11-26)

- **Where it stands (2026-11-28):** switched. fasolya.com is in the Cloudflare account support@fasolya.com on the Free
  plan (zone f066e611e4c23e124d87190428bd56ae), and Namecheap's nameservers are set to aisha.ns.cloudflare.com and
  ashton.ns.cloudflare.com. All of Namecheap's records were copied first, so nothing broke at the switch. Kept:
  Microsoft 365 email (MX, SPF, autodiscover, DKIM selector1 and selector2, the MS and Google verification TXT records)
  and Resend's records. Removed (owner, 2026-11-28): the old Firebase apps' records (fasolya.com A, www, customer,
  owner, sale, staff, and the hosting-site TXT); the apps built here replace them, so fasolya.com and those names answer
  nothing until the new apps are on Vercel. The Firebase projects themselves were left as they are.
- **What is left:** Cloudflare shows the zone as active once it sees the new nameservers (usually within hours); if it
  still says "pending" after a day, press "Check nameservers now" on the zone's Overview page. From now on, every DNS
  record is changed in Cloudflare only; Namecheap's Advanced DNS page no longer counts.
- **Example of what goes wrong if forgotten:** a record added at Namecheap is never seen, e.g. Resend's records there
  would never verify, and the code emails would still reach only the Resend account's own email.

## Remove the pretend services (owner, 2026-12-01: NO DUMMY DATA RULE)

- **Where it stands:** `shared/services/mock/` still holds a pretend version of the one service left (stock,
  held until its shop PC fix: see below) with rows written in code, tested only against themselves. Done (2026-12-01): Settings, Staff, Logs, Printers,
  Bookings, Menu, Bills, Expenses, Suppliers, Customers, Corrections, Reports, Online orders, the customer app, push, the shop PC card and the login, each now tested on real rows in `shared/services/supabase/<area>.int.test.ts` (the cloud-only ones on `supabase/dev-cloud.int.ts`). Also dummy data, same fix: the `supabase/*.test.ts`
  files that answer with a fake client and rows written in code, and `sql_test/60_nightly_jobs.sql`, which writes 55
  month-ends straight into `monthly_business_summary_snapshot` with its triggers off instead of letting the nightly job
  make them.
- **Example of what goes wrong if left:** moving Settings found the pretend service wrong three times: it let a first
  POS login without a password fail as WEAK_PASSWORD (the database says INVALID_VALUE), refused a rate on the base as
  INVALID_VALUE (the database: NOT_FOUND), and never ended the owner's login when they set a new POS password (the
  database does, STAFF TOKEN RULE).
- **Fix, one service at a time:** write `shared/services/supabase/<area>.int.test.ts` with the shared
  `supabase/dev-server.int.ts`: it makes its rows through the real functions as a real business would (menu, bill,
  send, pay), checks the answers, and undoes what it added the way the owner would, so the next run starts the same.
  Then delete that pretend service and its test, and its mentions in `docs/INDEX.md`, `docs/shared/services/*.md`, the
  service files' comments and `shared/services/package.json`. Keep a stand-in only for a device (push service,
  printer). Remove this entry with the last one.

## Deleting the base currency is refused with the wrong reason (found 2026-12-01)

- **What goes wrong:** `delete_currency` checks "in use" before the base, and the base always has a rate once a second
  currency exists, so deleting the base answers CURRENCY_IN_USE ("this currency is used; stop offering it instead")
  instead of BASE_CURRENCY_DELETE, which its header promises. It is still refused (the table's trigger also refuses it).
- **Example:** only a direct call can reach it: the Settings page shows no Delete on the base currency. A future screen
  that offered it would tell the owner to "stop offering" their base currency, which they cannot do either.
- **Proposed fix:** a migration that checks `is_base` first in `delete_currency`, raising BASE_CURRENCY_DELETE; the
  waiting test in `settings.int.test.ts` (marked todo) then passes. Or leave it: nobody can reach it from a screen.

## Stock losses cannot be recorded on a shop PC (found 2026-12-01)

- **What goes wrong:** the shop PC's allow-list (`shop-pc/server/src/allowlist.ts`) lacks `record_damage`,
  `record_write_off`, `record_consumption` and `record_return_to_supplier`, so every loss tapped on the Inventory page of
  a hybrid shop, or a cloud shop working through its PC, is refused ("no function may be called here"). The guard test
  (`allowlist.test.ts`) did not see them: the Inventory service picks the name from a table (`FN[kind]`), and the guard
  reads only names written out in a call.
- **Example:** Riva's cook drops a bag of rice on Friday; the owner taps Damaged on the tablet at the restaurant and gets
  "Something went wrong"; the stock still counts the rice, so the evening's sales take it from a bag that is gone.
- **Proposed fix:** add the four names to the allow-list, and make the guard also read the names in such tables (or write
  the four calls out in `supabase/inventory.ts`); `supabase/inventory.int.test.ts` (waiting, not committed) then passes.

## Approving an app order ignores a rejected line that is not in it (found 2026-12-01)

- **What goes wrong:** `approve_online_order_cloud` never checks that each unticked line it is sent belongs to the order
  (REQUEST VALIDATION RULE): an id from another order, or none at all, is ignored, and the whole order is approved.
- **Example:** only a request the staff app never sends can reach it (the page sends the ids of the order shown). A
  faulty or forged request that meant to reject line 21 of order A, but named a line of order B, approves all of order A
  and puts the dish the kitchen is out of on the bill.
- **Proposed fix:** a migration that raises INVALID_VALUE when a rejected id is not a waiting line of that order, saving
  nothing; the waiting test in `supabase/online-orders.int.test.ts` (marked todo) then passes.

## Reports count a bill by when it opened, not when it closed (found 2026-12-01)

- **What goes wrong:** `supabase/reports.ts` sums the closed bills whose `created_at` is in the period, while the page
  and its interface say "the bills closed since". A bill opened before midnight and closed after it is missing from the
  new day's sales and counted in the day before, which had ended when it was paid.
- **Example:** table 4 sits down at 23:40 and pays 60,000 IQD at 00:20; the owner's "Today" report the next morning
  leaves out those 60,000, and the drawer holds 60,000 more than the day's sales say.
- **Proposed fix:** filter on `discharged_at` instead of `created_at` (app code only, no migration); add a check to
  `supabase/reports.int.test.ts`.

## A debt in the customer app has no currency (found 2026-12-01)

- **What goes wrong:** `list_my_debts` gives each debt's currency as its code only (`"IQD"`), while the customer app
  reads it as the full currency (code, symbol, decimals), so every debt on Account and in the bell comes with no currency
  at all, and with 0 decimals.
- **Example:** Riva works in IQD and puts 15,000 on Sara's account; Sara's bell shows "15,000" with no "IQD". A place
  whose base currency is the US dollar puts $12.50 on her account; amounts are kept in cents, so she is asked to confirm
  "1,250".
- **Proposed fix:** a migration that makes `list_my_debts` give the currency as `get_business` does (code, symbol,
  decimal_places); the waiting test in `supabase/customer.int.test.ts` (marked todo) then passes.

## A garbled QR code gives "Something went wrong" (found 2026-12-01)

- **What goes wrong:** a table's join code is a uuid; a link whose code is cut or mistyped is not one, so the database
  refuses the call before `join_reservation` runs, with a raw error the app can only show as "Something went wrong"
  (CLEAR ERRORS), instead of "This table is not open yet, or the code is wrong".
- **Example:** Lana's camera reads a scratched QR code as `.../join/412/3f2a9`; she is told something went wrong and
  tries again and again, instead of being told to ask the waiter.
- **Proposed fix:** the customer service refuses a code that is not a uuid's shape with NOT_FOUND before calling (app
  code only, no migration); the waiting test in `supabase/customer.int.test.ts` (marked todo) then passes.

## Before launch: the live apps run on the development database (owner, 2026-11-29)

- **Where it stands:** `restaurant.fasolya.com`, `go.fasolya.com` and `fasolya.com` are live on Vercel and built from
  every push to `main`, and all of them use the development Supabase project (CLAUDE.md section 2, Deploying on Vercel).
- **Example of what goes wrong if forgotten:** a real restaurant signs up on `restaurant.fasolya.com` after launch;
  its business, bills and payments land in the development database, which the tests drop and rebuild.
- **Fix, at launch:** create the production Supabase project from the migrations (SCHEMA DEPLOYMENT RULE), put its
  address and keys in each Vercel project's Production environment (the staff app also its push key, with the
  push-sender's secrets on that project), and turn the push-to-`main` builds into the release workflow (Releases and
  updates), so a screen never goes live before the database it calls. Then remove this entry.

## Syriac city names

- **What goes wrong:** the city list (CITY LIST RULE, 0116) comes from GeoNames, which has a Syriac name for only one
  town (Zakho). Every other town shows its English name to a user who chose Syriac.
- **Example:** a customer using the app in Syriac picks her delivery city and sees "Ankawa" in Latin letters instead of
  its Syriac name.
- **Proposed fix:** a Syriac speaker writes the Syriac names of the Iraqi towns that need them (Ankawa, Qaraqosh,
  Bartella, Alqosh, Tel Keppe, Duhok, Erbil, Mosul, Baghdad, …); one migration fills city.name_syr for those rows.
  Al Qūsh (Alqosh) is not on the list yet, because GeoNames gives it no population: the same migration adds it.
- **What it changes:** one migration on the city table (cloud), its line in sql/INDEX.md. No function changes.
- **Draft to check (2026-12-01, not checked by a Syriac speaker; owner: wait for a checker):** Mosul ܡܘܨܠ, Baghdad ܒܓܕܕ,
  Erbil ܐܪܒܝܠ, Duhok ܢܘܗܕܪܐ, Kirkuk ܟܪܟܘܟ, Basra ܒܨܪܐ, Tel Keppe (Tallkayf) ܬܠܟܐܦܐ, Bartella (Bartalah) ܒܪܛܠܐ,
  Qaraqosh (Al-Hamdaniya) ܒܓܕܝܕܐ. Ankawa is not on the list either: it and Alqosh need their GeoNames ids checked first.

---

## The code emails need Fasolya's own email sender before launch

- **Problem:** Supabase's built-in email sends only a few emails an hour and only to the project's own team members.
  Fine for testing on the development project; on production, owners and customers would not get their login code.
- **Example:** on opening day, 20 customers try to log in within an hour; after the first few, nobody gets a code.
- **Done on development (2026-11-26):** the development project sends through Resend (`smtp.resend.com`, port 465, user
  `resend`, a sending-only key) from Resend's test address `onboarding@resend.dev`, at up to 100 emails an hour. Why the
  test address: it needs no domain set up, but it delivers only to the Resend account's own email
  (julian.qapo@gmail.com), so only the owner can test with it.
- **Done (2026-11-28):** fasolya.com is verified in the Resend team "fasolya" (login support@fasolya.com, owner's rule:
  every account of the app uses that email), region North Virginia, no click or open tracking. Its records are in
  Cloudflare, DNS only: TXT `resend._domainkey` (DKIM), CNAME `send` and `rsend` → `*.forge.rmta.net`, TXT `_dmarc`
  `v=DMARC1; p=none;`, and the TXT `resend-domain-verification=…` that moved the domain from the old Resend team
  (julian.qapo@gmail.com). Resend's optional "receive" MX was not added: it would take fasolya.com's mail away from
  Microsoft 365.
- **Done (2026-11-28):** the development project sends through the new team: Resend's Supabase connection set its SMTP
  (key "Supabase Integration", sender Fasolya `support@fasolya.com`, owner's choice). Checked: a code sent to a yahoo
  address was delivered.
- **Still to do before launch:** the same Resend connection for the production project.

## The shop PC's own Node.js and PostgreSQL are not updated by a release (found 2026-12-01)

- **What goes wrong:** CLAUDE.md (Releases and updates, Upgrading PostgreSQL itself) says a small PostgreSQL update
  comes inside a normal release. On Windows, Node.js and PostgreSQL sit in `Program Files\Fasolya`, outside the version
  folder that an update replaces (shop-pc/installer/README.md), so a release never changes them; only running Setup again
  does. On Linux, apt updates the system's PostgreSQL by itself, at the time apt chooses, not at 4 am; Node.js is the one
  the `.deb` put there.
- **Example:** PostgreSQL 17.13 fixes a security hole in March. Linux shops get it from apt (maybe at noon, a few
  seconds offline); every Windows shop stays on 17.12 until someone runs the new Setup.exe on that PC.
- **Proposed fix:** the update package for Windows carries Node.js and PostgreSQL's program files when their pinned
  version changes; at 4 am the launcher stops the PostgreSQL service, swaps its program folder (the data folder stays),
  starts it, and goes back to the old folder if it does not start. Node.js the same way, beside the launcher. On Linux,
  hold the `postgresql` package from apt's automatic updates and let the 4 am install run `apt-get install` for the
  pinned minor version. Or leave it: Setup run again by hand once a year is enough until the first security fix.
