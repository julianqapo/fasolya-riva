# Pending issues

Problems we found and decided to fix later. Each one says what goes wrong, a real example, the
proposed fix and what it would change. When an issue is fixed, remove it from this file in the
same change that writes the fix into `sql/` (or into the design notes, for what a program does).

Other open issues kept in `sql/` or the design notes themselves: none.

---

## Subscription price is a placeholder

- **What goes wrong:** the plan 'regular' was created by 0114 at 25,000 IQD a month, a number chosen only so the
  tables could be built. If it reaches production unchanged, businesses pay that price, not the owner's.
- **Example:** the owner means to charge 50,000 IQD; the first owners pay 25,000 and each receipt keeps that price.
- **Proposed fix:** the owner gives the real monthly fee (and confirms IQD); a new migration sets
  `subscription_plan.fee` before the first business pays. Also check that the chosen payment provider can charge in
  IQD (not confirmed for Stripe); if not, the plan's currency becomes USD in the same migration.
- **What it changes:** one migration (one row); nothing else, since every payment reads the price from that row.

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
