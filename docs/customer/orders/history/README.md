# History (`apps/customer/app/orders/history/`, go.fasolya.com/orders/history)

**For:** the places the customer visited and what they had there (owner, 2026-11-27). Example: Lana wants the grill she
had at Adam Grill last week; History shows it under Adam Grill with Order again.
**Who:** a signed-in customer.

- **Phone:** each place with its visits; a visit opens its full bill full screen.
- **Tablet / desktop:** the places and visits, the chosen bill beside them.

Reads `list_my_visits` (full past bills, owner's choice), grouped by place (`placesOf`, tested in `history.test.ts`).
Order again opens the place's menu.

**More (owner, 2026-12-07):** the first 20 visits load with the page, More adds the next 20. One load at a time
(`oneAtATime`): a second tap while it runs does nothing, and More shows it is loading. Each visit is added once, known by
its place and its bill (`addPage`). If the next 20 cannot load, a line under the visits says why, with Try again, in
place of More. Why: two quick taps loaded the same 20 twice (Riva showed 8 visits for 4 dinners), a bill closed while
the list was open repeated one visit, and with no internet More did nothing, so the customer thought she had seen
everything. Both tested in `history.test.ts`.

**Large screens and tablets (owner, 2026-11-29):** each place is a card (logo, name, visits, spent), side by side, as
many as fit; the phone keeps the grouped list. Why: one row stretched across the page wasted the width.
