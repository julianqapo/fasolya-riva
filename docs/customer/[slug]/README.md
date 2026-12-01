# A place's page (`apps/customer/app/[slug]/`, go.fasolya.com/<organization_slug>)

**For:** one place's own link (a QR code, a shared link): its menu and ordering.
**Who:** anyone may look; ordering needs a signed-in customer. A business type the app does not show yet says so
(`business-types/index.ts`). Why open before signing in: a customer who scans a menu's QR code should see the dishes
first, not a login page.

As drawn in the studio (Fresh):
- **Phone:** the place's name as the large title with its pin star, what it is under it, how you order (At my table,
  Takeaway, Delivery) and where it goes, the section chips, then the dishes; the floating bar shows the order, which opens
  full screen with how you order again above the total, and Place order (2026-12-01, as the studio draws it). Why: a
  customer who reviews the order and wants Delivery instead switches there, instead of going Back, switching and opening
  the order again. The open order takes the card colour edge to edge, so in dark mode it is one piece (its title sat on
  black and its lines on grey).
- **Tablet / desktop:** the place's band over the menu (logo, name, star, kind, how you order), the sections on the side,
  the dishes as cards, and the order as a card beside them. On an upright tablet, where the page beside the card is under
  620px, the sections become a row of pills over the dishes and how you order goes under the name. Why: the side list and
  the card left the dishes 170px, so a price broke into four lines.
- **Phone:** while the customer sits at a table here, "You're at <place> · Table N" sits above the dishes and opens the
  table page. On a tablet and a large screen it is not shown here, as designed: the table is reached from Places.

- **A dish with no photo** shows its first letter on a plain grey tile of the same size (2026-12-01). Why: the orange
  tile read as a photo that failed to load; the same size keeps rows with and without photos in line.
- **An empty order** shows a bag, "Your order is empty" and "Tap a dish to add it to your order." (the shared `Empty`).
  Why: on a large screen the order column is a third of the screen, and one small grey line in it looked unfinished.

| Button | What it does |
|---|---|
| How you order | At my table, Takeaway, Delivery (Apple's segmented switch, as designed). At my table is always offered at a restaurant; it sends only once you sit here (scanned its QR code), and until then says "Scan the QR code on your table first" (Why: the design shows it on every restaurant, and an order to a table nobody sits at would reach no one). |
| A section | Jumps to its dishes. |
| A dish / − + | Adds one, or changes how many. − and + are 32px with a 48px touch under a finger (they were 26px with none: a thumb missed them). |
| View order (phone) | Opens the order. |
| Place order | Sends the order (`checkout` through the cloud API); it waits for the place to approve it (SHOWN PRICE RULE). |
| Star | Pins or unpins the place. |
| You're at … | Opens the table page. |

Logic: `usePlacePage()` (`[slug].logic.ts`) with `useOrder()` (`app/order.logic.ts`), `useNow()` for the seat.
Reads `get_business`, `get_menu`, `get_my_seat`; writes `checkout`.
