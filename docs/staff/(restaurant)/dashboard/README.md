# Dashboard (`apps/staff/app/(restaurant)/dashboard/`)

What it is for: today at a glance, as cards; each card opens the page behind it. The restaurant's home page: it opens
after login and on `/` (owner's decision, 2026-11-27), and it is first in the menu.

- Who sees it: everyone; each card shows only what the login may read. A card the database refuses says why (for
  example "no permission") and never stops the other cards.
- Data: no service of its own: it reuses `reports.load(today)` (sales, drawer, debts), `bills.floor` and `bills.kitchen`,
  `onlineOrders.listWaiting`, `inventory.load`, `logs.list(today)`. Tables, kitchen and app orders stay live (Realtime);
  Refresh reloads every card.

## The cards
Sales today (bills, average) → Reports; Tables (busy of open, takeaway open, still to pay) → Floor; Kitchen (dishes
waiting, the oldest's minutes) → Kitchen; App orders waiting (orange when any) → Online orders; Cash in the drawer (and the
tips in it) → Expenses; Customers owe you → Customers; You owe suppliers → Suppliers; Run out of stock (orange when any,
the first names) → Inventory; Changes today (and the last one's time) → Activity log.

## Each device
Four cards to a row on a large screen, two or three on a tablet, two on a phone; the cards scroll inside their part. Each
card sizes its number to its own width, on one line, and keeps its title's words whole (the arrow steps aside on a
narrow card).

## Known limit
"Today" starts at midnight in the device's time zone; it moves to the business's when the session carries it.
