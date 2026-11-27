# Online orders (`apps/staff/app/(shared)/online-orders/`)

What it is for: the orders customers send from the customer app wait here until staff answer them (CLAUDE.md section
2, Customer orders). Staff approve the whole order in one tap (it goes on a new bill and to the kitchen), leave some
items out with a reason, or reject the whole order with a reason. Why staff approve: the app's orders reach the cloud
even when the shop is offline; nothing touches money or stock until someone inside says yes.

- Who sees it: staff with the online_orders permission, and the owner (DELIVERY READ RULE: a delivery order holds the
  customer's phone and home address). Business types: every type that takes app orders, listed in
  `business-types/<type>.ts` (the restaurant now).
- Address: `/online-orders/`, in the `(shared)` group.
- Status: built on the development database (the app never runs on pretend data); the page as designed in
  `parked/apple-design/studio.html` (owner, 2026-11-27).

## What staff see and do
- **The top bar:** at its end, beside the `?`, as designed: All, Table, Takeaway and Delivery, each with how many wait.
- **The list:** every waiting order, oldest first, in one rounded white list on the grey page: how it reaches the
  customer (an icon), the name, where it goes (the table, else the address) and how long ago, the minutes left of its 30
  (orange, raspberry in the last 10, so the one about to expire stands out), and the total. At 30 minutes the cloud
  expires it and it leaves the list by itself (WAITING ORDER TIMEOUT RULE). A new order slides in, glows, and a message
  says "A new order arrived" (Realtime). Under the list: "3 waiting · an order not answered in 30 minutes expires".
- **The chosen order (the detail column, the oldest until one is tapped):** how it comes, how long ago and the minutes
  left, the customer's name; the table, the phone (a tap calls) and the address; "Dishes · untick what you cannot
  make": each dish with its tick, its quantity, its name and note, and its price at what the customer was shown (SHOWN
  PRICE RULE); the total of the ticked dishes; Reject (red words) and Approve, which says "Approve 2 of 3" when some are
  unticked. Buttons as wide as their words at the end of the column.
- **Leave an item out:** tap it; it is crossed out and asks "Why not?" (the customer sees it). Approving with
  a left-out item but no reason is stopped before sending (NOTE_REQUIRED). Leaving every item out turns Approve into
  "Reject the order".
- **Approve:** one tap, spinner, and the order leaves the list with "Sara's order is on a new bill".
- **Reject:** asks for the reason in a window: four common ones with one tap, or typed; Reject stays off until a reason
  is there. It cannot be undone; the help warns.

## Every failure, and what the page does (CLAUDE.md section 9)
- Another tablet answered it first, the customer cancelled it, or it expired (ORDER_NOT_PENDING): a red message says
  so and the list refreshes. Example: two waiters tap Approve on Sara's order at the same second; one gets the bill,
  the other gets this message, never a second bill.
- The price changed after the customer ordered (PRICE_CHANGED): the order stays open with "Reject the order so the
  customer orders again at the new price".
- An item is no longer on the menu, or stock is short (PRODUCT_UNAVAILABLE, INSUFFICIENT_STOCK): leave it out or
  reject.
- No permission, account switched off, paid time ended: the shared messages.
- No answer in 10 seconds (TIMEOUT): the message and the buttons work again; what was typed and unticked stays.
  "Try again" is safe: a second approval of the same order is refused (ORDER_NOT_PENDING).
- The list fails to load: a message with "Try again". A failed background refresh keeps the list on screen.
- Approve and Reject are off while their request runs: one tap = one request.

## Layouts (THREE APPS, ONE PER SCREEN; FITS THE SCREEN, SCROLLS INSIDE)
- Large screen: the list beside a 360px detail column, each scrolling inside itself; Reject and Approve always in view
  under the order. The page never scrolls.
- Tablet: the same, touch-sized, the detail column a little wider.
- Phone: the filter under the large title and the list; a tap slides the order in as its own screen, with Back, and
  Reject and Approve under the thumb.

## Files
`page.tsx` (picks the view), `online-orders.logic.ts` (`useOnlineOrders`: loading, Realtime, unticked lines, answering,
error codes), `online-orders.view.desktop.tsx` / `.tablet.tsx` / `.phone.tsx`, `online-orders.view.shared.tsx` (the
open order's panel), `online-orders.sections.tsx` (list, order, actions, reject window), `online-orders.module.css`,
`online-orders.help.ts` (every button, with warnings for Approve and Reject), `i18n/`.

## Services, functions, tables
- `useServices().db.onlineOrders` (`shared/services/online-orders.ts`): `listWaiting`, `approve`, `watch`.
- Database: reads `reservation_order_pending` (its RLS: online_orders or the owner); writes only through
  `approve_online_order_cloud` (cloud mode). In hybrid mode the shop PC approves (`approve_online_order`); this page
  on the cloud address is then view only (CLAUDE.md section 2), which comes with the adapter.

## Not on this page yet
- Delivery status after approval (on the way, delivered): planned for this page (docs/INDEX.md), with the order
  tracking functions.
- Gift wishes: they have their own flow (GIFT WISH RULE) and screen.
