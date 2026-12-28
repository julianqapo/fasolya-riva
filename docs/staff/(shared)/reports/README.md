# Reports (`apps/staff/app/(shared)/reports/`)

What it is for: how the business is doing: the sales of a period, the money now per currency, and each month's end.
Every business type uses it. Reads only: nothing here changes data, so it has no windows.

- Who sees it: staff with `view_reports` (the read policies give the others nothing).
- Data: `shared/services/reports.ts` (`load`, `months`): sales through report_period_sales (closed bills that had
  something on them: how many, the total and the discounts, counted in the database; never profit: COST READ RULE),
  `business_summary`, `business_supplier_summary` and `business_customer` (how many are owed),
  `currency`; the month-ends through list_month_ends (sorted, counted and paged by the database, TABLE READ RULE).

## What staff see
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Top bar:** Today, 7 days, This month (from the 1st) and This year (`reports.period.ts`, tested).
- **Four cards**, each a small white card with its icon, title, one big number and its lines: **Sales** (after discounts;
  bills, discounts; only bills that had something on them count: an empty bill opened by mistake is not a sale; a bill counts when it was paid, not opened; a refund or items brought back later count on their own day, as a
  minus, never on the day the bill closed: REFUND DAY RULE. Example: 30,000 closed Monday, 10,000 back Wednesday: Monday
  30,000, Wednesday −10,000);
  **Cash on hand** (the base currency's drawer; staff tips to hand out; each other currency's drawer); **You owe suppliers** (how
  many suppliers); **Customers owe you** (how many customers).
- **At each month's end:** the shared Table (Month, Cash, Owed to suppliers, Tips, Customers owe), newest first with its
  arrow from the first load, sorted by the heading tapped, 50 at a time; a month in another currency names it under the
  month. Why a table: the screen used to read the last 48 snapshots only.

## Each device
Large screen and tablet: the four cards in one row over the month-end table. Phone: the cards two by two, the month-ends as
one list with its sort picker, scrolling inside itself. Measured with no page scroll at 390×844, 820×1180, 1180×820 and
1366×768.

## Known limits
Each period starts at midnight in the business's own time zone (`shared/services/zone.ts`), wherever the device is.
How many customers owe is counted from the customer list, which a login with view_reports alone may not read: it then
shows 0 (shortcut comment in the code) until a count function gives it.

**2026-12-01:** on the phone the month list keeps at least 180px under the cards; on a phone too short for both, the body
scrolls inside itself. Why: on a 360×600 phone the list got 0px and vanished under the cards (STRICT SCREEN RULES 22).
