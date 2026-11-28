# Orders (`apps/customer/app/orders/`, go.fasolya.com/orders)

**For:** the customer's orders on their way, and where each one is now.
**Who:** a signed-in customer.

- **Phone:** each order as a card (place, step, what happens now, a five-part progress bar); tapped, its steps, dishes,
  total and its one action open full screen.
- **Tablet / desktop:** the cards, and the chosen order beside them. `?order=<key>` opens one (the cards on Places).

Shown: orders still waiting, ones refused in the last day (with the reason), and approved takeaways and deliveries not
yet delivered (`itemsOf`, tested in `orders.test.ts`). Finished ones are on History.

| Button | What it does |
|---|---|
| An order | Shows its steps and dishes. |
| Cancel order | Only while it waits (`cancel_pending_order`). |
| Order again | Opens that place's menu. |
| History | Opens History. |

Logic: `useOrders()` → `orders.mine()` (`list_my_orders`) every 20 seconds. The card itself is `LiveCard`
(`app/live-parts.tsx`), shared with Places.
