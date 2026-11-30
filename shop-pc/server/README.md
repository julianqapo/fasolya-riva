# The shop PC's server program (`shop-pc/server/`)

The program on the shop's computer (CLAUDE.md section 2, Local server jobs). It is Node.js beside PostgreSQL; the
installer (`shop-pc/installer/`, not built yet) puts both into one file the owner runs once.

## What it does today (hybrid mode)

It answers the same paths a Supabase project answers, so the staff app's Supabase adapter works unchanged on the shop
PC. Only the address changes (`apps/staff/services.container.ts`, `apps/staff/app/local-address.ts`).
Why: one adapter for the cloud and the shop PC means a screen never behaves differently in the shop. Example: a new
filter on the Bills screen works on both at once, with no second adapter to forget.

| Path | What it does | File |
|---|---|---|
| `POST /functions/v1/staff-login` | The POS login. `check_staff_password` runs as `fasolya_login` with the tablet's own address (LOGIN TRY LIMIT RULE). The answer is a 12-hour login signed with the local key (LOCAL LOGIN RULE, TOKEN SIGNING RULE). Only this PC's own business may log in. | `server.ts`, `key.ts` |
| `GET /rest/v1/<table>` | A table read: columns, joined rows by foreign key, the filters `eq neq gt gte lt lte like ilike is in not or`, `order`, `limit`, `offset`, a count and a single row. It runs as the staff member's login, so RLS limits it to their business. | `rest.ts`, `schema.ts` |
| `POST /rest/v1/rpc/<function>` | A function call, only for functions on the allow-list. Inputs are named and cast to the catalog's types; the answer is shaped like Supabase's. A failed call is written to the developer's error log afterwards, in its own transaction, without passwords, tokens, chat text, phones or addresses (WHO LOGS A FAILED ACTION). | `rpc.ts`, `allowlist.ts`, `errorlog.ts` |
| `/realtime/v1/websocket` | Live updates: Supabase Realtime's protocol (2.0.0), so the app's `postgres_changes` subscriptions work unchanged. One LISTEN connection hears the database's wake-up, which names the business, table and change of every write (`fn_sync_enqueue`, 0156). Each change goes only to tablets logged in to that business, and carries no row: the screen reads again through RLS. A channel may join before its login arrives; it hears nothing until then and is closed after 10 seconds without one. After the LISTEN connection is lost, every screen reads again. | `live.ts` |
| `GET /rest/v1/reservation_order_pending`, `GET /rest/v1/customer` | The two tables the staff app reads that exist only on the cloud (the waiting app orders, the customers' nicknames). Passed on to the cloud with this PC's device token, for this business only, with the cloud staff policies' own limits: no `online_orders` permission → no rows; a wish nobody gifted stays hidden; only the dish, the bill and its table may be joined. | `orders.ts`, `cloud.ts` |
| `POST /rest/v1/rpc/approve_online_order_cloud` | Approving or rejecting an app order, as the tablet asks in cloud mode. The PC does the hybrid steps itself (sql/RULES.md, Approval order): it reads the order from the cloud, puts the ticked lines on a bill here with `approve_online_order`, then tells the cloud with `set_pending_order_status`. An order the customer cancelled at that same second comes off the bill again. With no internet at step 2 the bill keeps the lines; the APPROVAL CHECK tells the cloud later. A reject is refused once the order is on a bill. One answer per order at a time. | `orders.ts` |
| (no path) | One Realtime subscription on the cloud for the waiting orders: each change reaches this business's screens as a live update. After each reconnection the screens read again and the APPROVAL CHECK runs, as it does every 5 minutes. | `orders.ts` (`keepOrdersLive`) |
| any other path | The staff app's built files. The PWA manifest and icons come from the business type's folder. | `static.ts` |

On start it runs the missing migrations meant for this server (`migrate.ts`), reads the catalog, and refuses to start
if an allow-listed function is missing.

## Safety, and why

- **Its database login can do nothing alone.** `fasolya_server` is NOINHERIT and a member of `authenticated`,
  `fasolya_login` and `fasolya_local_server` only (`setup.ts`). Every request switches to one of those roles inside its own transaction, with
  the login's claims set as Supabase sets them (`db.ts`, the JWT claims shim).
  - Why: a mistake in this program can never act with more than the logged-in person's rights.
  - Example: a bug that read the wrong table still meets RLS and the column grants, so it cannot read a password hash.
- **Every name a request uses is checked against the catalog first, and every value is a query parameter** (`rest.ts`,
  `rpc.ts`).
  - Why: names cannot be parameters in SQL, so an unchecked name is the one way to inject SQL.
  - Example: `select=id;drop table place` is refused with PGRST100 before any SQL is written.
- **Tables are never written.** POST, PATCH or DELETE on a table is refused with RPC_ONLY (RPC ONLY RULE).
- **The allow-list holds exactly the functions the staff app calls that exist here.** `allowlist.test.ts` reads the app's
  adapters, so a function the app starts calling fails here until it is added on purpose. Functions the server calls
  itself with values from the cloud (`approve_online_order`) are never on it.
- **Live updates never carry a row,** and never cross businesses (`live.ts`). Why: Postgres lets any session LISTEN
  to any channel, so the wake-up itself names only the business, table and change (0156).
- **On the cloud it is the business's server, nothing more** (`cloud.ts`). Its device token (login_kind 'server') reads
  only what the cloud's server policies give the active server of this business, and calls only the functions made for it.
  The tablet never sends an order's values: the PC reads them from the cloud (WHO MAY CALL IT).
  - Why: a waiter who could send the values could bill any dish to any customer.
  - Example: a forged "approve" with Sara's name and a 1,000 price is refused; the body may hold only the order and the
    unticked lines.
  - A cloud error never reaches the tablet as LOGIN_AGAIN, which would sign the waiter out: the PC's own login problems
    have their own codes (CLOUD_NOT_PAIRED, CLOUD_LOGIN_REFUSED, CLOUD_UNREACHABLE).
- **Only this PC's logins are accepted:** HS256 with the local key, inside 12 hours (`jwt.ts`). The database still
  refuses a login issued before a password change (STAFF TOKEN RULE).

## Running it while developing

```bash
npm run dev-setup -w @fasolya/shop-pc-server
```

This builds `fasolya_dev` on this computer only (DEVELOPMENT DATABASE RULE). It contains every local migration, the
made-up businesses Riva and Adam from `sql_test/01_two_businesses.sql`, and the server's database login. Then:

```bash
npm run build:staff
```

```bash
FASOLYA_DB_URL='postgres://fasolya_server:dev-only-server-login-password-2026@127.0.0.1:54329/fasolya_dev' FASOLYA_SLUG=riva FASOLYA_TYPE=restaurant npm run start:shop-pc
```

Open `http://riva.local.localhost:3400` and log in on the Staff tab as `riva` / `waiter` / `Waiter#2026`.

| Setting | What it is |
|---|---|
| `FASOLYA_DB_URL` | the server's own database login (required) |
| `FASOLYA_SLUG`, `FASOLYA_TYPE` | the one business this PC serves and its type (required; set at pairing later) |
| `FASOLYA_ADMIN_DB_URL` | the database owner's login; when set, missing migrations run at start |
| `FASOLYA_PORT` | default 3400 |
| `FASOLYA_APP_DIR` | the staff app's built files; default `apps/staff/out` |
| `FASOLYA_KEY_FILE` | the local key; default `shop-pc/server/.data/local-key` (made on first start, never in the repo) |
| `FASOLYA_CLOUD_URL`, `FASOLYA_CLOUD_KEY` | the Supabase project's address and publishable key; empty: not connected to the cloud, and app orders answer CLOUD_NOT_PAIRED |
| `FASOLYA_CLOUD_TOKEN_FILE` | this PC's device token; default `shop-pc/server/.data/cloud-token`. Pairing writes it (not built yet), so for now app orders work only against a pretend cloud in the tests |

## Tests

`node --test shop-pc/server/src/*.test.ts` runs as part of `npm test`.
`server.int.test.ts` runs the whole server against `fasolya_dev`: logins, isolation between Riva and Adam, refusals, a
retry, and a write that reaches `sync_queue`. `orders.int.test.ts` runs the app orders the same way, with a pretend
cloud that keeps the waiting orders as the real one does: approve, reject, part of an order, a customer cancelling at the
same second, the internet dropping between the two steps, the APPROVAL CHECK, the reads. Both run when `FASOLYA_DEV_DB_URL` and `FASOLYA_DEV_ADMIN_URL` (the
database owner's login) are set, and are skipped otherwise.

## Not built yet, in this order

1. **The rest of the cloud's parts in hybrid.**
   - The functions in `CLOUD_ONLY_FUNCTIONS`.
   - Product photos.
   - A customer's "wants bill" (pending-issues.md), and the screen for an app order cancelled after it went on a bill
     (pending-issues.md; the APPROVAL CHECK already finds it).

   Until then those answer CLOUD_ONLY. (Online orders: built 2026-11-30, above.)
2. Printing.
3. The sync worker and the SYNC BARRIER.
4. Cloud mode, where the server passes everything on to the cloud.
5. Pairing and the first download from the cloud (LOCAL START RULE).
6. HTTPS for `<slug>.local.fasolya.com`.
7. Emergency mode with the announced name (CLAUDE.md section 2, Local address and HTTPS).
8. The installer.
