# Online orders (`apps/staff/app/(shared)/online-orders/`)

What it is for: the orders customers send from the customer app wait here until staff answer them (CLAUDE.md section
2, Customer orders), and the approved takeaway and delivery orders are followed here until they leave. Staff approve the whole order in one tap (it goes on a new bill and to the kitchen), leave some
items out with a reason, or reject the whole order with a reason. Why staff approve: the app's orders reach the cloud
even when the shop is offline; nothing touches money or stock until someone inside says yes.

- Who sees it: staff with the online_orders permission, and the owner (DELIVERY READ RULE: a delivery order holds the
  customer's phone and home address). Business types: every type that takes app orders, listed in
  `business-types/<type>.ts` (the restaurant now).
- Address: `/online-orders/`, in the `(shared)` group.
- Status: built on the development database (the app never runs on pretend data); the page as designed in
  `parked/apple-design/studio.html` (owner, 2026-11-27).

## What staff see and do
- **The top bar:** at its end, beside the `?`, as designed: Waiting / Approved, then (Waiting only) All, Table,
  Takeaway and Delivery, each with how many wait.
- **The list:** every waiting order, oldest first, in one list edge to edge in the part's own colour, rows split by hairlines (owner, 2026-12-20): how it reaches the
  customer (an icon), the customer's nickname ("App customer" when they have none: staff never read names, CUSTOMER
  NAME READ RULE), where it goes (the table, else the address) and how long ago, the minutes left of its 30
  (orange, raspberry in the last 10, so the one about to expire stands out), and the total. At 30 minutes the cloud
  expires it and it leaves the list by itself (WAITING ORDER TIMEOUT RULE). Only the cloud takes it off: the page shows
  every order the database lists as waiting, and the device's clock only counts the minutes (2026-12-23). Why: a tablet 12
  minutes fast hid an order of 20:00 at 20:18, and nobody could answer it before it expired. A new order slides in, glows, and a message
  says "A new order arrived" (Realtime). Under the list: "3 waiting · an order not answered in 30 minutes expires".
- **The chosen order (the detail column, the oldest until one is tapped; with nothing listed the column stays empty, never
  "Pick an order", and while the list loads too, never a bare "Loading…": its placeholder shapes already say so, owner 2026-12-07):** how it comes, how long ago and the minutes
  left, the customer's nickname; the table, the phone (a tap calls) and the address; "Dishes · untick what you cannot
  make": each dish with its tick, its quantity, its name and note, and its price at what the customer was shown (SHOWN
  PRICE RULE); the total of the ticked dishes; Reject (red words) and Approve, which says "Approve 2 of 3" when some are
  unticked. Buttons as wide as their words at the end of the column.
- **Leave an item out:** tap it; it is crossed out and asks "Why not?" (the customer sees it). Approving with
  a left-out item but no reason is stopped before sending (NOTE_REQUIRED). Leaving every item out turns Approve into
  "Reject the order".
- **Gifts (GIFT WISH RULE, owner 2026-11-29):** a customer's wish shows here once another customer gifted it, as its
  own row: a gift icon, the wisher's name, "Gift from Lana · Table 2" and how long ago, with no countdown (a gift waits
  until a bill closes, never 30 minutes). Its detail says For (the wisher's table), From (the giver and their table) and
  Paid by (the giver, on their own bill). A bill with no table (one from a booking) shows its number instead, "Bill
  #1161", in the row and in For / From. Why: with no table staff could not tell where to bring the dish.
  Approve puts it on the giver's bill and the kitchen ticket says which table it
  goes to; Reject ends the wish with its reason, nobody pays, and the wisher may wish again (it does not count toward
  their month). It counts under Table.
  Why: before this, gifts never reached staff at all; a customer could gift a dish that nobody made, and it expired
  when a bill closed. Example: Julian gifts Yahoo's Cola can; it now waits here like any order.
- **Approve:** one tap, spinner, and the order leaves the list with "Sara's order is on a new bill".
- **Reject:** asks for the reason in a window: four common ones with one tap, or typed; Reject stays off until a reason
  is there. It cannot be undone; the help warns.
- **Not on a bill (a hybrid shop only):** above the list, under its own grey title, one card for each app dish the cloud
  approved that the shop PC's database then refused to put on a bill (the PC's APPROVAL CHECK, sql/RULES.md, Approval
  order step 4): "Approved in the app, but it could not go on the bill. Add it to the bill by hand, or call the customer."
  **Open bill** opens the table's bill it was meant for (none for a takeaway or delivery). Why: the shop PC asks the cloud
  first and puts the dish on the bill second (owner, 2026-12-07); if the cloud's reply was lost and the table paid and left
  before the PC learned it, the customer's phone says approved and nothing comes. Example: at 21:00 the cloud approves Ali's
  tea but its reply is lost; Ali pays at 21:01; at 21:02 the PC's check finds the tea approved and the bill closed, and the
  card appears. It stays 12 hours and is never automatically retried while stuck, so new stock arriving later cannot silently
  put an old refused order back onto a bill. While staff approve an online order on the shop PC, a per-product lock holds local
  sales and price/menu edits on those same items for that fraction of a second so another tablet cannot grab the last unit
  mid-approval. On the cloud there is never this card: an approval there is one transaction.
  (Replaced 2026-12-07: "Taken off the bill", for a dish the shop PC took off because the cloud said cancelled, rejected or
  expired after the bill had it.)

## Approved: orders on their way (owner, 2026-11-27, as designed in the studio)
- **The table (large screen) or list (tablet, phone):** every approved takeaway and delivery order not finished yet:
  Bill, Customer (and since when at this step), Type, Step (Preparing, Ready, On the way) and Total. Sorted by the
  heading tapped (the database sorts, `list_app_orders`), 50 at a time, "3 of 3 on their way" under it (TABLE READ RULE).
  Why: an order the customer is waiting for at home must not be forgotten once it left the Waiting list.
- **The order picked:** its bill, phone, address, total, what was paid, and its steps (✓ done, "Now"). Its next step is
  one button: Mark ready → Send out (delivery) or Picked up (takeaway) → Delivered (`set_order_status`); the customer
  sees each step in the app, and a finished order leaves the list. A step cannot be taken back; the help warns.
- **Cancel order** (until it is on the way): a window with the reason the customer sees (required) and "The food was
  already made" (stock counted as waste, else it goes back), through `cancel_online_order`. Refused while anything was
  paid (REFUND_FIRST): the money goes back on the bill first. It cannot be undone; the window and the help warn.
  It carries a request key (0251): "Try again" after a lost reply shows it cancelled, once, also after the window was
  closed and opened again (2026-12-11). Why: before, it said "on its
  way or handed over", so staff could not tell whether the customer was told. One key per order (2026-12-15): with one for the
  page, order 41 cancelled with its reply lost made the cancel of order 42 answer "already saved" while 42 was still on its way.
- **Failures:** another tablet moved it first (STATUS_ALREADY_CHANGED), cancelled it first (ALREADY_CANCELLED) or it is
  gone (NOT_FOUND): a message and the
  list refreshes; an item's product was removed since, so the order can't be cancelled (PRODUCT_REMOVED, REMOVED PRODUCT RULE, 0346);
  a step the order cannot take (STATUS_NOT_ALLOWED); no reason (NOTE_REQUIRED); TIMEOUT keeps the
  window and what was typed.

## Every failure, and what the page does (CLAUDE.md section 9)
- Another tablet answered it first, the customer cancelled it, or it expired (ORDER_NOT_PENDING): a red message says
  so and the list refreshes. Example: two waiters tap Approve on Sara's order at the same second; one gets the bill,
  the other gets this message, never a second bill.
- The price changed after the customer ordered (PRICE_CHANGED): the order stays open with "Reject the order so the
  customer orders again at the new price".
- An item is no longer on the menu, or stock is short (PRODUCT_UNAVAILABLE, INSUFFICIENT_STOCK): leave it out or
  reject.
- On the shop PC (hybrid), each of these also leaves the list with a red message (sql/RULES.md, How the shop PC does it):
  the customer cancelled at that same second, so what they cancelled is not on the bill (CUSTOMER_CANCELLED; the rest of
  the order is); it ran out of time at that same second, so it is not on the bill (ORDER_EXPIRED; before, the shop PC called
  that CUSTOMER_CANCELLED, and the waiter thought the customer changed their mind); the table's bill is already closed (BILL_CLOSED).
- On the shop PC, accepting or refusing needs the internet: the cloud answers before anything goes on a bill
  (CLOUD_UNREACHABLE, below). The order keeps waiting, with nothing printed. Example: the internet drops as Ali accepts
  Sara's pizza; nothing prints, and he accepts it again once the internet is back.
- The shop PC cannot reach the cloud (CLOUD_UNREACHABLE), is not connected to it yet (CLOUD_NOT_PAIRED), its
  login to the cloud ran out and it is getting a new one, a minute at most (CLOUD_LOGIN_REFUSED), or another computer became the server (SERVER_REPLACED): the shared messages,
  with "Try again" for the list.
- No permission, account switched off, paid time ended: the shared messages.
- No answer in 10 seconds (TIMEOUT): the message and the buttons work again; what was typed and unticked stays.
  "Try again" is safe: a second approval of the same order is refused (ORDER_NOT_PENDING).
- The list fails to load: a message with "Try again". A failed background refresh keeps the list on screen.
- Approve and Reject are off while their request runs: one tap = one request.

## Layouts (THREE APPS, ONE PER SCREEN; FITS THE SCREEN, SCROLLS INSIDE)
- Large screen: the list beside a 360px detail column, each scrolling inside itself; Reject and Approve always in view
  under the order. The page never scrolls.
- Tablet: the same, touch-sized, the detail column a little wider.
- Phone: Waiting / Approved and the filter under the large title and the list; a tap slides the order in as its own screen, with Back, and
  Reject and Approve under the thumb.

## Files
`page.tsx` (picks the view), `online-orders.logic.ts` (`useOnlineOrders`: loading, Realtime, unticked lines, answering,
error codes), `online-orders.view.desktop.tsx` / `.tablet.tsx` / `.phone.tsx`, `online-orders.view.shared.tsx` (the
open order's panel), `online-orders.sections.tsx` (list, order, actions, reject window), `online-orders.approved.ts`
(`useApproved`: paging, next step, cancel) and `online-orders.approved.tsx` (its table, list, detail and cancel window), `online-orders.module.css`,
`online-orders.help.ts` ("How do I …?" questions and every button's mark; CLAUDE.md section 7, HELP IS QUESTIONS), `i18n/`.

## Services, functions, tables
- `useServices().db.onlineOrders` (`shared/services/online-orders.ts`): `listWaiting`, `approve`, `watch`, `approved`,
  `setStep`, `cancelOrder`; on a shop PC also `conflicts` (the PC's own `/orders/v1/conflicts`,
  shop-pc/server/src/cloud/orders.ts; `null` on the cloud).
- Database: reads `reservation_order_pending` (its RLS: online_orders or the owner); reads the approved ones through
  `list_app_orders` (`customer_order_tracking`); writes only through `approve_online_order_cloud` (cloud mode),
  `set_order_status` and `cancel_online_order`. In hybrid mode the page on the shop PC makes the same calls, and the shop
  PC does the steps itself (reads the order on the cloud, `approve_online_order` here, `set_pending_order_status` there —
  approving pauses with `SYNC_LOCKDOWN` while a mode switch is in progress, 0443, while rejecting still works:
  shop-pc/server/README.md); this page on the cloud address is then view only (CLAUDE.md section 2), which comes with the
  adapter.

