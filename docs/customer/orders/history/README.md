# History (`apps/customer/app/orders/history/`, go.fasolya.com/orders/history)

**For:** the places the customer visited and what they had there (owner, 2026-11-27). Example: Lana wants the grill she
had at Adam Grill last week; History shows it under Adam Grill with Order again.
**Who:** a signed-in customer.

- **Phone:** each place with its visits; a visit opens its full bill full screen.
- **Tablet / desktop:** the places and visits, the chosen bill beside them.

Reads `list_my_visits` (full past bills, owner's choice), grouped by place (`placesOf`, tested in `history.test.ts`).
Order again opens the place's menu.

**Large screens and tablets (owner, 2026-11-29):** each place is a card (logo, name, visits, spent), side by side, as
many as fit; the phone keeps the grouped list. Why: one row stretched across the page wasted the width.
