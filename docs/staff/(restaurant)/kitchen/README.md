# Kitchen (`apps/staff/app/(restaurant)/kitchen/`)

What it is for: the cooks' screen. Every dish still to cook, one ticket per table or takeaway order, oldest first, live.

- Who sees it: restaurant staff (often a tablet or a screen on the kitchen wall). Marking ready needs the kitchen
  permission the database checks in set_line_done (NO_PERMISSION otherwise).
- Data: `shared/services/bills.ts` (`kitchen`, `setDone`, `watch`): reads `reservation_order` with its product and bill
  (only open bills, lines not done, not cancelled); writes only through set_line_done. Live: a new order or a cancel
  anywhere refreshes the list (Realtime).

## What the cooks see and do
- **Header band:** All, Tables and Takeaway as tiles with how many tickets wait.
- **Tickets:** the table's number (or a bag for takeaway), how long it has waited, and its dishes, each with how many
  and the waiter's note (in orange, so it is not missed). A ticket waiting 15 minutes or more turns orange
  (`LATE_MINUTES`).
- **Tap a dish** when it is ready: it leaves the ticket, and the bill shows it Ready at once. **All ready** marks the
  whole ticket. Each dish is its own request; one that fails stays on the ticket and the reason shows.
- No windows: nothing is added or changed here except "ready" (ADD AND CHANGE IN A WINDOW does not apply).

## Each device
Large screen: many ticket columns across the width; tablet: two or three; phone: one under another. Each dish is a
56px row. The page never scrolls; the tickets scroll inside their part.

## Answers
BILL_CLOSED (the bill closed: the ticket leaves), NOT_FOUND (cancelled elsewhere: the list refreshes), NO_PERMISSION,
SUBSCRIPTION_EXPIRED, STAFF_INACTIVE, TIMEOUT, OFFLINE; anything else UNKNOWN.
