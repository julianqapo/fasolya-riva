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

## Online payments, the customer side (owner, 2026-12-13: next, after the owner's settings)

- **Where it stands:** the owner saves the business's own ZainCash account, it is checked with ZainCash and switched on
  (ONLINE PAYMENT GATEWAY RULE, 0295; Settings → Business, Online payments). Customers cannot pay with it yet:
  customer_online_payment exists but nothing writes it.
- **Example:** Riva switches ZainCash on; Sara at table 4 still has no "Pay online" on her Bill tab.
- **Proposed fix:** a "Pay online" button on the customer's Bill tab: the database works out what is left to pay and
  makes the customer_online_payment row; the payment-gateway cloud function starts the ZainCash payment and sends the
  customer to ZainCash's page; on the way back (and by ZainCash's own notice, live only) the cloud function asks
  ZainCash for the payment's status and only then marks it paid; a cloud business's bill gets its payment row at once, a
  hybrid shop PC fetches it from the cloud. The customer sees "Paid online" on the Bill tab and in History. To settle
  then: which payment method the bill shows (today cash, card or transfer), the amount when two people pay at once,
  and a refund from the Bill page.
- **Also waiting on others:** ZainCash's live server address (given at the contract; ZAINCASH_LIVE_URL on the cloud
  function), and Qi Card's test logins (Qi or the bank gives them per business; its documentation is public at
  developers-gate.qi.iq, but no test logins are, so nothing for Qi Card can be proven to work before then).
- **What it changes:** new database functions and their attack tests, the payment-gateway cloud function, the
  customer app's Bill tab and History, the shop PC's fetch, the bill's payment rows.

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

## Before launch: the live apps run on the development database (owner, 2026-11-29)

- **Where it stands:** `restaurant.fasolya.com`, `go.fasolya.com` and `fasolya.com` are live on Vercel and built from
  every push to `main`, and all of them use the development Supabase project (CLAUDE.md section 2, Deploying on Vercel).
- **Example of what goes wrong if forgotten:** a real restaurant signs up on `restaurant.fasolya.com` after launch;
  its business, bills and payments land in the development database, which the tests drop and rebuild.
- **Fix, at launch:** create the production Supabase project from the migrations (SCHEMA DEPLOYMENT RULE), put its
  address and keys in each Vercel project's Production environment (the staff app also its push key, with the
  push-sender's secrets on that project), and turn the push-to-`main` builds into the release workflow (Releases and
  updates), so a screen never goes live before the database it calls, and set the variable `FASOLYA_PROD_PROJECT_REF`
  so the release uploads the cloud functions there too. The secret `SUPABASE_ACCESS_TOKEN` was made for the development
  project only (Supabase cannot widen a token later), so make a new one with Edge Functions "Read and write" on both
  projects and replace it. Point the nightly backup at production (`.github/workflows/backup.yml`: the "backup"
  environment's `BACKUP_DB_URL` to production's database, `BACKUP_NAME` to `production`). Before connecting production,
  move daily work to a `dev` branch (owner, 2026-12-12: until then everything goes to `main`): make the branch, point
  `dev-database.yml` at pushes to `dev`, run `check.yml` on `dev` and on pull requests into `main`, and protect `main` so it
  changes only through a pull request whose checks passed; Vercel then gives `dev` its own preview and `main` is production.
  Why: once production is live, a push straight to `main` would go to real restaurants untested. Then remove this entry.

## The nightly backup needs its R2 bucket and keys (owner, 2026-12-12)

- **Where it stands:** `.github/workflows/backup.yml` copies the database every night at 03:17 Iraq time with pg_dump,
  encrypts it with a passphrase and sends it to Cloudflare R2. Nothing is set up outside the repo yet: R2 is not turned on
  for the Cloudflare account (it asks for a payment method; the first 10 GB a month are free), so there is no bucket.
- **Example of what goes wrong if forgotten:** the job fails every night, and after launch a mistake found after Supabase's
  7 days of copies has no clean copy anywhere.
- **Fix:** turn on R2 in the Cloudflare dashboard; make the bucket `fasolya-backups` with a lifecycle rule deleting objects
  after 30 days; make an R2 API token with "Object Read & Write" on that bucket only. In GitHub, make the environment
  `backup` with the secrets `BACKUP_DB_URL` (the development database now), `BACKUP_PASSPHRASE` (a long random phrase,
  kept by the owner outside GitHub too: without it no copy can be opened), `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, and
  the variables `R2_ACCOUNT_ID`, `R2_BUCKET` (`fasolya-backups`), `BACKUP_NAME` (`dev`). Run the workflow by hand once and
  try a restore. Then remove this entry.

## Syriac singular counts

- **What goes wrong:** most Syriac counted texts write the plural noun for every number (PLURAL RULE,
  docs/shared/ui/i18n.md), so a list with one row reads "1 ܡܫܕܪܢ̈ܐ" ("1 suppliers"). Arabic and English take the right form.
- **Example:** an owner using the app in Syriac with one supplier sees the Suppliers count with a plural noun.
- **Proposed fix:** a Syriac speaker writes the singular of each counted noun; each is one `<key>.one` line in the page's
  `syr.json` (the history, staff legend and "can log in" texts already have theirs). Not guessed: the singular is not always
  the plural without its dots (ܕܘܟ̈ܝܬܐ, ܕܘܟܬܐ).
- **What it changes:** only Syriac translation files.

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

## Face ID sign-in needs three settings on each Supabase project (PASSKEY SIGN-UP RULE, 2026-12-12)

- **Where it stands:** the customer app's Face ID button (one tap: signs in or makes the account), the `customer-signup`
  function and the add-email window are built; the development project has Passkeys on since 2026-12-12 (go.fasolya.com,
  tried by the owner on a phone); the email template and "Secure email change" there are not checked yet, and production
  gets all three at launch.
- **Example of what goes wrong if forgotten:** launch day on a new production project without them; Sara taps "Use Face ID
  or fingerprint", the function makes her login, her iPhone cannot save the passkey, the login is removed again, and she
  is told to use her email. Without the template, Lana's "Add email" sends Supabase's default link email instead of a 6-digit code.
- **Fix, on each project (development now, production at launch), in the Supabase dashboard:** Authentication > Passkeys
  on, display name `Fasolya`, Relying Party ID `go.fasolya.com`, origin `https://go.fasolya.com`; the "Change Email
  Address" template from `cloud/email-templates/email-change-code.html`; "Secure email change" off
  (cloud/email-templates/README.md says why). Then run `FASOLYA_PASSKEY_TEST=1 node --test
  shared/services/supabase/passkey.int.test.ts` against that project (on development it passed on 2026-12-12, passkey half included).
  Passkeys work only on go.fasolya.com, never on `localhost` (a passkey belongs to one address); the test uses a software
  passkey for that address. Then remove this entry.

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
