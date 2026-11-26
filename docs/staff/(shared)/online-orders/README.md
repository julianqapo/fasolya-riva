# Online orders (`apps/staff/app/(shared)/online-orders/`)

What it is for: the orders customers send from the customer app wait here until staff answer them (CLAUDE.md section
2, Customer orders). Staff approve the whole order in one tap (it goes on a new bill and to the kitchen), leave some
items out with a reason, or reject the whole order with a reason. Why staff approve: the app's orders reach the cloud
even when the shop is offline; nothing touches money or stock until someone inside says yes.

- Who sees it: staff with the online_orders permission, and the owner (DELIVERY READ RULE: a delivery order holds the
  customer's phone and home address). Business types: every type that takes app orders, listed in
  `business-types/<type>.ts` (the restaurant now).
- Address: `/online-orders/`, in the `(shared)` group.
- Status: built on pretend data (`shared/services/mock/online-orders.ts`), which answers like the database: the same
  checks and error codes. It connects to the cloud when login and the Supabase adapter are built, with no screen change.

## What staff see and do
- **The list (Waiting):** every waiting order, oldest first: how it reaches the customer (delivery, takeaway, at the
  table, as an icon), the customer's name, the number of items and the total, and how long it has waited. A thin
  time bar along the bottom of each order fills over its 30 minutes, green, then orange, then red, so the most urgent
  order stands out at a glance. In its last
  10 minutes the time turns orange ("Expires in 8 min"), in the last 5 red; at 30 minutes the cloud expires it and it
  leaves the list by itself (WAITING ORDER TIMEOUT RULE). A new order slides in, glows, and a message says "A new order
  arrived" (Realtime).
- **The open order:** next to the customer's name, how it reaches them (and the table) and a Call button with the
  phone; the address for a delivery; each item with its quantity first in bold ("2× Grilled chicken", the way kitchens
  read), its note, and its price at what the customer was shown (SHOWN PRICE RULE).
- **The bottom of the order:** the total of the ticked items, large like the bottom of a bill, with the item count;
  Approve wide and plain to see; Reject quiet (red words) and at the other end. Why: in a rush, a tap must never hit
  Reject by mistake.
- **Leave an item out:** tap it; it turns red, crossed out, and asks "Why not?" (the customer sees it). Approving with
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
- Desktop: the list beside the open order (the oldest opens first), each scrolling inside itself; Reject and Approve
  always in view under the order. The page never scrolls.
- Tablet: held sideways, the same two sides; held upright, the list above the order. Touch-sized buttons.
- Phone: the list; tapping an order opens it as a sheet from the bottom, with Reject and Approve under the thumb.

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
