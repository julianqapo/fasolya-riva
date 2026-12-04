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

## Customer app: History's "More" counts visits twice on a double tap, and is silent when it fails (owner, 2026-12-03: later)

- **What goes wrong:** "More" on History loads the next 20 visits with no check that a load is already running, so two quick
  taps load the same 20 twice; and when the load fails while visits already show, nothing is said
  (`apps/customer/app/orders/history/history.logic.ts`: `more`, `error`).
- **Example:** Lana taps More twice on slow internet; Riva says 8 visits, she was there 4 times, and each dinner is listed
  twice. With no internet, More does nothing at all, and she thinks she has seen everything.
- **Proposed fix:** one load at a time (a busy flag that also shows the button as loading), and the failure as one line with
  Try again beside More, as Places does since 2026-12-03 (`moreError`). A test for both.
- **What it changes:** the History page only. Nothing saved is wrong: it is only what the screen shows until it is opened again.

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

## The table rule for menu and product names comes in the next update (found 2026-12-01)

- **What is missing:** since 0193 the four functions that write a section's or product's name refuse anything but en, ar,
  syr and ku, each a text of at most 120 characters (`fn_name_valid`). The tables themselves still accept more (DATABASE
  IS THE GATE RULE). It cannot come in the same update: menu and product are synced, and a shop PC still on the old
  version could save a longer name that the cloud would then refuse, stopping that shop's sync (SAFE CONSTRAINT RULE).
- **Example:** none from the apps (their name fields take 120 characters); only a row written past the functions.
- **Proposed fix:** in the next release, a migration that adds `CHECK (public.fn_name_valid(name)) NOT VALID` to `menu`
  and `product`, with an attack test that writes a bad name straight into each table.

## A very big shop cannot move back to the cloud (found 2026-12-04)

- **What goes wrong:** the move compares each table as one text, at most 1 GB (PostgreSQL's limit), about 1.7 million order lines, and
  one table may take 55 seconds on the cloud (0220). A shop past that cannot finish the move back; nothing is lost: after 5
  minutes without progress its orders go on on the shop PC, and the PC tries the comparison again at most once an hour.
- **Example:** Riva sells 1,500 dishes a day; after three years the order lines are past it, and "Move back to the cloud" never ends well.
  300,000 lines (about 7 months) took 15 seconds on a fast computer.
- **Also to check:** that the development Supabase project really gives the function its 55 seconds (its logins have a limit of 8).
- **Proposed fix:** compare big tables in pieces (by ranges of ids), each its own call, so neither the size nor the time grows with
  the shop's age; the same pieces then serve the daily comparison.
- **What it changes:** get_sync_checksum and fn_sync_checksum (new inputs with defaults), sync.ts, SYNC BARRIER in sql/RULES.md.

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
