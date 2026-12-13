# Reservation History (`apps/staff/app/(shared)/history/`)

What it is for: looking back at every closed bill of the business (owner, 2026-12-13; closed only, 0311: "that is why it is
called history"; an open bill is on the Floor): when, which table, who joined, every dish,
how it was paid and what is still owed. It changes nothing; a closed bill is fixed on Corrections. Restaurant first (in its menu,
after Corrections); other types when they are built.

- Who sees it: the owner, and staff with `view_reports` (list_bill_history and list_bill_guests refuse others); a login without
  it sees the page's line "Your login can't: …" (`needs` in history.help.ts, `usePageAllowed`). Why: it shows all the money.
  The names of customers with a debt show only for a login that may read them (owner, `take_payment`, `manage_customers`,
  `corrections`: DEBT CUSTOMER READ RULE). Example: a manager with only `view_reports` sees the bill and its debt, without the name.
- Data: `shared/services/history.ts` (`page`: list_bill_history; `guests`: list_bill_guests), `shared/services/bill-qr.ts` (the
  text in a customer's QR code), `shared/ui/camera.ts` and the `jsqr` library for Scan, `bills.bill` for the bill's items
  and money rows (`useRecord`, ONE RECORD, ITS OWN ANSWER), `customers.currencies` for the base currency, `menu.load` for the
  dishes in Filters.

## What staff see and do
- **Top bar:** All / Unpaid / Paid. Unpaid: a debt still owed on it. Example: table 4 left 20,000 on Ahmed's debt; it stays
  under Unpaid until Ahmed pays it. On a large screen the **Name** search, **Scan** and **Filters** sit beside it; on a tablet and
  a phone above the list.
- **Scan** (a window with the camera): reads the QR code a customer shows on a bill in their app's History (owner, 2026-12-13),
  then lists only that bill (list_bill_history p_id_reservation), every other filter off, with the line "Only bill #6,349" and
  Show all. A code of another place says so; a code that is not a bill's says what to ask the customer. Read with jsQR (owner's
  choice: Safari on iPad has no built-in QR reader). Why: the customer comes back about a dinner, and the cashier finds it in
  one scan instead of searching dates. The camera needs https, so it is off on the emergency page (it says so).
- **Name:** finds a guest who joined with the app (by nickname, asked of the cloud) or a customer with a debt on the bill.
- **Filters** (a window): the first and last day, the final total from and to (base currency, after discounts), and a dish
  (removed dishes are not in the list). Show filters the list; Clear empties the window. The button says how many are on.
- **The bills:** the shared Table (Date, Where, Who joined, Total with Paid / Owes under it), newest first, sorted by any
  heading, 50 at a time, "50 of 312" under it (TABLE READ RULE). Tablet and phone: one list with its sort.
- **The bill picked** (the detail column; on the phone its own screen with Back): when it was opened and closed, the table, who
  joined with the app, then three groups, each in its own colour (owner, 2026-12-13): **Items** in orange (and the discount and
  total), **Payments** in green (payments, change, money back, tips) and **Debts** in raspberry (debts, what came off them, debts
  paid later, write-offs). Each group's title has its coloured icon, each row a coloured strip at its start, each amount its
  colour; what lowers a group (change, money back, off the debt) has a minus. Cancelled rows are faded. Then Paid or what is still
  owed. Why: in one list of one colour a debt looked like a payment. Example: bill 6,349 has a 10,000 cash payment and 12,000 on
  Omar's debt; green and raspberry tell them apart at a glance.
- **No internet on a hybrid shop PC:** who joined with the app is only on the cloud, so the page shows the bills without it and
  one line: "Needs an internet connection to show who joined with the app" (owner, 2026-12-13, choice B).

## Layouts
- Desktop: the table beside the detail column (340px), the legend under the table.
- Tablet: the list beside the detail column; the search, Scan and Filters above the list.
- Phone: the list; a tap slides the bill in as its own screen with Back; Filters and Scan as sheets.
