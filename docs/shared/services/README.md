# Services (`shared/services/`)

What it is for: every outside dependency as an interface, so pages never know whether they talk to Supabase, the shop
PC or pretend data (CLAUDE.md section 5).

- `db.ts` — `Db`: one interface per area (`onlineOrders` so far). An adapter fills it.
- `services.tsx` — `ServicesProvider` and `useServices()`: each app's `services.container.ts` builds the services once;
  logic hooks call `useServices()`; views never do.
- `errors.ts` — `DbError` (the database's error code, never raw text), `errorCode()`, and `withTimeout()` (10 seconds,
  then TIMEOUT: no endless loading, CLAUDE.md section 9).
- `online-orders.ts` — [Online orders](online-orders.md).
- `mock/` — pretend versions that answer like the database (same checks, same codes), with tests
  (`mock/*.test.ts`, run by `npm run check`).
- The staff app's `services.container.ts` uses the pretend ones until login and the Supabase adapter are built
  (`shortcut:` comment there).
