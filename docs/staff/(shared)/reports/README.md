# Reports (`apps/staff/app/(shared)/reports/`)

What it is for: how the business is doing: the sales of a period, the money now per currency, and each month's end.
Every business type uses it. Reads only: nothing here changes data, so it has no windows.

- Who sees it: staff with `view_reports` (the read policies give the others nothing).
- Data: `shared/services/reports.ts` (`load`): reads `reservation` (closed bills: totals and final totals, never profit:
  COST READ RULE), `business_summary`, `monthly_business_summary_snapshot`, `currency`.

## What staff see
- **Header band:** Today, 7 days, 30 days and This year (`reports.period.ts`, tested).
- **Sales:** the total (after discounts), bills closed, the average bill, discounts given. Only bills that had something on
  them count: an empty bill opened by mistake and closed at 0 is not a sale (found on the first real-database run).
- **Money now:** per currency, the cash in the drawer, the staff's tips, owed to suppliers, owed by customers.
- **Month ends:** the last month-end snapshots.

## Each device
Large screen and tablet: sales over money now, beside the month-ends. Phone: the three parts one over another, each folding.

## Known limits
The period starts in the device's time zone, and the sales are summed in the browser from at most 5,000 bills
(shortcut comments in the code); both move to a database report function when the session carries the business's time
zone and a period holds more bills.
