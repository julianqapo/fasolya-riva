# History (`apps/customer/app/orders/history/`, go.fasolya.com/orders/history)

**For:** every closed bill the customer was on, what they had and what they owe (owner, 2026-11-27; one list, filters and QR
code 2026-12-13). Example: Lana wants the grill she had at Adam Grill last week; History shows that bill with Order again.
**Who:** a signed-in customer.

- **Phone:** All / Unpaid / Paid and Days as chips, then every bill as one list, newest first; a bill opens full screen.
- **Tablet / desktop:** the same list, the chosen bill beside it.

Reads `list_my_visits` (0147, filters 0312): closed bills only, 20 a page, newest first. (Replaced 2026-12-13: grouped by
place, each place a card on large screens. Why: the owner asked for one list, newest first, like the staff page.)

- **All / Unpaid / Paid:** Unpaid is a bill with a debt put on THIS customer still owed; a debt on someone else who shared the
  table never makes it unpaid for them (owner, 2026-12-13). Example: Sara and Lana share table 5 and the 60,000 goes on Sara;
  Sara's Unpaid shows that dinner, Lana's does not. A row the customer still owes on says "You owe 60,000 IQD" under its total.
- **Days** (a window): the first and last day the bill closed, in that place's time zone; either may stay empty.
- **A bill:** each dish and price, the total, and only the customer's own debt (what was put on them, still owed or paid off),
  never another guest's (owner's choice: "dishes, total, own debt").
- **QR code** (a window): a code staff scan on Reservation History to see only this bill (shared/services/bill-qr.ts:
  `fasolya:bill:<slug>:<number>`; the slug, since bill numbers repeat across places). Why: the customer comes back about a
  dinner and the cashier finds it at once.
- **Order again** opens the place's menu.

**More (owner, 2026-12-07):** the first 20 bills load with the page, More adds the next 20. One load at a time
(`oneAtATime`): a second tap while it runs does nothing, and More shows it is loading. Each bill is added once, known by
its place and its number (`addPage`). If the next 20 cannot load, a line under the list says why, with Try again, in
place of More. A filter switched empties the list to its placeholders until its own rows come, and only the newest request
may answer (ONE RECORD, ITS OWN ANSWER). Why: two quick taps loaded the same 20 twice (Riva showed 8 visits for 4 dinners),
and a slow Paid must never fill Unpaid's list. Tested in `history.test.ts`; the filters in sql_test/attack/101_my_history.sql.
