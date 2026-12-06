# Online orders service (`shared/services/online-orders.ts`)

What it is for: what the Online orders page needs from the database, and nothing else.

- `listWaiting()` — the orders waiting for staff, oldest first, with the business's currency: each order's type,
  customer, phone and address (delivery), table (at the table), sent time, expiry time (30 minutes later), and lines at
  the price shown. From `reservation_order_pending` (status 'pending').
- `approve(orderGroup, rejected)` — `approve_online_order_cloud`: the ticked lines go on one new bill, the unticked ones
  are rejected with their reasons; every line unticked rejects the whole order with no bill. Errors as codes:
  ORDER_NOT_PENDING, PRICE_CHANGED, NOTE_REQUIRED, NO_PERMISSION, SUBSCRIPTION_EXPIRED, PRODUCT_UNAVAILABLE,
  INSUFFICIENT_STOCK, and TIMEOUT from the app.
- `approved(query)` — `list_app_orders`: the approved takeaway and delivery orders not finished yet (preparing, done,
  shipping), sorted by bill, type, step or total, 50 at a time with the total count; the customers' nicknames (never names: CUSTOMER NAME READ RULE) from
  `customer`. `nextStep(order)` says which step comes next.
- `setStep(id, step)` — `set_order_status`. `cancelOrder(id, reason, wasted)` — `cancel_online_order`. Errors as codes:
  STATUS_ALREADY_CHANGED, STATUS_NOT_ALLOWED, REFUND_FIRST, NOTE_REQUIRED, NOT_FOUND, and TIMEOUT from the app.
- `watch(onChange)` — tells the page when an order arrives, is cancelled or expires (Supabase Realtime on the cloud; `supabase/live.ts`,
  the login sent before it listens: docs/shared/services/bills.md).
- The Supabase one (`supabase/online-orders.ts`): reads the waiting lines with their product names and the bill's table
  (RLS: online_orders or the owner; a gift wish only once someone gifted it, as a gift with its giver and no 30-minute clock), the customers' nicknames, never names (CUSTOMER NAME READ RULE, 0054; customer_staff_read), and the base
  currency; groups the lines by order; approves through `approve_online_order_cloud`; hears changes through
  Realtime (the table is in the supabase_realtime publication). LOGIN_AGAIN or STAFF_INACTIVE signs the device out.
- On the shop PC (hybrid) the same Supabase one is used, pointed at the shop PC, which answers these reads and
  `approve_online_order_cloud` itself (shop-pc/server/src/cloud/orders.ts). Its refusals carry the bill they are about
  (ALREADY_ON_BILL, CUSTOMER_CANCELLED_ON_BILL): `DbError.bill`, read from the error's details (`supabase/errors.ts`).
  `conflicts()` reads the dishes the shop PC already took off a bill because the cloud row is cancelled, rejected or
  expired (`GET /orders/v1/conflicts`, with the login this device holds, also an owner's email login). It is null on the cloud. Staff cannot put a customer cancel back.
- Tested on real rows in `supabase/online-orders.int.test.ts` (NO DUMMY DATA RULE), on the development copy of the cloud
  database: a customer signs up with an email code and orders takeaways from Riva, the owner approves, rejects (a reason
  for each line), refuses a changed price and follows the order to picked up; Sara wishes for a burger at table 5, Lana
  gives it from table 77, and it waits as a gift with no 30-minute clock and is billed to Lana's bill.
