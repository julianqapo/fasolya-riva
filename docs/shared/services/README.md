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
- The staff app's `services.container.ts` uses Supabase when the environment names a project
  (`apps/staff/.env.local`, the development project only; `.env.example` lists the two values), else the pretend
  ones. The local server's adapter comes with the local server (`shortcut:` comment there).
- `npm run dev:staff:mock` (port 3101): the staff app on the pretend services, beside the normal dev server (its own
  build folder, `FASOLYA_DIST_DIR`), so a screen can be tried with no login; the pretend owner's code is 123456.
- Test data for the development database: `scripts/dev-seed.sql` (a test business for an owner account made in the
  dev dashboard, its staff logins for the Staff tab, eight dishes, three test customers, three waiting orders) and `scripts/dev-new-order.sql` (one more
  order, to watch it arrive live). Every row is made through the database's functions with the person's login
  simulated, as the tests do. Never on production.
