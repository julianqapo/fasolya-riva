# Database attack test — report

What this is: the results of the security, integrity and privacy tests of the database (`sql_test/attack/`), run on
2026-11-22 against a fresh cloud build (`sql_test/run.sh cloud`). Storage, Realtime and roles were also checked on the
development Supabase project (`fasolya`, `ujnhhywkyiucczmmgtto`). How to run: `sql_test/README.md`.

## 1. Summary

| Category | What is attacked | Tests | Open bugs |
|---|---|---|---|
| A | Business isolation (four businesses with the same ids) | 86 | 0 |
| B | A customer reaching another customer's rows | 37 | 0 |
| C | Privilege escalation (permission matrix, granting, owner, suspended staff, token hook, servers) | 1,489 | 0 |
| D | Anonymous access (every function, table, sequence) | 262 | 0 |
| E | Skipping the functions (direct writes, session flags, hard deletes) | 323 | 1 (#11) |
| F | Values only the database may decide (prices, rates, business, customer) | 12 | 1 (#1) |
| G | Bad inputs (NaN, huge, NULL, broken claims, names, SQL text, JSON, sizes) | 244 | 11 (#1, #9, #12) |
| H | Stock (never below 0, earliest expiry first, undo once) | 31 | 0 |
| I | Orders and app checkout (approval once, steps, discounts, closed bills) | 34 | 0 |
| J | Bookings | 12 | 0 |
| K | Payments, refunds, debts, request keys, invoice numbers | 34 | 0 |
| L | Deletion and history (soft delete, account deletion, closing a business) | 34 | 2 (#7, #8) |
| M | Consistency (a failure halfway saves nothing; the nightly finder finds no drift) | 7 | 0 |
| N | Privacy (people lists, logs, error log, reports) | 28 | 7 (#2, #3) |
| P | Function safety (search_path, owners, EXECUTE grants, CREATE rights) | 418 | 0 |
| Q | Mode switch, sync push, printing | 26 | 1 (#13) |
| other | RLS on every table, stock and bill invariants, setup checks | 56 | 0 |
| **All** | | **3,133** | **23 tests, 12 problems** |

Concurrency (`concurrency.sh`): 11 races, all pass. Two approvals of one order, two bills on one table, two deposit bills,
two full refunds, two payments of the last debt, the same request key at once, a cost correction during a sale, payments
with change in two currencies (no deadlock), two gifters, two sign-ups with one link name, a permission given during a
suspension.

Fixed during this work (migrations 0031–0034, already applied to the dev project):
- 0031: the read-only guard of a hybrid business's cloud copy did nothing on hosted Supabase (`app.origin` cannot be set
  there). Example: a waiter on `restaurant.fasolya.com` could add a sale that the local server never sees.
- 0032: Supabase's own `rls_auto_enable` function was in the database but not in `sql/`.
- 0033, 0034: a sync push could not run on hosted Supabase (it is not allowed to turn triggers off). Example: Riva's PC
  pushes a 15,000 sale; the cloud refused it, and with triggers on it would have counted the sale twice.

## 2. Open problems (expected failures)

Each is a pgTAP TODO test in the file named. None changes another business's data; all are inside one business or need
a login that only our own programs have.

| # | Problem | Kind | Severity | Test |
|---|---|---|---|---|
| 1 | NaN quantity passes the "> 0" checks | Bug | High | 05 |
| 2 | `view_reports` is never checked | Missing safeguard, owner decision | Medium | 09 |
| 3 | People list and chat work at clinics and hotels | Bug (CUSTOMER CHAT RULE) | High | 09 |
| 4 | Staff login is matched by email `{user}@{slug}.invalid` only | Depends on Auth settings | High if misconfigured | outside |
| 5 | Storage: no bucket in the migrations; any staff member can replace photos | Missing safeguard | Medium | dev check |
| 6 | Realtime publication is empty and not in the migrations | Gap | Medium | dev check |
| 7 | `save_push_subscription` works for a deleted account | Bug | Low | 08 |
| 8 | A gifted wish of a deleted account stays waiting | Bug | Low | 08 |
| 9 | No limit on checkout lines, note size or waiting takeaway orders | Missing safeguard, owner decision | Medium | 05 |
| 10 | A local PC can push order rows with any customer id (customers see them) | Note (same root as pending-issues #1) | Low | — |
| 11 | `app.reconcile` (drawer guard skip) is a plain session setting | Missing safeguard | Low | 04 |
| 12 | No upper limit on money amounts | Missing safeguard | Low | 05 |
| 13 | `switch_step('hybrid_started')` is accepted before the cloud was frozen | Missing safeguard | Medium | 10 |
| 14 | Two sign-ups with one link name: the loser gets raw error 23505, not SLUG_TAKEN | Bug (ERROR LAYERS RULE) | Low | concurrency |

**#1 NaN.** Postgres orders NaN above every number, so `quantity <= 0` is false for it. Accepted today by `record_damage`,
`record_write_off`, `record_consumption` and `checkout_order` (and `set_exchange_rate` for the rate). Example: a staff
member records damage of NaN cans; the batch's stock becomes NaN; NaN counts as "enough", so 50,000 cans are then sold
from 10. Fix: a CHECK `<> 'NaN'` on every numeric quantity and rate column, plus INVALID_VALUE in the input checks.

**#2 view_reports.** A waiter with only `take_orders` reads the drawer (`business_summary`), expenses, invoices and
supplier totals through the REST API. Fix: the owner decides which tables need `view_reports`; their SELECT policies
then check it.

**#3 Restaurant only.** `create_gift_wish` checks the type; `list_people_here`, `request_chat`, `answer_chat`,
`send_chat_message` and `block_customer` do not. Example: a clinic patient who scanned the room's code sees the nicknames
and room numbers of the other patients. Fix: the same restaurant check in those five (CHAT_UNAVAILABLE).

**#4 Staff login by email.** If Supabase Auth lets someone sign up with, or change their email to,
`waiter@riva.invalid`, the token hook gives them the waiter's claims. Fix: a "before user created" auth hook and an
email-change rule that refuse `.invalid` addresses unless the staff-account function creates them. Test in Auth settings.

**#5 Storage.** On dev: no `products` bucket exists (so no size or type limit), and the write policies allow any active
staff member of the business (and its server), not only `manage_menu`. Any logged-in user can read every business's
photos (menu photos, so low). Fix: create the bucket with size and MIME limits in a migration; the write policies check
`manage_menu`.

**#6 Realtime.** The `supabase_realtime` publication on dev holds no table, though the local server watches
`reservation_order_pending` and chat messages arrive live. Fix: a migration adds the tables the design relies on.

**#7, #8 Deleted account.** A deleted customer can still save a push subscription (#7). A wish that someone already gifted
stays `pending` after the wisher deletes the account (#8), so staff can still approve a gift for a person who left.
Fix: `save_push_subscription` checks `is_deleted`; `delete_customer_account` cancels the wisher's gifted wishes too.

**#9 Limits.** One checkout of 2,000 lines, or a 1 MB note, is accepted; any customer can send unlimited takeaway orders
to any business (each one a push to staff). Fix (owner decides the numbers): at most N lines, N characters per note, N
waiting orders per customer per business.

**#11 app.reconcile.** The drawer guard lets a lower drawer through when `app.reconcile = 'on'`, and any SQL session can
set that. Not reachable through the REST API or the local server's allow-list, only with a direct SQL login. Fix: the
nightly fix marks its own transaction in a way a login cannot (e.g. a row in a table only the function role writes).

**#12 Amounts.** A 9,223,372,036,854,775,807 IQD payment on a 1,500 bill is saved (overpaying an open bill is allowed by
the OPEN BILL RULE). The drawer is then at the bigint maximum, and every later cash payment in that currency fails with an
overflow until the typo is cancelled. Fix: a CHECK of at most 10^15 on money amounts and prices.

**#13 Mode switch.** `hybrid_started` clears the switch request even when `freeze_for_hybrid` never ran, so the local
server works as hybrid while the cloud still takes writes: two places take orders for one business. Only our own server
program can call it, so only a bug in that program triggers it. Fix: `hybrid_started` requires `sync_type = 'hybrid'`.

**#14 Sign-up race.** Two owners pick the same link name in the same second: one business is made (correct), and the
other gets the UNIQUE rule's raw error instead of SLUG_TAKEN, so the app shows a generic message. Fix: catch
`unique_violation` in `register_business` and raise SLUG_TAKEN / EMAIL_TAKEN.

## 3. Coverage

Covered in the database: every granted function against every kind of login (13 logins × 109 functions); every table,
sequence and function in `public` against `anon` and `authenticated`; every business table read across businesses;
every quantity input with 0, −1, NULL, NaN, −Infinity and 10^15; every function with all-NULL arguments; the four session
flags a login could set (`session_replication_role`, `app.sync_push`, `app.reconcile`, `app.origin`); every foreign key's
ON DELETE rule; the owner and `search_path` of every function.

Not covered here:
- Hotels, clinics and retailers have no screens of their own yet, so only the shared functions are tested for them.
- The local server's database (lockdown, replaced server writes, Q03) is covered by `sql_test/70_sync.sql`, not here.
- The tests run as the `authenticated` role with claims set by hand; the real token comes from Supabase Auth (section 4).
- Error message wording (N02) is checked for one case only: another business's row answers exactly like a missing one.
- Long-running load (thousands of bills, the nightly job's duration) is not tested.

Not bugs (checked against the rules while testing): paying more than an open bill (OPEN BILL RULE); a booking made in the
past (no rule forbids it); arriving at a taken table without a deposit bill (the table is checked when its bill opens); a
currency with an exchange rate counts as "in use"; a raw cast error for impossible claims (claims are signed).

## 4. Must be tested outside the database

- Supabase Auth: confirm email ON, secure email change ON, anonymous sign-ins OFF, the token hook enabled, JWT expiry,
  `.invalid` addresses refused at sign-up and email change (#4).
- Edge Functions: the customer write API, staff account create / password / username change in step with `update_staff`,
  deleting the Auth user on account deletion, device tokens, DNS TXT records only for the device's own name, push sending.
- The service_role / secret key is in neither app bundle nor the local server.
- Realtime channel authorization (postgres_changes follow RLS; broadcast and presence need `realtime.messages` policies).
- The storage bucket's public flag and limits (#5).
- PostgREST max rows; statement_timeout (on dev: 8 s for `authenticated`, 3 s for `anon`, set by Supabase, not by a
  migration).
- The local server's JWT shim and its RPC allow-list; the installer's roles and passwords.
- Backups and point-in-time restore; Web Push endpoints.
