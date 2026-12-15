# Pending issues

Problems we found and decided to fix later. Each one says what goes wrong, a real example, the
proposed fix and what it would change. When an issue is fixed, remove it from this file in the
same change that writes the fix into `sql/` (or into the design notes, for what a program does).

Other open issues kept in `sql/` or the design notes themselves: none.

---

## Sync: the stuck-rows alert can miss rows that never fail (owner, 2026-12-14: later, if it is worth it)

- **How it happens (so nobody has to work it out again):** check_stale_sync_queue (the hourly SYNC_STUCK_ROWS alert) measures
  how long a row has waited from `updated_at` while its `attempts` is 0 (so a row sent again after a cloud restore counts from
  then, not from when it was saved). next_sync_batch also sets `updated_at` each time it picks a row. So a row that is picked
  again and again but never counted as failed (`attempts` stays 0, no fail_sync_row) looks fresh at every check, and the
  alert never comes. That needs all of this, round after round:
  - the cloud saves the batch but marking it sent on the shop PC keeps failing (finish_sync_rows: "saved there, not marked
    here"), or the program restarts in the middle of a batch again and again;
  - it does NOT happen for a batch that times out (it is halved down to one row, and then fail_sync_row counts it), nor for a
    cloud that cannot be reached (get_sync_position fails before next_sync_batch picks anything), nor for a row the cloud
    refuses (fail_sync_row counts it).
- **Example:** the shop PC's disk is full, so every finish_sync_rows fails after the cloud saved the batch; the same 200 rows
  go every round, the cloud skips them as already applied, and nobody is told the queue is not moving.
- **Proposed fix:** a `requeued_at` column on sync_queue, set only by requeue_after_cloud_restore, and check_stale_sync_queue
  measuring from `GREATEST(created_at, requeued_at)` instead of `updated_at`. A migration (local), the check's file and a
  test that picks a row 10 times without failing it.
- **What it changes:** only the alert; nothing is sent differently.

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

## Online payments: what is left after Pay online (owner, 2026-12-13)

- **Where it stands:** the owner saves the business's own ZainCash, FastPay or Qi Card account (0295, 0299), and a seated
  customer pays with Pay full, Pay mine or Custom (0296), choosing the way when the place has more than one: the provider's
  page, then the cloud asks the provider and the bill gets a card payment: a cloud business's at once, a hybrid business's
  from its shop PC within 20 seconds (0300, 0301). A customer whose phone never comes back from the provider's page is
  caught by the payment sweep a minute or two later (0302), once its setup below is done. A try paid after its bill closed
  is listed on Corrections until staff give it back, in cash or in the provider's own app (0303, 0304). One paid while the
  bill was still open goes on it whole, and closing the bill gives back what was paid above the total (close_bill's refund).
  While the business moves between the cloud and its shop PC, no new payment starts, and the move waits for those already
  started (0307).
- **Left, each with its example:**
  - The payment sweep's setup, on the development project now and on production at launch (0302): in the project's Vault
    `payment_sweep_url` (`https://<project>.supabase.co/functions/v1/payment-sweep`) and `payment_sweep_key` (a long random
    word), and the same word as the Edge Functions secret `PAYMENT_SWEEP_KEY`. Until then nothing is asked. Example: Sara
    pays with Qi Card and loses signal on its page; without the setup her payment reaches table 4's bill only if she opens
    the app's link again, and after 15 minutes the bill asks for the money again.
  - Not yet paid through end to end: ZainCash with its test wallet, Qi Card with its sandbox test card (developers-gate.qi.iq:
    user paymentgatewaytest, terminal 237984, card 5213720304238582, OTP 123123), FastPay only with a test store FastPay
    gives the business (no public one). Example: a field FastPay's page answers differently than its documentation shows
    would show only then.
  - The live addresses of ZainCash and Qi Card, given at each contract (ZAINCASH_LIVE_URL, QICARD_LIVE_URL on the cloud function).
  - Left on purpose, low risk (owner, 2026-12-13): on a hybrid business, a payment can go on a bill twice after a very long
    outage. The shop PC knows a payment is already on its bill by its request key (apply_online_payment), and request keys
    are deleted after 2 days (cleanup_request_keys). It needs all three: the internet drops in the second between putting
    the payment on the bill and telling the cloud (mark_online_payments_taken), stays down more than 2 days, and the bill is
    still open. Example: table 4 is never closed; the internet drops just as Sara's 18,000 goes on it and is back on Monday;
    the cloud lists the payment again, and the bill shows 36,000 paid. Fix if it is ever seen: a lasting record on the shop
    PC of each online payment it took. Why it waits: a new table for a case that almost never happens.
  - Found in the review of 2026-12-13, owner: "discuss later" (each a real gap, none fixed yet):
    - "It's on the bill" when it isn't (cloud mode): a try paid after its bill closed stays paid with no bill row (point 10),
      but the phone still says "Paid. It's on the bill." Example: Sara pays 18,000 on ZainCash's page while the cashier
      closes table 4 with her friend's cash; she leaves, and nobody gives her the 18,000. Proposed fix: confirm answers when
      the payment reached no bill, and the app says "Paid, but the bill was already closed. Ask the cashier to give it back."
- **What it changes:** nothing on the screens: the sweep's setup and the end-to-end payments with each provider.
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
  push-sender's and the payment sweep's secrets on that project: cloud/functions/README.md), and turn the push-to-`main` builds into the release workflow (Releases and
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
  tried by the owner on a phone); the email template and "Secure email change" there were set on 2026-12-13, and production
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

## The code emails in Syriac and Kurdish need a reader's check before launch (owner, 2026-12-13)

- **Where it stands:** each code email (login, sign-up, add email) now comes in the person's own language only
  (cloud/email-templates/README.md). The Syriac and Kurdish words were written from the apps' own login and account pages,
  but nobody who reads those languages has read the emails.
- **Example of what goes wrong:** a Kurdish reader gets a sign-up email whose one line reads oddly, and doubts the email is
  really from Fasolya.
- **Fix:** someone who reads Syriac and Kurdish reads the three files in `cloud/email-templates/` and their subjects in the
  README; any change is made there and pasted again. At launch, the production project gets the three templates and their
  subjects too. Then remove this entry.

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

## Sync: last_synced_at on a batch the cloud skipped whole (owner, 2026-12-14: pending, to be judged again)

What: apply_sync_batch sets business_sync.last_synced_at = now() even when it saved no row (every row of the batch was at or
below the cloud's position, so skipped).
How it happens: only when the shop PC sends a batch again after the cloud's answer was lost on the way back; the cloud already
holds those rows and skips them. The PC never sends an empty batch.
Why it may not matter: the PC was in touch and caught up, which is what last_synced_at feeds: the owner's STUCK warning
(get_local_server_status, unsent changes older than 30 minutes with no contact).
Proposed fix, if wanted: update last_synced_at only when v_n > 0 (one condition, in a new cloud migration). Its cost: after a
lost answer the time would not move, so the STUCK warning could show a little more easily while the PC is in fact sending.

## Sync: the UNSENT CHANGES list and a Log row queued twice (owner, 2026-12-14: pending, to be discussed)

What the audit said: on a shop PC that was switched off, the UNSENT CHANGES screen (list_unsent_changes, which reads the
Log rows still waiting in sync_queue) could show one action twice, e.g. "Ali closed table 4's bill", if that Log row waited
in sync_queue twice after the move back to the cloud queued the Log again (sync_barrier_requeue).
What the code shows: it should never happen. sync_barrier_compare runs only while the business is locked and nothing waits
in the queue, and sync_barrier_requeue, right after it, queues each row of the table once; so the first copy was already
sent. A second repair after a restart (the audit's 14) also comes only after the queue drained again.
Already done: 0332 (2026-12-14) makes the list show each Log row once anyway. It was pushed before the check above; it changes
nothing that can be reached and cannot be taken back (migrations are never undone). To decide: keep it as a guard (nothing
to do) or replace it by a new migration with the old query.

## Push: a step dated by a wrong clock, sent after it was set right (owner, 2026-12-14: pending)

What: 0335 judges a synced order step "more than 30 minutes late" on the shop PC's clock as it sends the batch. A step saved
while the clock was wrong and sent after it was set right keeps its wrong time, so the cloud can take it for late and send no
"order ready" push.
How it happens: rare. The PC's clock is behind (a dead motherboard battery, no internet); staff tap Done; before that change is
sent, the clock is set right (Windows does it at a restart). Example: Riva's PC wakes 40 minutes behind with no internet,
Sara's takeaway is marked Done, the internet returns and Windows fixes the clock before the sync: Sara gets no push.
Effect: no data is wrong; the customer still sees "ready" in the app.
Why not fixed now: the cloud cannot tell a wrong old time from a really late change. A fix would date each step with the
corrected time on the PC (clock.ts loginNow) or record the PC's clock difference with each queue row.

---

## Monthly snapshot: an invoice changed before its month's snapshot (owner, 2026-12-15: leave it)

- **How it happens:** make_monthly_snapshots works out the supplier debt of a past month from each invoice's total today
  (`invoice.final_total`), minus what was paid before the month ended. An invoice changed after the month ended but before
  that month's snapshot is saved (the cloud's hourly job: under an hour after midnight; a shop PC that was off: until its
  first job after it starts) gives the month the new total.
- **Example:** on 31 January Riva pays Abu Ali's 100,000 IQD invoice in full (she owes 0). Her shop PC is off until
  2 February; that morning, before the hourly job, she sends 20,000 IQD of the goods back (`invoice.final_total` 80,000).
  January is then saved as owing Abu Ali −20,000, for ever.
- **Effect:** only that month's supplier debt on the monthly report; no money and no current total is wrong.
- **Why not the month-end total:** the database keeps no history of an invoice (correct_batch changes a batch in place,
  delete_unused_batch and remove_discount delete), so the total on the last day cannot be worked out later.
- **Proposed fix if it is ever seen:** a trigger on `invoice` that saves the past months' snapshots before an old invoice's
  `final_total` changes (not during sync or the nightly fix-up). A migration (both), the trigger's file and a test.
