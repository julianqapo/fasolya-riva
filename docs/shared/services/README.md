# Services (`shared/services/`)

What it is for: every outside dependency as an interface, so pages never know whether they talk to Supabase, the shop
PC or pretend data (CLAUDE.md section 5).

- `db.ts` — `Db`: one interface per area (`onlineOrders`, `menu`). An adapter fills it.
- `services.tsx` — `ServicesProvider` and `useServices()`: each app's `services.container.ts` builds the services once;
  logic hooks call `useServices()`; views never do.
- `errors.ts` — `DbError` (the database's error code, never raw text), `errorCode()`, and `withTimeout()` (10 seconds,
  then TIMEOUT: no endless loading, CLAUDE.md section 9).
- `online-orders.ts` — [Online orders](online-orders.md).
- `menu.ts` — [Menu](menu.md): sections, products, prices, kitchen costs.
- `auth.ts` — [Login](auth.md).
- `text.ts` — `LocalText` (a name in the business's languages) and `pickText` (the user's language, else another).
- `supabase/` — the cloud versions: `services.ts` builds every service from the project's address and public key;
  `errors.ts` reads the database's code from a failure (`fn_raise` puts `{"code": …}` in the detail), OFFLINE when
  the request never left, else UNKNOWN (tested).
- `mock/` — pretend versions that answer like the database (same checks, same codes), with tests
  (`mock/*.test.ts`, run by `npm run check`).
- The staff app's `services.container.ts` always uses Supabase, from the environment (`apps/staff/.env.local`, the
  development project only; `.env.example` lists the two values); without them it stops with a clear message. The
  pretend services are for the unit tests only (owner, 2026-11-27: "no more dummy data, use data from the database").
  Why: a screen tried on pretend data hides what the real database answers (a missing function, a permission, empty
  tables). The local server's adapter comes with the local server (`shortcut:` comment there).
- Test data for the development database: `scripts/dev-seed.sql` (a test business for an owner account made in the
  dev dashboard, its staff logins for the Staff tab, eight dishes, three test customers, three waiting orders) and `scripts/dev-new-order.sql` (one more
  order, to watch it arrive live). Every row is made through the database's functions with the person's login
  simulated, as the tests do. Never on production.
- `zone.ts` — the business's own time zone: `businessZone()` (set by the session at login), `startOfDay`, `zonedParts`,
  `zonedTime`, and the date and time fields (`dateField`, `timeField`, `fromFields`). Every staff screen shows times and
  counts "today" with it, never with the device's clock; `zone-guard.test.ts` fails on any page that uses the device's
  clock (the login page alone may, to suggest a new business's zone). Why: an owner in Toronto saw their Erbil
  restaurant's 10 pm bills on the wrong day.
