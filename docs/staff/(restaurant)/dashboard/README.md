# Dashboard (`apps/staff/app/(restaurant)/dashboard/`)

What it is for: today at a glance, as cards; each card opens the page behind it. The restaurant's home page: it opens
after login and on `/` (owner's decision, 2026-11-27), and it is first in the menu.

- Who sees it: everyone; each card shows only what the login may read. A card the database refuses says why (for
  example "no permission") and never stops the other cards.
- Data: no service of its own: it reuses `reports.load(today)` (sales), `bills.floor` and `bills.kitchen`,
  `onlineOrders.listWaiting`, `inventory.load`, `logs.list(today, 4)`. The floor, kitchen and online orders stay live
  (Realtime); sales, stock and the latest changes reload by themselves every minute. Why no Refresh button: the design
  has none, and a number that updates itself is never stale by forgetting to tap.

## The cards (as designed in `parked/apple-design/studio.html`, owner 2026-11-27)
Each card: a small grey title with its icon, one big number, two lines (a label and its value).
- Sales today: the total; Bills, Discounts → Reports.
- Floor: "3 of 16" tables open; Tables open, Wants bill → Floor.
- Kitchen: "10 dishes" waiting; Tickets, Oldest (minutes) → Kitchen.
- Online orders: "3 waiting"; Oldest (minutes), Expire after 30 min → Online orders.
- Stock: "1 out"; Low, Products → Inventory.
- Latest changes, across the width: the four newest today, who, what they did and to which number, and the time →
  Change history.
The cash in the drawer and what customers and suppliers owe are on Reports. (Replaced: nine cards, with those three.)

## Each device
As many 220px cards to a row as fit (five on a large screen, three on a tablet held sideways), two on a phone; the latest
changes always across the width. The big number stays on one line.

## Known limit
"Today" starts at midnight in the business's own time zone (`shared/services/zone.ts`), wherever the device is. Why: an owner abroad must see their restaurant's day, not the day where they are.

**2026-12-01:** "Oldest" waits read in minutes, hours, then days (shared `elapsed()`), the same as the Kitchen and Floor.
