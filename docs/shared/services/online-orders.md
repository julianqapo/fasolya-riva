# Online orders service (`shared/services/online-orders.ts`)

What it is for: what the Online orders page needs from the database, and nothing else.

- `listWaiting()` — the orders waiting for staff, oldest first, with the business's currency: each order's type,
  customer, phone and address (delivery), table (at the table), sent time, expiry time (30 minutes later), and lines at
  the price shown. From `reservation_order_pending` (status 'pending').
- `approve(orderGroup, rejected)` — `approve_online_order_cloud`: the ticked lines go on one new bill, the unticked ones
  are rejected with their reasons; every line unticked rejects the whole order with no bill. Errors as codes:
  ORDER_NOT_PENDING, PRICE_CHANGED, NOTE_REQUIRED, NO_PERMISSION, SUBSCRIPTION_EXPIRED, PRODUCT_UNAVAILABLE,
  INSUFFICIENT_STOCK, and TIMEOUT from the app.
- `watch(onChange)` — tells the page when an order arrives, is cancelled or expires (Supabase Realtime on the cloud).
- Implementations: the pretend one (`mock/online-orders.ts`: three orders, one with a changed price, a fourth that
  arrives 25 seconds after the page opens; tested in `mock/online-orders.test.ts`). The Supabase one comes with login.
