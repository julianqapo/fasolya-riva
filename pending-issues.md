# Pending issues

Problems we found and decided to fix later. Each one says what goes wrong, a real example, the
proposed fix and what it would change. When an issue is fixed, remove it from this file in the
same change that writes the fix into `sql/` (or into the design notes, for what a program does).

Other open issues kept in `sql/` or the design notes themselves: none.

---

## A customer's "wants bill" in hybrid mode never reaches the shop

- **What goes wrong:** a customer asks for the bill in the app (ask_for_bill). The phone talks only to the cloud, so for
  a hybrid business the request is saved on the cloud copy of the bill only (SYNC LOCK GUARD exception, 0125). The shop's
  tablets read the shop computer's own database, so the Floor never shows "Wants bill"; and the next sync of that bill
  from the shop puts the field back to the shop's value (owner's decision: the shop's copy wins).
- **Example:** Riva's restaurant runs on its shop computer. Sara at table 3 taps "Ask for the bill"; the waiter's
  tablet still shows table 3 as an ordinary open table, and Sara waits.
- **Proposed fix:** the local server (Build order, step 5), which already watches the cloud for online orders, also
  watches reservation.bill_requested_at on the cloud and calls set_bill_request on the shop computer when it appears.
  Nothing changes in the database; it is a job of the local server program.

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

## Finding the shop PC during a long internet outage (hybrid, owner: last phase, 2026-11-25)

- **What goes wrong:** tablets find the shop PC by its name (`<organization_slug>.local.fasolya.com`), which they look up
  on the internet. During a long outage they cannot look it up, so they lose the shop PC although it is on the same
  network. A short outage is fine (tablets remember the answer for a while). Cloud businesses are not affected.
- **Example:** Riva's internet drops on Friday night for 3 hours; her tablets show "server offline" and nobody can take
  orders, although the shop PC is running.
- **Today's design:** CLAUDE.md section 2, Local address and HTTPS, step 6: the router is set once (a fixed address for
  the PC, and the PC as the network's name server). The owner does not want anyone to touch the router.
- **Options to choose from:** (a) the shop PC makes its own staff Wi-Fi ("Riva POS") and answers the name itself; solid
  on the Linux mini-PC, unproven on Windows, about one room of range; (b) a small Wi-Fi box we set up before shipping;
  (c) an emergency address: during an outage the app opens `http://<PC address>` in the browser; no setup, but staff log
  in again and passwords travel without the padlock over the shop's Wi-Fi.; (d) a real tablet app (the staff app wrapped,
  e.g. with Capacitor), which may connect to the shop PC's saved address securely; it needs Google Play / the App
  Store or a hand install on Android.
- **When:** the last phase, after the apps work (owner, 2026-11-25). None of the options changes the database, the
  pages or the local server's design. First test it for real: an Android tablet and an iPad on the shop's Wi-Fi, the
  internet turned off, how long each still finds the shop PC.
- **What it changes:** CLAUDE.md section 2 (Local address and HTTPS) and the installer; option (c) also the shared app
  shell and the local server. No database change.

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

---

## Password logins still possible through Supabase's own sign-up (owner and customer)

- **Problem:** the apps never show a password (EMAIL CODE LOGIN RULE), but Supabase's public sign-up address still
  accepts an email with a password. Someone who calls it directly gets an account that logs in with a password, and
  the database still accepts a password login: `fn_owner_reauth` takes amr 'password' (0093), and the customer
  functions take any Supabase login.
- **Example:** someone signs up as a customer through Supabase's address with "sara@…" and a password, without ever
  opening the app; they never prove they hold the mailbox, and can order as that customer.
- **Proposed fix (database, one migration):** a login made with a password gets nothing: `custom_access_token_hook`
  adds no business claims to it, `fn_owner_reauth` accepts only 'otp', and `fn_customer_uid` refuses it
  (NO_PERMISSION), with attack tests for each; plus, in every Supabase project, password sign-up switched off where
  the dashboard allows it.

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

## The shop PC program's two missing ways in (settle when the shop PC program is built)

- **What goes wrong:** found in the database audit (2026-11-27). Two jobs of the shop PC program have no function they may
  call yet: (1) the sync worker reads its own pending `sync_queue` rows to send them, but no function granted to
  `fasolya_local_server` returns them; (2) the daily check (SYNC HEALTH RULE) needs the cloud's checksum of the same
  table, but no cloud function lets the shop PC's cloud login run `fn_sync_checksum` there.
- **Example:** Riva's shop PC starts in hybrid; its sync worker cannot read the queue, so nothing reaches the cloud, and the
  daily check never compares the two copies.
- **Proposed fix:** when the program is written, add the two small functions it needs (one on the local server granted to
  `fasolya_local_server`, one on the cloud for the server's login), each with its own rights and attack tests (Q12 guard).
- **Why it waits:** the program is not written yet, so what it needs to read is not settled. Fixed 2026-11-27 (0128): the
  four functions it already had now run (they were refused with "permission denied").

