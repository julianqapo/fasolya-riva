# Pending issues

Problems we found and decided to fix later. Each one says what goes wrong, a real example, the
proposed fix and what it would change. When an issue is fixed, remove it from this file in the
same change that writes the fix into `sql/` (or into the design notes, for what a program does).

Other open issues kept in `sql/` or the design notes themselves: none.

---

## Refunded subscription payment

- **What goes wrong:** `business_subscription` rows are append-only, and nothing can end a month early. If the
  payment provider refunds or reverses a payment (a chargeback), the business keeps the month it no longer paid for.
- **Example:** Adam pays on 3 March, his bank reverses the card payment on 5 March; his café keeps using the cloud
  until 3 April for free.
- **Proposed fix:** a cloud function called only by the billing Edge Function (fasolya_billing) on the provider's
  "refunded" message, that adds a reversal row for that payment (the receipts stay append-only); the paid time then
  ends that month early, and later months move back. To settle first: whether a partial refund ends the month,
  and what happens to a month already half used.
- **What it changes:** business_subscription (a reversal column or a second table), the period trigger and the
  subscribed_until copy, one function, its attack tests.

## Iraqi cards declined by Stripe

- **What goes wrong:** the subscription is paid only through Stripe, on the owner's account in Canada (SUBSCRIPTION
  RULE). Many cards issued in Iraq are declined for foreign online payments, or cannot pay online at all, so a business
  in Iraq may have no way to pay.
- **Example:** Riva's restaurant in Erbil reaches the end of its free month and taps "Pay" with a Qi Card; Stripe
  declines it. Her cloud stops taking online orders and new bills, and nothing offers her another way to pay.
- **Proposed fix:** a second way to pay, e.g. a local payment service, or a payment the owner of Fasolya records after a
  bank transfer. Each goes through record_subscription_payment like Stripe, with its own payment reference, so one
  payment still adds exactly one month. To settle first: which local service, and who may record a manual payment.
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

## How updates reach each piece of the app (owner: later, 2026-11-25)

- **What goes wrong:** nothing says where updates come from. Only the shop PC program (local server, the staff
  app files it serves, the migrations) is installed from a file and can download a release; the installed staff
  and customer apps (PWAs) load from their address and update through the browser, never from a downloaded file.
  Nothing tells a tablet that its server was updated.
- **Example:** Riva's shop PC updates to 1.8 overnight; Sara's tablet still has 1.7's screens open from
  yesterday, taps "Send" for table 5, and gets an error it does not understand while the customer waits.
- **Owner's plan (2026-11-25):** a GitHub Actions workflow builds and publishes each release; every release is
  kept in Supabase Storage; when the shop PC updates, it deletes its old version and installs the new one.
- **Proposed fix (to settle with that plan):** the shop PC checks Storage for a new release and downloads it in
  the background; the staff app files are part of that release, so tablets always match their own server; every
  installed app checks for a new version when it opens and every 30 minutes and shows "New version ready" with
  Refresh, never refreshing by itself (no lost typing); a tablet too old for its server shows only "Update
  needed" with Refresh. To settle first: if the PC deletes its old version, going back to it needs internet to
  download it again from Storage.
- **What it changes:** CLAUDE.md section 2 (Installation and pairing) and section 6 (the two PWA parts), the
  local server and the shared app shell. No database change.
- **Also to settle with it (owner skipped for now, 2026-11-25):**
  - Going back to an old release changes only the program and screens, never the database: a bug in a
    database function (e.g. close_bill in 1.9) stays after going back to 1.8 and is fixed by a new migration.
    Going back is safe only if a release never removes or renames a function input the previous release sends
    (e.g. 1.9 renames send_order's p_note; a shop back on 1.8 can no longer send any order).
  - When an update installs: restarting the shop PC during service stops printing and every tablet.
  - Making sure a downloaded update is really ours: the shop PC runs it with full power over the shop's
    database, so a changed file in Storage would reach every shop. Each release needs a signature the
    shop PC checks, plus Windows and Apple code signing.
  - The installer itself: a normal installer per system (no Electron), and how PostgreSQL's own major
    version is upgraded.

## Syriac city names

- **What goes wrong:** the city list (CITY LIST RULE, 0116) comes from GeoNames, which has a Syriac name for only one
  town (Zakho). Every other town shows its English name to a user who chose Syriac.
- **Example:** a customer using the app in Syriac picks her delivery city and sees "Ankawa" in Latin letters instead of
  its Syriac name.
- **Proposed fix:** a Syriac speaker writes the Syriac names of the Iraqi towns that need them (Ankawa, Qaraqosh,
  Bartella, Alqosh, Tel Keppe, Duhok, Erbil, Mosul, Baghdad, …); one migration fills city.name_syr for those rows.
  Al Qūsh (Alqosh) is not on the list yet, because GeoNames gives it no population: the same migration adds it.
- **What it changes:** one migration on the city table (cloud), its line in sql/INDEX.md. No function changes.
