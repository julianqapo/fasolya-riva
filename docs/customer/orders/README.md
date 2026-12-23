# Orders (`apps/customer/app/orders/`, go.fasolya.com/orders)

**For:** the customer's orders on their way, and where each one is now.
**Who:** a signed-in customer.

- **Phone:** each order as a card (place, step, what happens now, a five-part progress bar); tapped, its steps, dishes,
  total and its one action open full screen.
- **Tablet / desktop:** the cards, and the chosen order beside them. `?order=<key>` opens one (the cards on Places).

Shown under "On its way": orders still waiting and approved takeaways and deliveries not yet delivered; under "Ended
today": ones cancelled or refused in the last day, with the reason (Why: a customer whose order was refused must learn
why; Places' "Right now" shows only the ones on their way, as designed). (`itemsOf`, tested in `orders.test.ts`). Finished ones are on History.

A dish sent with a note for the kitchen shows the note in grey under its name, while the order waits and after the place
accepts it (`list_my_orders`' `note`, on accepted orders since 0189). Why: the customer checks that "no onions" went with
it. Example: Sara orders a burger "no onions"; before 0189, once the place accepted it, Orders showed only "1 Burger" and
she could not tell whether the note was lost. The same dish with and without a note stays two lines.

| Button | What it does |
|---|---|
| An order | Shows its steps and dishes. |
| Cancel order | Only while it waits (`cancel_pending_order`). |
| I still want it | Sends an order the customer cancelled back to waiting (`restore_cancelled_order`). The place has to accept it again, and has a fresh 30 minutes to do so (0245). Refused while 3 other takeaway or delivery orders wait there, or after 10 in 30 minutes ("You sent too many orders here", ORDER FLOOD RULE, 0395). |
| Order again | Opens that place's menu. |
| History | Opens History. |

**The open order stays the open one (2026-12-03):** an order has one key from the moment it is sent until it is done (its
order group; `list_my_orders` says which waiting order each accepted one was, 0215), and the order first shown counts as
chosen. When it is done, its detail closes; another order never takes its place (`pick`, `orders.test.ts`). Why: Sara had her
burger open and tapped Cancel just as Riva accepted it; the page had moved to her pizza, and the pizza was cancelled.

Logic: `useOrders()` → `orders.mine()` (`list_my_orders`) every 20 seconds. The card itself is `LiveCard`
(`app/live-parts.tsx`), shared with Places.

**Large screens and tablets (owner, 2026-11-29):** the orders are cards side by side, as many as fit (300px and up),
the chosen one in the inspector (Mac) or the floating card (iPad). Why: one card per row stretched across the page
wasted the width. With nothing on its way but orders that ended today, a short line says so under its own "On its
way" title, above them (the large "nothing on its way" picture used to fill the list and hide them; the line alone floated
with no title, STRICT SCREEN RULES 20). An ended order's card says its reason once, on the coloured line under the place.
