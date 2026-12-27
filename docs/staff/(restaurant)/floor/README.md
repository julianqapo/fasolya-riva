# Floor (`apps/staff/app/(restaurant)/floor/`)

What it is for: the restaurant's tables and takeaway orders at a glance; the waiter's starting point, second in the
restaurant's menu (the home page is the Dashboard, `business-types/restaurant.ts`).

- Who sees it: restaurant staff; opening a bill needs `take_orders`, adding or changing a table `manage_places` (the
  database refuses otherwise: NO_PERMISSION).
- Data: `shared/services/bills.ts` (`floor`, `openBill`, `addPlace`, `updatePlace`, `watch`): reads `place`,
  `reservation` (open bills), `currency`; writes through `open_bill`, `create_place`, `update_place`. Live: every change
  of a bill anywhere refreshes the floor (Realtime).

## What staff see and do
As designed in `parked/apple-design/` (owner, 2026-11-27).
- **The top bar:** at its end, beside the `?`, as designed: All, Open and Free as a segmented switch with their counts
  (the chosen one shows only those tables), and Wants bill, the search (a table's number or label, a takeaway's number), then Add table
  and Takeaway as small buttons. On a narrow bar (a 1280 laptop, a tablet) the search is its magnifier, and its field drops
  under it when tapped, kept open while it holds text; where even that does not fit, the tools take a row of their own under
  the title (owner, 2026-12-06). Why: the bar was 10px too wide at 1280, and the `?` fell alone under the title.
- **The tables:** small white tiles on the page's grey under "Tables · 9": the table's number, a dot and its state (orange
  with how long its bill has been open, "38 min" or "1 h 10", raspberry "Wants bill" (someone asked for the bill:
  reservation.bill_requested_at; a customer's ask in the app reaches a hybrid shop's tablets through its shop PC, a few
  seconds later: shop-pc/server/src/cloud/bill-requests.ts), grey "Reserved 21:00" (its next booking still waiting today), green Free, grey Closed) and the bill's total; a takeaway bill shows a bag and its number, "Takeaway 12", the number Kitchen's ticket
  shows (owner, 2026-12-06: forty tiles all saying "Takeaway" made a waiter open them one by one). The tiles of one row are
  all as tall as the tallest, so a free table beside a takeaway lines up.
- **Under them:** what each colour means, and all open bills together.
- **The chosen table (large screen, tablet):** on the right: its state (Open, Takeaway, Free, Closed, Reserved at …) over its
  name, never the waiter, who has a row of their own under Now (owner, 2026-12-07: the name showed twice); Now: Opened ("19:42 · 38 min"), Waiter, Items, Paid when something is paid; Kitchen: what
  is Cooking and what is Ready; when the bill was asked for; for a reserved table, the booking's time and how many come;
  Left to pay (when something is paid) and the Total; **Wants bill** (the waiter marks the table, or takes the mark off;
  it ends by itself once the bill is paid in full or closed, set_bill_request), **Move** (a window with the free tables:
  a tap moves the bill there with every dish, payment and joined customer, move_bill; faded while no table is free, since its window would only say so: owner, 2026-12-07); Edit table (its window: number, label, open or closed, Remove) and Open bill (its bill, or a new one if it is free).
  Until a table is tapped, the first busy one is shown.
- **Phone:** the tables three to a row; a tap opens the table's bill (a free one gets a new bill). Add table and Takeaway
  sit in the bar under the thumb.
- Two waiters tapping a free table at once land on one bill (open_bill); a closed table cannot be opened.
- A tap on a free table sends a new request key each time, never a kept one (2026-12-23, `floor.open.test.ts`): the table
  itself holds one open bill per table (`reservation_open_place_idx`), so a second tap after a lost answer gets that bill
  anyway. Why: the Floor kept the key of a tap whose answer was lost for as long as the page stayed open, and the database
  answers a known key with its first bill. Example: table 5's tap is lost but bill 412 was opened; another waiter closes it
  (`reservation.is_discharged`); the next guests' tap on this tablet showed closed bill 412 and opened no new bill, until
  the page was reloaded. Takeaway keeps its key until it is saved, since a takeaway has no table to match (REQUEST KEY RULE).

## Each device
Large screen: many columns of cards across the width; tablet: touch-sized, as many as fit either way; phone: three to a
row, Takeaway and Add table in the bar under the thumb. The page never scrolls; the cards scroll inside their part.

## Answers
PLACE_NUMBER_TAKEN, PLACE_TAKEN (closing or removing a table with an open bill), PLACE_UNAVAILABLE, INVALID_VALUE,
NOT_FOUND (refreshes the floor), NUMBER_REQUIRED (checked before sending), NO_PERMISSION, SUBSCRIPTION_EXPIRED,
STAFF_INACTIVE, TIMEOUT, OFFLINE; anything else UNKNOWN.

**2026-12-01:** how long a bill is open reads "38 min", "1 h 10", and past a day "2 d 6 h" (shared `elapsed()`), never
"98 h 54". A bill with no table is a takeaway tile here and takeaway on every other page (`isTakeaway`; owner,
2026-12-01: "takeaway everywhere").
