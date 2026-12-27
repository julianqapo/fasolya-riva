# Pending issues

Problems we found and decided to fix later. Each one says what goes wrong, a real example, the
proposed fix and what it would change. When an issue is fixed, remove it from this file in the
same change that writes the fix into `sql/` (or into the design notes, for what a program does).

Other open issues kept in `sql/` or the design notes themselves: none.

---

## Supplier discount: it lowers what the shop owes, never the cost, so profit looks too low (owner, 2026-12-23: later, not critical)

- **What goes wrong:** the Discount on a supplier's invoice (`invoice_discount`) changes only the invoice's `final_total`
  (`fn_invoice_recompute_final_total`). The batches keep the cost before the discount (`product_finish.cost_base`), each sale
  copies that cost into `reservation_order.price_buy`, and Insights' profit is counted from it. It happens on every invoice
  with a Discount, not once.
- **Example:** Riva buys rice for 100,000 with 20% off and pays 80,000, then sells it all for 150,000. Insights shows a
  profit of 50,000; the real one is 70,000.
- **Until it is fixed:** type each line's total after the discount and leave Discount empty (the rice at 80,000): the profit
  is then right. Never both: 80,000 with 20% off again says the shop owes 64,000.
- **Proposed fix (not built or tested):** no new field. Setting, changing or removing the Discount spreads it over that
  invoice's batches by their `total_cost` and saves the lower `cost_base`, then puts it on the lines already sold from them
  (`price_buy`), as `correct_batch` does. `total_cost` stays as printed on the paper. For a fixed amount it is spread again
  whenever a line of the invoice is added, corrected, deleted or returned, since each line's share changes.
- **What it changes:** the profit of past sales from those batches, the stock's value, the cost of waste, the supplier prices
  compared in Insights and in the shopping list, and the invoice's `total_base` (its stock cost, `fn_invoice_apply_stock`).
  What customers owe or paid, and months already saved (`monthly_business_summary_snapshot`), stay as they are. The nightly
  recount does not check `cost_base` itself (`fn_reconcile_truth`), so it needs that check too, and the changed rows must be
  tested through sync.
- **To settle first:** the note in `sql/tables/product_finish.sql` (RULES) says no discount table is needed, because the
  price after the discount is typed; the app has the Discount button all the same. Keep the button and make it lower the
  cost (proposed: one discount often covers many products), or remove it and always type the price after the discount.

---

## Insights, Profit: after a return, the items kept count as sold on the day of the return (owner, 2026-12-23: later)

- **What goes wrong:** `return_items` cancels the whole line and puts the units kept back on the bill as a new line, with a new
  `created_at`. `insight_profit` counts every line that is not cancelled on its `created_at`, so the units kept move from the
  day they were sold to the day of the return. Only the Profit tab is wrong: the money, the stock and the Reports page
  (`report_period_sales`, REFUND DAY RULE) are right.
- **Example:** four burgers at 5,000 (cost 2,000 each) are sold and paid on 13 December; one comes back on 23 December. On the
  23rd, Profit for Today shows 3 burgers sold, sales 15,000 and profit 9,000. It should show 1 burger back: −1, −5,000 and
  −3,000. "This month" is right either way (3 burgers), since both days are in it.
- **Proposed fix (not built or tested):** `insight_profit` counts as Reports does: a line is added on the day it was put on the
  bill (`created_at`) and taken off on the day it was cancelled or returned (`deleted_at`). The four stay on the 13th; the
  23rd gets −4 and +3, which is −1. No new field, and `return_items` stays as it is.
- **Not this way:** giving the new line the old `created_at`. `report_period_sales` finds what changed after a bill closed by
  that date, so its discounts would then be wrong.
- **What it changes:** the Profit tab only. A period can then show an item below 0 (only a return in it), so its view, its
  margin and its sort must be checked with such a row.

---

## Insights, Waste: a dish made in the kitchen and thrown away is never counted (owner, 2026-12-23: later)

- **What goes wrong:** `insight_waste` counts only the 'damaged' and 'write_off' movements of stock batches. A dish made to order
  has no batch (its line carries `id_product_prep`, not `id_product_finish`), so a cancelled line marked wasted leaves no
  movement and never reaches the Waste tab. The same for a dish a customer returns that cannot be sold again. Bought items
  (a broken cola) are counted.
- **Example:** the kitchen makes a grill that costs 6,000, the guest changes his mind, and staff cancel it as wasted. Waste for
  Today shows nothing; it should show 1 grill, 6,000. The owner thinks the kitchen wastes less than it does.
- **Proposed fix (not built or tested):** `insight_waste` also reads the order lines with `is_wasted` and `id_product_prep`, on the
  day they were cancelled (`deleted_at`), at the cost the line kept (`price_buy`), under Damaged. No new field for these.
- **To settle first:** when only some of a line's dishes come back used (2 of 4 grills), `return_items` marks nothing as wasted
  (`is_wasted` is set only when the whole line comes back), so those 2 are saved nowhere as waste. Counting them needs the
  return to save it.
- **What it changes:** the Waste tab only (its rows, its cards and its order). Stock, bills and profit stay as they are.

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
  (or after a debt was already paid) is recorded directly on that reservation as `reservation_transaction.type = 'overpayment'`
  and listed on Corrections (`list_overpaid_bills`) until staff return it on the bill via `refund_overpayment`, in cash, card,
  or transfer (0424–0426; pre-0424 `add_take_money` path removed in 0438–0439). One paid while the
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
    gives the business (no public one). Verify each provider's real status response returns both `currency` (`"IQD"`) and the
    exact billed amount (`bill_amount`/`amount`) that `paidMatches` requires. Example: a field FastPay's page answers
    differently than its documentation shows, or an omitted `currency`, would show only then.
  - The live addresses of ZainCash and Qi Card, given at each contract (ZAINCASH_LIVE_URL, QICARD_LIVE_URL on the cloud function).
- **What it changes:** nothing on the screens: the sweep's setup and the end-to-end payments with each provider.
---

## Iraqi cards declined by Stripe

- **Where it stands:** the Stripe billing Edge Function and self-service "Pay" button are not built yet; manual
  hand-collected months ARE built in the admin app (`apps/admin/` → `admin_add_month` / `admin_reverse_month`, 0380).
- **What goes wrong:** once self-service billing launches with Stripe only, on the owner's account in Canada (SUBSCRIPTION
  RULE), many cards issued in Iraq are declined for foreign online payments, or cannot pay online at all, so a business
  in Iraq may have no self-service way to pay online.
- **Example:** Riva's restaurant in Erbil reaches the end of its free month and taps "Pay" with a Qi Card; Stripe
  declines it. Until an admin records a hand-collected month in `apps/admin/`, her cloud stops taking online orders and new bills.
- **Proposed fix:** build the Stripe billing Edge Function first, and if many Iraqi cards are declined add a second self-service
  local payment gateway alongside the existing manual `admin_add_month` path. Each goes through `record_subscription_payment`
  like Stripe, with its own payment reference, so one payment still adds exactly one month.
- **Why it waits (owner, 2026-11-25):** launch with Stripe (plus manual admin months) and see how many Iraqi cards are
  really declined before integrating a second self-service payment provider.
- **What it changes:** the billing Edge Function (and if needed a second local-provider one), its attack tests, and the SUBSCRIPTION RULE. Saudi and Canadian cards are not affected.

## Photos are not in the nightly backup (owner, 2026-12-22: not now)

- **Where it stands:** `.github/workflows/backup.yml` copies the database only. The photo files (Supabase Storage: `products`, the
  dish photos, and `customer-photos`) have no second copy, except a hybrid business's dish photos, which its shop PC keeps too.
- **Example of what goes wrong:** the `products` files are lost; a restaurant that works on the cloud gets its bills, menu and
  prices back from the backup, but the owner uploads every dish photo again.
- **Fix:** copy both buckets every night to the same R2 bucket, encrypted with the same passphrase, and add them to the restore
  test. It needs a key that may read Storage, in the "backup" environment. Settle first: a deleted customer's photo would stay in
  the copies until they are deleted after 30 days, as their row already does in the database copies.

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

## Security headers: which scripts may run is not limited yet (2026-12-21)

- **Where it stands:** every app sends the security headers (CLAUDE.md section 2, SECURITY HEADERS RULE), but the
  Content-Security-Policy says nothing about scripts, styles or the addresses the app may talk to.
- **Example of what goes wrong:** a library the app uses is taken over and its next version sends every login to
  `evil.example`; a full policy would refuse that address, today the browser allows it.
- **Fix:** a policy that names the allowed scripts and addresses (our own, the Supabase project, Google Analytics on the
  website), first in report-only mode on the development copies, then enforced. Settle before building: every page has scripts
  written into it (the theme's boot script and Next.js's own), so each needs its fingerprint at build time (the staff app, the
  website and the admin app, plain files) or a one-time word per answer (the customer app's server); and both `global-error.tsx`
  build their boot script with `new Function`, which such a policy refuses.
- **What it changes:** the five places of the rule, the builds, both `global-error.tsx`, and `scripts/security-headers.test.ts`.

## The code emails in Syriac and Kurdish need a reader's check before launch (owner, 2026-12-13)

- **Where it stands:** each code email (login, sign-up, add email) now comes in the person's own language only
  (cloud/email-templates/README.md). The Syriac and Kurdish words were written from the apps' own login and account pages,
  but nobody who reads those languages has read the emails.
- **Example of what goes wrong:** a Kurdish reader gets a sign-up email whose one line reads oddly, and doubts the email is
  really from Fasolya.
- **Fix:** someone who reads Syriac and Kurdish reads the three files in `cloud/email-templates/` and their subjects in the
  README; any change is made there and pasted again, on both projects (production has the same templates since launch,
  2026-12-21). Then remove this entry.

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
in sync_queue twice after the move back to the cloud queued the Log again (formerly `sync_barrier_requeue`).
What the code showed: it should never happen. `sync_barrier_compare` ran only while the business was locked and nothing waited
in the queue, and `sync_barrier_requeue`, right after it, queued each row of the table once; so the first copy was already
sent. A second repair after a restart (the audit's 14) also came only after the queue drained again.
Already done: 0332 (2026-12-14) makes the list show each Log row once anyway. It was pushed before the check above; it changes
nothing that can be reached and cannot be taken back (migrations are never undone). To decide: keep it as a guard (nothing
to do) or replace it by a new migration with the old query.
Since 2026-12-19 (owner) the move no longer repairs (and both `sync_barrier_compare` and `sync_barrier_requeue` were dropped in 0441), so nothing queues a Log row
twice; 0332 is only a guard now.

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
