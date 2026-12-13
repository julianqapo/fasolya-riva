# Reservation History (`apps/staff/app/(shared)/history/`)

What it is for: looking back at every bill of the business (owner, 2026-12-13): when, which table, who joined, every dish,
how it was paid and what is still owed. It changes nothing; a closed bill is fixed on Corrections. Restaurant first (in its menu,
after Corrections); other types when they are built.

- Who sees it: the owner, and staff with `view_reports` (list_bill_history and list_bill_guests refuse others); a login without
  it sees the page's line "Your login can't: …" (`needs` in history.help.ts, `usePageAllowed`). Why: it shows all the money.
  The names of customers with a debt show only for a login that may read them (owner, `take_payment`, `manage_customers`,
  `corrections`: DEBT CUSTOMER READ RULE). Example: a manager with only `view_reports` sees the bill and its debt, without the name.
- Data: `shared/services/history.ts` (`page`: list_bill_history; `guests`: list_bill_guests), `bills.bill` for the bill's items
  and money rows (`useRecord`, ONE RECORD, ITS OWN ANSWER), `customers.currencies` for the base currency, `menu.load` for the
  dishes in Filters.

## What staff see and do
- **Top bar:** All / Unpaid / Paid. Unpaid: still open, or closed with a debt still owed on it. Why both: the owner asked to see
  every bill, unpaid included. Example: table 4 left 20,000 on Ahmed's debt; it stays under Unpaid until Ahmed pays it.
  On a large screen the **Name** search and **Filters** sit beside it; on a tablet and a phone above the list.
- **Name:** finds a guest who joined with the app (by nickname, asked of the cloud) or a customer with a debt on the bill.
- **Filters** (a window): the first and last day, the final total from and to (base currency, after discounts), and a dish
  (removed dishes are not in the list). Show filters the list; Clear empties the window. The button says how many are on.
- **The bills:** the shared Table (Date, Where, Who joined, Total with Paid / Open / Owes under it), newest first, sorted by any
  heading, 50 at a time, "50 of 312" under it (TABLE READ RULE). Tablet and phone: one list with its sort.
- **The bill picked** (the detail column; on the phone its own screen with Back): when it was opened and closed, the table, who
  joined with the app, its items and total (and its discount), and every money row (payments, change, debts, debts paid,
  write-offs, money back, tips; cancelled ones faded), then Paid or what is still owed.
- **No internet on a hybrid shop PC:** who joined with the app is only on the cloud, so the page shows the bills without it and
  one line: "Needs an internet connection to show who joined with the app" (owner, 2026-12-13, choice B).

## Layouts
- Desktop: the table beside the detail column (340px), the legend under the table.
- Tablet: the list beside the detail column; the search and Filters above the list.
- Phone: the list; a tap slides the bill in as its own screen with Back; Filters as a sheet.
