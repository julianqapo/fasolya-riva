# Database tests

`sql_test/run.sh local` or `sql_test/run.sh cloud` drops and builds a throwaway database called `fasolya_test`
from every migration meant for that server (in number order, recorded in `schema_migration` like the real
runner), then runs every test file in order, then `concurrency.sh`. It refuses to run unless `PGHOST` is this
computer (DEVELOPMENT DATABASE RULE, CLAUDE.md section 4): tests never touch a real database.
Needs `psql`; connection from the usual `PG*` variables (default 127.0.0.1:54329, user postgres).

Every test runs on data of **two businesses that use the same ids** (`01_two_businesses.sql`), so a missing
`id_business` anywhere shows up (CLAUDE.md, Build order step 1).

| Attack (original request) | Where it is tested | What must happen |
|---|---|---|
| Reading or changing another business's data | `10_bill_flow.sql` (Adam's waiter on Riva's bill), `50_cloud_customers.sql` (staff of another business, customers' own rows), `60_nightly_jobs.sql`, `70_sync.sql` (a pushed row of another business) | `NOT_FOUND`, 0 rows, `SYNC_WRONG_BUSINESS` |
| Staff doing an owner-only or permission-only action | `10_bill_flow.sql`, `20_stock_flow.sql`, `30_settings.sql` (GRANT LIMIT RULE, owner-only staff and rates, a suspended login) | `NO_PERMISSION`, `PERMISSION_NOT_HELD`, `ADMIN_LOCKED`, `STAFF_INACTIVE` |
| Sending a fake price or total | `10_bill_flow.sql` (no function takes a price; writing a table directly) | function does not exist (42883), permission denied (42501) |
| Two orders for the last unit at the same moment | `concurrency.sh` (two real sessions) | one sale; the other waits and gets `INSUFFICIENT_STOCK` |
| Submitting the same order twice | `10_bill_flow.sql` (same request key returns the first result; same key with other values) | nothing saved twice; `REQUEST_KEY_REUSED` |
| Calling a function as an anonymous user | `80_anonymous.sql` | permission denied (42501) for every function and table |

Other files: `20_stock_flow.sql` (invoices, batches, corrections), `40_corrections.sql` (MONEY BACK, returns,
refunds, correcting a payment, expenses, tips, booking deposits), `50_cloud_customers.sql` (sign-up, QR join,
checkout, approval, gift wishes, chat and blocks, account deletion), `60_nightly_jobs.sql` (full recount),
`55_subscription.sql` (SUBSCRIPTION RULE: the free month at sign-up on the cloud; the local server needs no paid time), `70_sync.sql` (pushes, retries, id collisions, forged rows, replaced server, the cloud's sync position; on the local
server: rows sent again after a cloud restore, SYNC POSITION RULE, and an app order approved only at the price shown,
SHOWN PRICE RULE). `50` runs on the cloud only; `70` has a part for each server.

Attack suite (`sql_test/attack/`, pgTAP): `attack/run.sh` runs every file on the throwaway `fasolya_test` (build it first
with `run.sh cloud`); `attack/run.sh dev` runs it on the development Supabase project only (refuses any other; pass file
names to run a subset, as `.github/workflows/dev-database.yml` does for the 7 Supabase-specific and catalog files
`09`, `11`, `19`, `20`, `40`, `51`, `53` after running the full suite on a throwaway database). Each file
loads `_setup.sql` (helpers + four businesses with the same ids) inside one `REPEATABLE READ` transaction (set by
`run.sh` on `BEGIN;`, so concurrent background writes on the shared dev database never trip `atk.fp()` with
`(DATA CHANGED)`) that ends with ROLLBACK, so no
database keeps a test row. Every admin file (118 to 125) first calls `atk.admin_fresh()`: inside that transaction, the
admin tables as a new database has them (support@fasolya.com not signed in, no other admin, address, device or alert).
Why: the team really uses the admin app on the development database. Example: once the owner signed in there, every admin
file got NO_PERMISSION at its first step (2026-12-20). A known open bug is a pgTAP TODO test: it is reported, not counted as a failure, and shows as
"now passing" once it is fixed (then remove its TODO). Files, by attack category (letters as in `attack/REPORT.md`):
`00_permission_matrix.sql` every granted function × every kind of login (C, D); `01_tenant_isolation.sql` another
business's ids (A); `02_customer_ownership.sql` another customer's rows (B); `03_privilege_escalation.sql` granting, the
owner's row, suspended staff, closed businesses, the token hook, replaced servers (C); `04_direct_writes_and_functions.sql`
direct table writes, anon, session flags, owners, search_path, ON DELETE rules, from the catalog (D, E, P, L05);
`05_input_abuse.sql` bad quantities (NaN), amounts, NULLs, claims, names, SQL text, sizes (F, G); `06_stock.sql` (H);
`07_orders_and_payments.sql` (I, K); `08_bookings_and_deletion.sql` (J, L); `09_privacy.sql` (N);
`10_modes_and_consistency.sql` mode switch, push batches, printing, a failure halfway (M, Q); `11_input_list.sql` the one list of every input of every function a login can call, with its kind; a new or renamed input fails until it is listed (F06, ATTACK TEST RULE); `17_sync_lock_guard.sql` a
hybrid business's cloud copy is read-only, also when `app.origin` is empty (hosted Supabase); `18_sync_push.sql` a sync push
is saved exactly as sent (no total counted twice) and no login can use the skip. `19_staff_login.sql` the POS login check (LOGIN TRY LIMIT RULE: who may call it, a guessing
address blocked, the person elsewhere not), weak passwords (STAFF PASSWORD RULE), the owner's dangerous actions
(OWNER REAUTH RULE) and old logins after a password change (STAFF TOKEN RULE). `20_photo_storage.sql` the photo bucket: private,
WebP only, 1 MB at most, its four policies (Supabase only: skipped on the local test database).
`21_debt_confirmation.sql` the customer confirms or denies every debt on their account (DEBT CONFIRMATION RULE): who
answers and reads, a no-app customer, a debt pushed from the shop's PC, a retry, a final answer, the books unchanged.
`41_live_updates.sql` the local live-update wake-up (0156) names the table, never the row; it is the only NOTIFY.
`43_pairing.sql` the signing function's PC check (0159, 0213, SHOP PC SECRET RULE): the active PC gets its business from its secret alone, the waiting one waits, anything else the same "not active"; nobody can be that PC with its id from the Log, from another machine with a staff login, or for a second business; the secret is in no row; only fasolya_login may ask; the owner's Shop PC card, owner only.
`44_download.sql` the first copy (0160): the active PC only, only while frozen, only its business, only tables of the list, the hashes to nobody else; the sync worker's functions (0161) absent on the cloud (tested locally in 70_sync.sql).
`42_shop_pc_online_orders.sql` the shop PC's cloud login reads the nicknames of its own business's customers only, never a name or an email, nothing once replaced (0157); list_app_order_lines is not on the cloud (0158; its local test is in 70_sync.sql).
`40_local_server_error_log.sql` who may write the developer's error log (WHO LOGS A FAILED ACTION, 0154–0155): the shop PC program's role on its own database only, never a login, with a catalog guard.
`23_subscription.sql` SUBSCRIPTION RULE: payments (one month each, a message sent twice, a wrong amount), only the billing role pays, the months append-only, an unpaid business refused by each function and by each table, what still works, an unpaid hybrid push, and the S20 guard that every table is guarded or listed. `22_database_gate.sql` DATABASE IS THE GATE RULE: each table rule tried with a bad row written straight into the
table, past its function (overlapping bookings, look-alike supplier emails, and every rule added after the audit). Every file ends with the nightly
check's own finder (`atk.drift()`), added by `attack/run.sh` just before its `finish()`: no stored total may differ from its
rows (sql/RULES.md: STORED TOTALS CHECK). Why: tests that checked only the rows passed while `business_customer.debt` was
wrong. A file that pushes money rows alone by sync sends the shop PC's totals after them (`atk.push_totals`). `attack/concurrency.sh`: the races between
two real sessions, on a copy of `fasolya_test` that it makes and drops. Needs pgTAP installed in the local Postgres.
