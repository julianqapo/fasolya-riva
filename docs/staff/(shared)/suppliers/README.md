# Suppliers (`apps/staff/app/(shared)/suppliers/`)

What it is for: who the business buys from and what is owed to each. A tap opens the supplier's own page
([supplier/](supplier/README.md)) with their invoices. Every business type uses it.

- Who sees it: staff with `receive_stock`, `pay_suppliers`, `cancel_supplier_payment` or `view_reports`; the database checks
  each action (NO_PERMISSION).
- Data: `shared/services/suppliers.ts` (`page`, `addSupplier`): reads list_suppliers; writes only through create_supplier.

## What staff see and do
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **The top bar:** the search (name or email) and + Supplier at its end, beside the `?`. The search is sent to the database
  300 ms after typing stops (list_suppliers' p_search), so it finds a supplier past the 50 loaded (owner, 2026-12-14).
  Why the database: searching only the rows loaded would miss "Zain Dairy" sorted on row 80.
- **The table (large screen):** the shared Table (STRICT SCREEN RULES 18): Supplier, Email, Invoices, You owe; tapping a
  heading sorts every supplier by it, with its arrow; 50 at a time; "4 of 4 suppliers · You owe: X" under it. The database
  sorts, searches, counts and pages them (list_suppliers, TABLE READ RULE). Every staff member sees the names and emails;
  Invoices, You owe and the total show, and sort, only for the money permissions (FINANCE READ RULE).
  A supplier who owes the business (paid in advance or twice) shows "—" and counts 0 in the total, never taken off what is owed
  to the others; within one supplier the money nets (0358). Why: the total was too low. Example: Fresh Farms
  business_supplier_summary.total_due_base 100,000 and Baghdad Drinks -30,000 said "You owe: 70,000" while 100,000 was due.
- **A tap on a supplier** opens their page at `/suppliers/supplier/?id=12` (the id in the query: the staff app is plain
  files, CLAUDE.md section 2). Why a page and not a column (owner, 2026-12-14): a supplier's invoices, each with its
  products and money, need the whole screen.
- **Add supplier** opens the supplier window (name, email; `suppliers.windows.tsx`, the same window the supplier's page uses
  to change or remove them, STRICT SCREEN RULES 28). Once saved, the new supplier's page opens. The add carries a request
  key, so a double tap or "Try again" saves it once (REQUEST KEY RULE).
- After a save whose answer is not known (no connection, no answer in time), its window's fields lock (FREEZE RULE, owner,
  2026-12-16; sql/RULES.md): saving again sends the exact same request with the same key; to change anything, staff close the
  window (cancel) and start fresh with a new key. A save the database refused saved nothing, so its fields stay open: staff
  correct what the message names and save again (owner, 2026-12-17). Why: the key does not carry the typed values, so a value
  changed after a lost reply and retried was answered with the first try's result: the screen said "saved" and the change was
  never saved; and locked after a plain refusal, a 14-line invoice with one wrong quantity had to be typed again.
- Nothing found: "No supplier matches." in the middle of the list; no supplier at all: "No suppliers yet. Tap Add supplier."
  (only for a login that may press it).

## Each device
- Large screen: the table across the whole width, the legend under it.
- Tablet: the search and + Supplier in the top bar; the suppliers as one rounded list with its sort and "50 of 80".
- Phone: the search above the list, + Supplier in the action bar at the bottom (owner, 2026-12-06: the page's main action
  under the thumb).

## Answers
NAME_REQUIRED, EMAIL_TAKEN (another supplier has this email), plus the shared ones; anything else UNKNOWN.
