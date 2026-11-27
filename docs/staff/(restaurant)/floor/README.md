# Floor (`apps/staff/app/(restaurant)/floor/`)

What it is for: the restaurant's tables and takeaway orders at a glance; the waiter's starting point, second in the
restaurant's menu (the home page is the Dashboard, `business-types/restaurant.ts`).

- Who sees it: restaurant staff; opening a bill needs `take_orders`, adding or changing a table `manage_places` (the
  database refuses otherwise: NO_PERMISSION).
- Data: `shared/services/bills.ts` (`floor`, `openBill`, `addPlace`, `updatePlace`, `watch`): reads `place`,
  `reservation` (open bills), `currency`; writes through `open_bill`, `create_place`, `update_place`. Live: every change
  of a bill anywhere refreshes the floor (Realtime).

## What staff see and do
- **The top bar:** All, Busy and Free as a segmented switch with their counts; the chosen one shows only those tables.
- **The tables:** a white card each on the page's grey: its number in a circle (green when free, orange when busy, grey when closed), how long a
  busy table's bill has been open and its total; a ring around a busy table's number fills as its bill is paid.
  Tapping a free table opens its bill and goes to it (two waiters tapping it at once land on one bill: open_bill);
  a busy one goes to its bill. Open takeaway bills follow the tables, with a bag icon.
- **Takeaway:** opens a bill with no table. **Add table**, and the pencil on a table, open the table window (ADD AND
  CHANGE IN A WINDOW): number, an optional label (5A, 5B), open for guests or closed for repair, Remove.
- Every tap is sent once (request keys); "Try again" never opens a second bill.

## Each device
Large screen: many columns of cards across the width; tablet: touch-sized, as many as fit either way; phone: two to a
row, Takeaway and Add table in the bar under the thumb. The page never scrolls; the cards scroll inside their part.

## Answers
PLACE_NUMBER_TAKEN, PLACE_TAKEN (closing or removing a table with an open bill), PLACE_UNAVAILABLE, INVALID_VALUE,
NOT_FOUND (refreshes the floor), NUMBER_REQUIRED (checked before sending), NO_PERMISSION, SUBSCRIPTION_EXPIRED,
STAFF_INACTIVE, TIMEOUT, OFFLINE; anything else UNKNOWN.
