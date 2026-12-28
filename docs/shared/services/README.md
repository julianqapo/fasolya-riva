# Services (`shared/services/`)

What it is for: every outside dependency as an interface, so pages never know whether they talk to Supabase or the shop
PC (CLAUDE.md section 5).

- `db.ts` — `Db`: one interface per area (`onlineOrders`, `menu`, `bills`, `customers`, `suppliers`, `inventory`,
  `expenses`, `staff`, `settings`, `reports`, `insights`, `logs`, `printers`, `bookings`, `corrections`, `history`,
  `shopPc`). An adapter fills it.
- `services.tsx` — `ServicesProvider` and `useServices()`: each app's `services.container.ts` builds the services once;
  logic hooks call `useServices()`; views never do.
- `errors.ts` — `DbError` (the database's error code and optional `fn_raise` `table`/`recordId`, never raw text), `errorCode()`, and `withTimeout()` (10 seconds,
  then TIMEOUT: no endless loading, CLAUDE.md section 9). Every request a cloud service waits for goes through it (or
  through `supabase/rpc.ts`'s `call` and `rows`, which use it); `supabase/timeout.test.ts` reads every service and refuses
  one awaited with no timer (2026-12-23). Why: the Online orders reads, the customer's photo link and the Menu's photo
  clean-ups had none. Example: the tablet's Wi-Fi stalls while the side menu reads the waiting orders; the read never
  answers, and the Kitchen count of the same round is never shown.
- `online-orders.ts`, `menu.ts`, `bills.ts`, `customers.ts`, `suppliers.ts`, `inventory.ts`, `expenses.ts`, `staff.ts`,
  `settings.ts`, `reports.ts`, `insights.ts`, `logs.ts`, `printers.ts`, `bookings.ts`, `corrections.ts`, `history.ts`,
  `shop-pc.ts`, `auth.ts`, `push.ts`, `customer.ts`, `admin.ts` — one file per area (each has its own README linked in
  [docs/INDEX.md](../../INDEX.md)).
- `text.ts` — `LocalText` (a name in the business's languages) and `pickText` (the user's language, else another).
- `supabase/` — the cloud versions: `services.ts` builds every service from the project's address and public key;
  `errors.ts` reads the database's code from a failure (`fn_raise` puts `{"code": …}` in the detail), OFFLINE when
  the request never left, else UNKNOWN (tested).
- Tests on real rows (NO DUMMY DATA RULE, CLAUDE.md section 0): `supabase/dev-server.int.ts` starts the real shop PC
  server in the test on the development shop PC database (`fasolya_dev`, built by `shop-pc/server/scripts/dev-setup.sh`)
  and logs in as Riva's or Adam's owner or waiter; a service test (`supabase/<area>.int.test.ts`) then makes its rows
  through the real functions, as the business would, and checks what the database answers. They run when
  `FASOLYA_DEV_DB_URL` and `FASOLYA_DEV_ADMIN_URL` are set (the lines dev-setup.sh prints) and are skipped otherwise.
  They take turns: `npm test` loads `supabase/db-turn.int.ts` in every test file, and a `*.int.test.ts` file waits for a lock
  on the development database until no other one runs (a run takes about 2 minutes). Why: they all work on Riva, and one file
  changing her for a moment broke another file in that moment. Example: one locked her shop PC for a second and 29 tests of
  another file were refused SYNC_LOCKDOWN. Two sessions running the tests at once take turns the same way.
  Why: a pretend service answered what its writer expected; moving Settings to real rows found answers it had wrong,
  e.g. the owner's login ends when they set a new POS password.
- The cloud-only parts (online orders, the customer app, push, approving a shop PC, the owner's sign-up and the staff login) are tested the same way on the
  development copy of the cloud database (`fasolya_dev_cloud`, built by `cloud/scripts/dev-setup.sh` from every cloud
  migration): `supabase/dev-cloud.int.ts` answers it at a Supabase project's paths with the real reads and calls as the
  login, the customer API's own code (`cloud/functions/customer-api/api.ts`) and the staff login's (`staff-login/login.ts`).
  Its one stand-in is the email code: a test cannot read a mailbox, so the code is kept for the test to type, and the
  login it gives passes through the database's own `custom_access_token_hook`. Run when `FASOLYA_DEV_CLOUD_URL` is set.
- No pretend versions (removed 2026-12-01): every service is tested on real rows as above. Why: moving Settings to real
  rows found the pretend one wrong three times (a first POS login without a password, a rate on the base currency, the
  owner's login ending when they set a new POS password).
- The staff app's `services.container.ts` picks the target from the browser's hostname (`isShopPcAddress`): on a shop PC's
  own address it points `supabaseServices` at `window.location.origin` (the `LocalServerAdapter` of CLAUDE.md section 5,
  since the shop PC answers Supabase paths); otherwise it uses the Supabase project from `.env` (`NEXT_PUBLIC_SUPABASE_URL`
  and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`), stopping with a clear message if missing. Nothing
  runs on pretend data (owner, 2026-11-27: "no more dummy data, use data from the database"; NO DUMMY DATA RULE).
  Why: a screen tried on pretend data hides what the real database answers (a missing function, a permission, empty
  tables).
- Test data for the development database: `scripts/dev-seed.sql` (a test business for an owner account made in the
  dev dashboard, its staff logins for the Staff tab, eight dishes, three test customers, three waiting orders) and `scripts/dev-new-order.sql` (one more
  order, to watch it arrive live). Every row is made through the database's functions with the person's login
  simulated, as the tests do. Never on production.
- `zone.ts` — the business's own time zone: `businessZone()` (set by the session at login), `startOfDay`, `zonedParts`,
  `zonedTime`, and the date and time fields (`dateField`, `timeField`, `fromFields`). Every staff screen shows times and
  counts "today" with it, never with the device's clock; `zone-guard.test.ts` fails on any page that uses the device's
  clock (the login page alone may, to suggest a new business's zone). Why: an owner in Toronto saw their Erbil
  restaurant's 10 pm bills on the wrong day.
