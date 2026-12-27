# Kitchen (`apps/staff/app/(restaurant)/kitchen/`)

What it is for: the cooks' screen. Every dish still to cook, one ticket per table or takeaway order, oldest first, live.

- Who sees it: restaurant staff (often a tablet or a screen on the kitchen wall). Marking ready needs the kitchen
  permission the database checks in set_line_done (NO_PERMISSION otherwise).
- Data: `shared/services/bills.ts` (`kitchen`, `setDone`, `watch`): reads `reservation_order` with its product (name and section) and bill;
  `shared/services/menu.ts` (`sections`) for the sections row
  (only open bills, lines not done, not cancelled); writes only through set_line_done. Live: a new order or a cancel
  anywhere refreshes the list (Realtime).

## What the cooks see and do
As designed in `parked/apple-design/` (owner, 2026-11-27).
- **Top bar:** at its end, beside the `?`, as designed: All, Tables and Takeaway as a segmented switch with how many
  tickets wait.
- **New order alert** (owner, 2026-12-13; `kitchen.alert.ts`): a dish that arrives after the page opened, of a section this
  screen shows, flashes the screen softly (three gentle pulses, 2, 3 or 5 seconds; one still tint with the device's reduce
  motion) and plays a short chime made by the browser. The bell before the `?` opens its window: Sound, Flash the screen,
  Flash length and Try it, remembered on this device (`fasolya:kitchen-alert`), since the grill's screen and the bar's
  tablet sit in different places. Browsers play no sound before the page is touched once; until then a line says "Sound is
  off until this screen is tapped once" with Turn on sound (any tap on the page does it). The first read of the page rings
  for nothing (those dishes were already waiting), and a dish seen once never rings again.
  Why: a cook with their back to the screen misses a ticket that only appears on it.
- **Sections** (owner, 2026-12-13): under the top bar, one line of chips that slides sideways on every size (owner: a second row took the
  tickets' space): All sections, then each menu section the
  owner made on the Menu page (Grill, Bar, Cold drinks…), read from the database, never written in the code. Several at once
  (owner, 2026-12-13): each tap turns a section on or off on this screen only (soft drinks, hot drinks and beers on the
  bar's tablet); All turns every one on, and from there one can be turned off; All again, with every one on, turns them all
  off ("Choose a section to see its dishes"). This device remembers the choice (`fasolya:kitchen-sections`; `kitchen.choice.ts`).
  Every section on is All, so a section the owner adds later shows too; a section removed later no longer counts.
  (Replaced the same day: first each tap added a section and every section showed as All, so Drinks then Kitchen looked like
  All; then one section at a time, like tabs.)
  Not drawn while the business has fewer than two sections. Why: each station prepares only its own dishes. Example: the bar's
  tablet shows the colas and juices of table 5, while the grill's shows its two burgers.
- **Tickets:** white cards on the page's grey, oldest first: the table (or "Takeaway 12") and how long it has waited on
  top, then its dishes, each a row with a round tick, how many and the waiter's note under the name. A ticket waiting 15
  minutes or more has its top tinted orange (`LATE_MINUTES`).
- **Under them (large screen, tablet):** how many tickets and dishes are left, and what the tint means.
- **Tablet:** the side menu is hidden so four tickets fit across (three upright); the top bar's menu button shows it.
- **Tap a dish** when it is ready: its tick fills green, it leaves the ticket, and the bill shows it Ready at once. **All ready** marks the
  whole ticket. Each dish is its own request; one that fails stays on the ticket and the reason shows.
- One window for this device's new-order alert settings (sound and flash, opened from the top bar's alert button); nothing is added or changed in the database here except marking dishes ready.

## Each device
Large screen: many ticket columns across the width; tablet: two or three; phone: one under another. Each dish is a
56px row. The page never scrolls; the tickets scroll inside their part.

## Answers
BILL_CLOSED (the bill closed: the ticket leaves), NOT_FOUND (cancelled elsewhere: the list refreshes), NO_PERMISSION,
SUBSCRIPTION_EXPIRED, STAFF_INACTIVE, TIMEOUT, OFFLINE; anything else UNKNOWN.

**2026-12-01 (owner's UX sweep):** a ticket's wait reads "12 min", "2 h 5", then "2 d 6 h" (shared `elapsed()` in
`shared/ui/i18n.ts`), never "3,229 min". A bill with no table is takeaway, as on every page (`isTakeaway` in
`shared/services/bills.ts`; owner, 2026-12-01: "takeaway everywhere"): a table bill without a table (a seat joined by
link) is "Takeaway 1161" and counts under the Takeaway filter, never "Table 0". Bill numbers are ids, without a thousands
comma.
