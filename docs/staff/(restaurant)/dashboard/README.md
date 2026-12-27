# Dashboard (`apps/staff/app/(restaurant)/dashboard/`)

What it is for: today at a glance, as cards; each card opens the page behind it. The restaurant's home page: it opens
after login and on `/` (owner's decision, 2026-11-27), and it is first in the menu.

- Who sees it: everyone; each card shows only what the login may read. A card the database refuses says why (for
  example "no permission") and never stops the other cards.
- Data: no service of its own: it reuses `reports.load(today)` (sales), `reports.owed` (both money cards, one read), `bills.floor` and `bills.kitchen`,
  `onlineOrders.listWaiting`, `logs.list(today, 20)`. The floor, kitchen and online orders stay live
  (Realtime); sales, what is owed and the latest changes reload by themselves every minute. Why no Refresh button: the design
  has none, and a number that updates itself is never stale by forgetting to tap.

## The cards (as designed in `parked/apple-design/studio.html`, owner 2026-11-27)
Each card: a small grey title with its icon and a › at its end, one big number, two lines (a label and its value); tapped,
it opens its page. Why the ›: nothing showed the cards could be tapped (owner, 2026-12-07).
- Sales today: the total (a refund made today on an older bill counts today, as a minus: REFUND DAY RULE); Bills,
  Discounts → Reports. Its total is the page's one large figure
  (owner, 2026-12-07, unslop pass). Why: equal cards said every number matters as much; today's sales is the one
  the owner opens the page for.
- You owe suppliers (owner, 2026-12-15): what is owed over all their invoices, the same total as under the Suppliers table;
  Overdue in red (what the invoices past their due day still owe) and Late invoices → Suppliers. Why: payments were
  forgotten. Example: an invoice of 400,000 IQD due yesterday (invoice.due_date) shows as Overdue today; one with no due
  day is owed, never late. A supplier who owes the business counts 0, never taken off what is owed to the others (0358).
  Why: the total could be less than Overdue. Example: Fresh Farms business_supplier_summary.total_due_base 100,000 and
  Baghdad Drinks -30,000 (paid twice) showed 70,000 owed and 100,000 overdue, and the owner paid Fresh Farms only 70,000.
- Customers owe you (owner, 2026-12-15): what every customer still owes, Unpaid bills (closed on debt, something still owed)
  and how many customers → Customers.
  Each of the two is refused alone for a login that may not see it (read_owed, 0354), as its own page would be.
- Floor: "3 of 16 open" (the word says what is counted, as "2 dishes" and "3 waiting" do: a bare "1 of 1" told a waiter nothing; 2026-12-11); Tables open, Wants bill → Floor. Both lines count tables only (owner, 2026-12-06): counting
  takeaways too showed "Wants bill 8" beside "Tables open 1".
- Kitchen: "10 dishes" waiting; Tickets, Oldest (minutes) → Kitchen.
- Online orders: "3 waiting"; Oldest (minutes), Expire after 30 min → Online orders.
- Latest changes, under the cards: the twenty newest today, in Change history's own words, then what the change was about:
  the name it holds ("Added a product: Water bottle"), or for a change the fields that have words of their own
  ("Changed a product price: Price"), else nothing (shared log-words `changeAbout`), and the time → Change history. Never the
  row's #id: a number the owner cannot use at a glance (owner, 2026-12-07; replaced: "Changed a bill #1000"). It takes the
  rest of the height and its lines scroll inside it (owner, 2026-12-06). Who made it sits in a column of its own, only on
  the first of their changes in a row, and a closed bill reads "Closed a bill: Payment" (shared log-words `closesBill`)
  (owner, 2026-12-07, unslop pass). Why: "riva ·" on every line hid what changed, and "Changed a bill: Closed by, Closed"
  named two fields instead of what happened.
The cash in the drawer is on Reports.
What is out or low is on Inventory, not here (owner, 2026-12-15: "we don't need that card, it should be somewhere else").
Why: the Stock card read every product and every batch each minute for three numbers, and past 1,000 batches with stock it
only showed an error. Example: a shop with 1,200 live batches (product_finish.item_left above 0) saw no number at all.

## Each device
The six cards with no empty place (owner, 2026-12-06), three to a row on a large screen and a tablet: the money (Sales, You
owe suppliers, Customers owe you) above the work (Floor, Kitchen, Online orders); on a phone Sales and Online orders across the
width, the others two by two (2026-12-15); the latest changes always across the width, under them. Why: a card alone on its
row left empty places beside it, and half the screen was empty. The big number stays on one line.

## Known limit
"Today" starts at midnight in the business's own time zone (`shared/services/zone.ts`), wherever the device is. Why: an owner abroad must see their restaurant's day, not the day where they are.

**2026-12-01:** "Oldest" waits read in minutes, hours, then days (shared `elapsed()`), the same as the Kitchen and Floor.
