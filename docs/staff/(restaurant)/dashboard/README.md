# Dashboard (`apps/staff/app/(restaurant)/dashboard/`)

What it is for: today at a glance, as cards; each card opens the page behind it. The restaurant's home page: it opens
after login and on `/` (owner's decision, 2026-11-27), and it is first in the menu.

- Who sees it: everyone; each card shows only what the login may read. A card the database refuses says why (for
  example "no permission") and never stops the other cards.
- Data: no service of its own: it reuses `reports.load(today)` (sales), `bills.floor` and `bills.kitchen`,
  `onlineOrders.listWaiting`, `logs.list(today, 4)`. The floor, kitchen and online orders stay live
  (Realtime); sales and the latest changes reload by themselves every minute. Why no Refresh button: the design
  has none, and a number that updates itself is never stale by forgetting to tap.

## The cards (as designed in `parked/apple-design/studio.html`, owner 2026-11-27)
Each card: a small grey title with its icon and a › at its end, one big number, two lines (a label and its value); tapped,
it opens its page. Why the ›: nothing showed the cards could be tapped (owner, 2026-12-07).
- Sales today: the total (a refund made today on an older bill counts today, as a minus: REFUND DAY RULE); Bills,
  Discounts → Reports. Twice as wide as the others, its total the page's one large figure
  (owner, 2026-12-07, unslop pass). Why: equal cards said every number matters as much; today's sales is the one
  the owner opens the page for.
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
The cash in the drawer and what customers and suppliers owe are on Reports. (Replaced: nine cards, with those three.)
What is out or low is on Inventory, not here (owner, 2026-12-15: "we don't need that card, it should be somewhere else").
Why: the Stock card read every product and every batch each minute for three numbers, and past 1,000 batches with stock it
only showed an error. Example: a shop with 1,200 live batches (product_finish.item_left above 0) saw no number at all.

## Each device
The four cards with no empty place (owner, 2026-12-06): one row on a large screen (Sales over two of five columns), Sales
beside Floor over Kitchen beside Online orders on a tablet, Sales across the width, Floor beside Kitchen and Online orders across the width on a phone (2026-12-15); the latest changes always across the width, under them. Why: a card alone on its
row left empty places beside it, and half the screen was empty. The big number stays on one line.

## Known limit
"Today" starts at midnight in the business's own time zone (`shared/services/zone.ts`), wherever the device is. Why: an owner abroad must see their restaurant's day, not the day where they are.

**2026-12-01:** "Oldest" waits read in minutes, hours, then days (shared `elapsed()`), the same as the Kitchen and Floor.
