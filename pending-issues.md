# Pending issues

Problems we found and decided to fix later. Each one says what goes wrong, a real example, the
proposed fix and what it would change. When an issue is fixed, remove it from this file in the
same change that writes the fix into the design notes.

Other open issues kept in the design notes themselves: RETRY DUPLICATE ("Try again" after a slow
reply can save the same action twice).

---

## 1. A debt written by hand into the local database reaches the customer

Added 2026-11-21. Status: left for later by the owner.

**Problem.** The DEBT FROM JOIN RULE allows a debt on an app customer only on a bill they joined
by its QR code. In hybrid mode that check is done by the local server program before it runs
`close_bill`, because the local database has no join list (join_table exists only on the cloud).
Someone who opens the local PC's database directly, with the powerful database password, can
write a debt row by hand and skip the check. That row goes through the normal queue trigger and
syncs to the cloud, and the cloud saves synced rows as they are, without checking.

It cannot be stopped on the PC: whoever can write tables by hand there can also pretend to be the
server program, switch off the queue trigger, or write straight into `sync_queue`.

**Example.** At night someone opens Riva's PC database and puts Ali's 50,000 bill on Sara's
account. When the internet is back, the debt syncs, and Sara's app shows that she owes Riva's
restaurant 50,000 for a bill she never sat at.

**Proposed fix (on the cloud, which the PC cannot control):**
1. Customers see their debts only through one cloud function, `list_my_debts()`. It shows only
   debts on bills that customer joined (join_table), takes the customer from the login, and
   customers get no direct read on the debt rows.
2. Join rows are kept forever (never deleted), so the proof never disappears. Already true
   today; write it down as a rule.
3. When a synced debt is on an app customer who never joined that bill, the cloud still saves it
   (so the business's sync never stops) and writes a critical alert naming the business, the
   bill and the customer.
4. One index on join_table (id_business, id_reservation, id_customer), so the check is fast.

**What it changes.**
- Sync: nothing is refused, so nothing gets stuck; the daily comparison still matches.
- Mode switches, nightly recount, drawer and debt totals: no change. A forged debt still shows
  in the business's own books, never to the customer.
- Side effect: debts someone took before using the app (by name and phone) are not shown in
  their app after their account is linked, because they never joined those bills. The business
  still has them.
- It also covers a debt put on a no-app customer who is linked to an app account later.

**Why it matters.** Customers will see their debts in the app, so a forged debt would reach a
real person.
