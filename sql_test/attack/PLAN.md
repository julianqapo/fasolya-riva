# Attack plan, round 2 (Step 1: plan only, no test code)

Written 2026-11-22, for the owner's approval before any test is written. Read with [REPORT.md](REPORT.md)
(round 1: 3,167 tests and 11 races, all passing after migrations 0031–0045).

## 0. Where this round starts

Round 1 already covers categories A–Q with four businesses that use the same ids, one of each type
(901 restaurant, 902 clinic, 903 retailer, 904 hotel), each with an owner, staff with and without
permissions, a suspended and a removed staff member, two customers seated, a supplier, batches, bills,
a booking. That is more than the "three tenants" asked for, so the seed is reused, not rebuilt.

This round does three things:
1. writes down the full inventory, permission matrix and state machines (sections 2–4), so every
   test can be traced to a rule;
2. adds the scenarios round 1 did not have (section 5, ids `R2-…`), including the 6 new races;
3. reports what I found while reading (section 6): one file that disagrees with its migration, one
   missing check, and several gaps that need your decision.

The prompt's actors and features that this design does not have are listed in 6.3, not tested.

## 1. Actors (logins) in this design

| Login | How it gets its claims | Notes |
|---|---|---|
| anon | no token | Has no table and no function at all (round 1, D). There is no public storefront: even `get_menu` needs a customer login. |
| customer | Supabase Auth, `sub` only | `fn_customer_login`: refused if the token has `id_staff` or `login_kind`, or the account is deleted. |
| deleted customer | old token | Refused by every customer function (0042). |
| owner | Supabase Auth; `custom_access_token_hook` adds `id_business`, `id_staff` by matching `business.email` | Holds every permission. Owner-only functions: `p_owner_only`. |
| staff (permission X) | token signed by the cloud's signing function, or the local server in hybrid mode (TOKEN SIGNING RULE) | 22 permission codes (2.1). "nobody" = no permission. |
| suspended / removed staff | old token | `STAFF_INACTIVE` on every call; no rows through RLS. |
| staff of a closed business | old token | Writes refused (`BUSINESS_CLOSED`); reads: see gap G9. |
| sync account (`login_kind = sync`) | token from pairing, given for the PC's secret (SHOP PC SECRET RULE) | `apply_sync_batch` only. |
| local server (`login_kind = server`) | device token | `fn_server_login`: refused unless `id_local_server` = the active one. |
| replaced server | old device token | `SERVER_REPLACED`. |
| `fasolya_local_server` (local DB role) | the server program itself | `mark_lines_printed`, `approve_online_order`, `cleanup_sync_queue`, `requeue_after_cloud_restore`, `erase_customer_delivery_data`, and the sync/print/photo/online-payment helpers; every one runs with its own rights (Q12, 0128). The nightly job and its helpers run as the database owner only (0442). Not a login. |
| platform admin, supplier, manager, location-limited staff | **do not exist** | See 6.3. |

## 2. Action inventory and permission matrix

Columns: who is ALLOWED. Everyone not listed is DENIED. Always denied, for every row: anon, a login of
another business (answer `NOT_FOUND`, same as a missing id), suspended/removed staff (`STAFF_INACTIVE`),
a closed business (`BUSINESS_CLOSED`), and on the cloud copy of a hybrid business every staff write
(`HYBRID_READ_ONLY`). `[K]` = takes a request key (same key + same inputs returns the first result).

### 2.1 Staff permission codes

`take_orders, take_payment, give_discount (retired, 0262: nothing checks it), cancel_order_line, cancel_payment, write_off_bill (retired, 0261: nothing checks it), corrections,
online_orders, manage_customers, manage_menu, manage_places, manage_printers, receive_stock, pay_suppliers,
cancel_supplier_payment, stock_loss, expenses, cancel_expense, cash_drawer, cancel_cash_drawer,
view_reports, grant_permissions`. The owner holds all of them.

### 2.2 Staff and owner actions (both servers unless marked "cloud")

| Entity | Action | Function | Staff needs | Extra conditions (state checks) | Source |
|---|---|---|---|---|---|
| Business | sign up | register_business (cloud) | any confirmed Supabase user without staff claims | type from the address, slug format and reserved list, email from the login | BUSINESS REGISTRATION RULE, SLUG RULE |
| | close for good | close_business (cloud) | owner | cloud mode only | CLOSED BUSINESS RULE |
| | ask for a mode switch / go back | request_mode_switch, go_back_to_cloud (cloud) | owner | owner POS login set for hybrid | CLOUD FIRST, SWITCH rules |
| | ask to connect a new PC / answer it | request_local_server (cloud) / approve_local_server, reject_local_server (cloud) | any staff / owner | the PC only waits; approving switches the old server off | ONE ACTIVE SERVER RULE, SERVER APPROVAL RULE, SHOP PC SECRET RULE |
| Staff | add / change / suspend / remove | add_staff, update_staff | owner | owner row never changed (`ADMIN_LOCKED`), username free | OWNER ROW RULE |
| | give / take a permission | set_staff_permission | grant_permissions | only a permission the caller holds (`PERMISSION_NOT_HELD`); not the owner row | GRANT LIMIT RULE |
| | owner's POS login | set_owner_pos_login | owner | | LOCAL LOGIN RULE |
| | own theme | set_my_theme | any active staff | | CLAUDE.md 6 |
| Currency | add / change / delete | add_currency, update_currency, delete_currency | owner | base locked once used; delete only unused | BASE CURRENCY CHANGE RULE |
| | exchange rate | set_exchange_rate | owner | rate > 0, finite | EXCHANGE RATE RULE |
| Menu, product | create / update menu, product | create_menu [K], update_menu, create_product [K], update_product | manage_menu | unit / prepared flag locked once used (`PRODUCT_LOCKED`) | MISSING FUNCTION RULE |
| | price, prep cost | set_product_price, set_product_prep_cost | manage_menu | ≥ 0 | LINE PRICE RULE |
| | photos | add_product_image, mark_product_image_uploaded (cloud), delete_product_image | manage_menu | max 3, path built by the DB, file must exist | PHOTO PATH RULE |
| | quick notes | add_shortcut_order, remove_shortcut_order | manage_menu | | |
| Place | create / update | create_place [K], update_place | manage_places | | |
| Printer | name, change, forget a printer; set / remove its sections | set_printer, remove_printer, set_menu_printer, remove_menu_printer | manage_printers | | |
| Supplier | create / update | create_supplier [K], update_supplier | receive_stock | email free | |
| Invoice (purchase) | create | create_invoice [K] | receive_stock | number by trigger only | INVOICE NUMBER RULE |
| | discount | set_discount / remove_discount (invoice) | receive_stock | overpay still checked | DISCOUNT |
| | pay / refund / write off | record_invoice_payment [K] | pay_suppliers | `OVERPAY` (except advance payment), `REFUND_TOO_BIG` | INVOICE SETTLEMENT RULE |
| | cancel a supplier payment | cancel_invoice_transaction | cancel_supplier_payment | once; not a reversal | REVERSAL RULE |
| Batch (stock) | receive | receive_stock [K] | receive_stock | not a prepared product, total ≥ 0, quantity > 0; the invoice matches the supplier's total | BATCH TOTAL RULE |
| | correct | correct_batch | receive_stock | not below what left (`BATCH_TOO_SMALL`), `BATCH_BUSY`, `OVERPAY`, expiry 2000–2199 (`EXPIRY_INVALID`) | BATCH CORRECTION RULE |
| | delete unused | delete_unused_batch | receive_stock | no movement | SOFT-DELETE RULE |
| | damage / write-off / return / consumption | record_damage, record_write_off, record_return_to_supplier, record_consumption [K] | stock_loss | that batch holds enough; return only on a purchase batch | WRITE-FLOW RULE |
| | cancel a movement | cancel_movement | stock_loss | not a sold movement (`MOVEMENT_LINKED`), once; a wasted or broken damage can be undone | |
| Bill | open | open_bill | take_orders | place free and available; no delivery type | |
| | send the chosen items | send_order [K] | take_orders | a list of items; for each: bill open, product active, price and cost set, stock enough (FEFO); one refused item saves nothing | SEND ORDER RULE, LINE PRICE RULE, FEFO |
| | kitchen ready | set_line_done | take_orders | active line (see G2) | |
| | cancel a line | cancel_order_line | cancel_order_line | parent only, once | WASTED LINE RULE |
| | discount | set_discount / remove_discount (bill) | corrections (0262) | bill open; percent 1–100 | DISCOUNT |
| | payment (change, tip) | record_payment [K] | take_payment | rate exists; drawer of change ≥ 0 | CHANGE GIVEN BACK, TIP RULE |
| | close | close_bill [K] | take_payment (+ corrections for a write-off, 0261) | settled exactly; debt only on an active customer; on one with the app only from the request they confirmed, for this bill and amount; takeaway not 'preparing' | CLOSED BILL BALANCE, DEBT CONFIRMED FIRST |
| | cancel a payment | cancel_transaction | cancel_payment | once; change goes with its payment | REVERSAL RULE |
| | correct a payment | correct_transaction [K] | corrections (its write-off too, 0261) | | CORRECTIONS |
| | return items / refund closed bill | return_items [K], refund_bill [K] | corrections | MONEY BACK order; an open bill's return gives no money back | MONEY BACK, OPEN BILL RULE |
| Customer debt | find / create / update customer | find_or_create_business_customer, update_business_customer | manage_customers | app customers link through confirmed debt requests (fn_close_debt); remove only without debt | DEBT RULE |
| | pay back | record_debt_payment [K] | take_payment | ≤ open debt of that bill; cash change < money handed over (0258) | BILL DEBT RULE, CHANGE GIVEN BACK RULE |
| | forgive | write_off_debt [K] | corrections | ≤ open debt of that bill | |
| Online order | approve | approve_online_order_cloud (cloud) | online_orders | every line still pending; gift has a gifter | WHO MAY CALL IT |
| | next step | set_order_status | online_orders | next step only; not preparing / cancelled | ORDER TRACKING |
| | cancel approved order | cancel_online_order | online_orders | preparing or done; refund first | |
| Booking | create / update | create_booking [K], update_booking | take_orders | update only while pending | NAMING, BOOKING DEPOSIT |
| | deposit bill | open_booking_bill | take_orders | pending | |
| | arrived | mark_booking_arrived | take_orders | pending; place free and available | |
| | cancel / no-show | cancel_booking | take_orders | pending; deposit bill closed | |
| Money (drawer) | money in / out, tip payout | record_add_take_money [K] | cash_drawer | drawer ≥ 0 (cash), tips ≥ 0; non-tip cash only (0444) | TIP RULE |
| | cancel | cancel_add_take_money | cancel_cash_drawer | | |
| Expense | type create / update | create_expenditure_type [K], update_expenditure_type | expenses | | |
| | record / cancel | record_expenditure [K], cancel_expenditure | expenses / cancel_expense | drawer ≥ 0 for cash | |
| Push | save / remove subscription | save_push_subscription, remove_push_subscription (cloud) | p_app 'staff': any active staff; p_app 'customer': any customer login, the owner's email login too (ONE LOGIN TWO APPS RULE, L10) | own rows | CLAUDE.md 8 |
| Reads | every business table | SELECT through RLS | active staff; money tables need a money permission | FINANCE READ RULE | |

### 2.3 Customer actions (cloud only; `id_customer` always from the login)

| Action | Function | Conditions |
|---|---|---|
| account | register_customer, update_my_profile, delete_customer_account | delete refused with an unfinished delivery/takeaway (`ORDER_ACTIVE`) |
| saved phone / address | add_contact, remove_contact, add_location, remove_location | own rows only; the address's city from the city list |
| find a business, menu | get_business, get_menu | any customer, and a visitor who is not signed in (anon, 0119) |
| search, pins | search_businesses, add_favourite_business, remove_favourite_business | signed-in customers; open businesses only; own pins only (25_business_directory.sql) |
| join / leave a table | join_reservation, leave_table | right join token, bill open |
| own bill | get_my_bill | open join on an open bill |
| order | checkout_order [K] | on_site needs an open join (`NOT_SEATED`); own phone/address; active products |
| cancel waiting order | cancel_pending_order | still pending; a gifted wish cannot be cancelled |
| own orders | list_my_orders | own rows |
| gift wishes | create_gift_wish, list_gift_wishes, gift_wish | restaurant; nickname; seated; one open wish; one gift per month |
| people and chat | list_people_here, request_chat, answer_chat, send_chat_message, set_chat_key, block_customer, unblock_customer, list_my_blocks | restaurant; seated; no block either way; picked by join number; locked on the phone only (0298) |

### 2.4 Local server and sync account actions (cloud)

| Action | Function | Login |
|---|---|---|
| push queued rows | apply_sync_batch | sync account of this business, active server |
| mode-switch steps | switch_step | server, active |
| online order status (hybrid) | set_pending_order_status | server, active, business hybrid (0078, Q10), not approving during mode switch (0443) |
| print marks (cloud mode) | mark_lines_printed_cloud | server, active |
| debt check | read_bill_debts | server, active |
| debt requests for a tablet | list_bill_debts_server, ask_debt_server, remove_debt_request_server | server, active (the PC checked take_payment) |
| account-deletion list | list_deleted_customers | server, own business |
| error log push | push_system_errors | server, active |

Internal (never granted, checked in round 1, P): fn_place_order_line, approve_online_order (cloud),
discharge_reservation, every trigger function, reconcile/snapshot jobs, log_system_error, expire_waiting_orders,
run_cloud_hourly_jobs, custom_access_token_hook (supabase_auth_admin only).

## 3. State machines (every transition not listed is forbidden)

| Entity | States | Allowed transitions (by) |
|---|---|---|
| Bill (reservation) | open → closed | close_bill only; never reopened. is_paid is derived, never written. Closed bill changes only by correct_transaction, return_items, refund_bill, write_off_debt, and must end balanced. |
| Order line | active → cancelled (put back / wasted); is_done false ↔ true; is_printed false → true | cancel once, parent only; is_printed only by the print worker; close_bill sets is_done |
| Money row (4 ledgers) | saved → cancelled (one reversal row) | reversal of a reversal refused; change row only with its payment |
| Stock movement | saved → reversed | sold movements only through the line cancel |
| Booking | pending → arrived / cancelled / no_show | update only while pending; cancel only with the deposit bill closed |
| App order (pending row) | pending → approved / rejected / cancelled (customer) / expired (30 min job, bill closed, account deleted, its customer left the table: 0098) | approve only from pending; reject refused once on a bill |
| Gift wish | open → gifted (one gifter) → approved / rejected / expired; gifted → open again (gifter's bill closed) | wisher cancels only while open |
| Delivery / takeaway | preparing → done → shipping → delivered (delivery); done → picked_up (takeaway); preparing/done → cancelled | 'preparing' only by approval, 'cancelled' only by cancel_online_order; close_bill finishes it |
| Join | open → ended | only the customer, joining elsewhere, or the bill closing |
| Chat | requested → accepted / declined; deleted when either leaves or blocks | |
| Staff | active ↔ suspended; → removed | owner row never |
| Permission | on ↔ off | |
| Currency | added → deleted (unused, not base) | base locked once used |
| Business mode | cloud → (request, freeze, start) hybrid → (barrier) cloud; go back while switching | |
| Business | open → closed | final |
| Local server | active → replaced | final |
| Customer account | active → deleted | final |
| Photo | not uploaded → uploaded | only after the file exists |

## 4. What round 1 already proves (not repeated)

Every granted function × 13 logins; every table/sequence/function for anon and authenticated; every
business table read across businesses; direct writes and the four session flags; every ON DELETE rule;
every quantity and amount with 0, −1, NULL, NaN, −Infinity, 10^15; all-NULL calls; owners and search_path;
11 races. Details: REPORT.md section 3.

## 5. New attack scenarios (round 2)

Severity = what happens if the attack works. "Expect" = what must happen today. **TODO** = I expect the
test to fail against the current migrations (a real gap; it stays a pgTAP TODO until you decide).

| ID | Cat. | Attacker | Action | Expect | Sev. |
|---|---|---|---|---|---|
| R2-A1 | A | staff 901 | read `reservation` joined to `reservation_order`, `reservation_transaction`, `booking` (what PostgREST embedding runs) | only 901 rows in every joined table | High |
| R2-A2 | A | staff 901 | every function that takes an id, called with an id that exists only in 902 vs an id that exists nowhere | same code AND same message text (generated from the catalog, all functions) | Med |
| R2-A3 | A | staff 901 (take_payment) | `ask_debt` with 902's join id (supersedes dropped `find_or_create_app_business_customer`, 0440) | NOT_FOUND, nothing saved | High |
| R2-A4 | A | customer | get_menu(902) | only name, price, section, photos, available flag: no cost, no item_left, no supplier | Med |
| R2-B1 | B | customer who left | get_my_bill after leave_table; rejoin with the old token | NULL; rejoin works while the bill is open (by design, see G8) | Low |
| R2-B2 | B | customer | read customer_order_tracking, order_status of another customer | 0 rows | High |
| R2-C1 | C | anyone | owner claims follow the Supabase email, not the user id (G4) | **TODO** if you want claims tied to the user id | High |
| R2-C2 | C | owner | approve_local_server, request_mode_switch, go_back_to_cloud, close_business, set_owner_pos_login leave a record | **TODO** (G3): today they leave none | Med |
| R2-C3 | C | staff of a closed business | SELECT bills with a token issued before closing | decide (G9): today allowed until the token expires | Low |
| R2-C4 | C | owner | approve_local_server on a hybrid business (replacing a dead PC) | allowed: business_sync is not mirrored | High if refused |
| R2-G1 | G | customer | gift wish received on the last day of the month at 23:50 local time, new wish at 00:10 | refused / allowed by the business's time zone, not UTC (test with Asia/Baghdad and Pacific/Kiritimati) | Low |
| R2-G2 | G | staff | create_booking with `infinity`, year 9999, departure = arrival, departure before arrival | infinity refused; equal and before refused | Low |
| R2-G3 | G | owner | add staff 'Ali' and 'ali'; supplier 'A@x.com' and 'a@x.com' | decide (G7): today both are saved | Low |
| R2-I1 | I | waiter | set_line_done(line, false) on a closed bill | BILL_CLOSED (fixed, 0046; test I07) | Low |
| R2-I2 | I | waiter | set_line_done with a split child's id | **TODO** (G2): today only the child changes | Low |
| R2-I3 | I | customer + staff | expire_waiting_orders and approve_online_order_cloud at the same second (race) | exactly one wins; expired → no line on any bill | High |
| R2-J1 | J | staff | two hotel bookings of room 12, Mon–Wed and Tue–Thu | decide (G6): today both are saved | Med |
| R2-J2 | J | two tablets | mark_booking_arrived twice at once (race) | one arrival, one BOOKING_NOT_PENDING | Med |
| R2-J3 | J | staff | create_booking / update_booking on another business's place | NOT_FOUND | High |
| R2-J4 | J | staff | update_booking on an arrived, cancelled, no-show booking | BOOKING_NOT_PENDING | Low |
| R2-K1 | K | cashier | tip on a closed bill, then payout above tips | tip saved; payout TIPS_EXCEEDED | Med |
| R2-K2 | K | two tablets | create_invoice at the same second in two businesses and in one (race) | numbers per business 1, 2, 3 with no gap, none shared | Med |
| R2-M1 | M | — | function owners, SECURITY DEFINER and search_path in `sql/rpc/` files vs the built database | match (G1 fails today: a file, not the database) | Med |
| R2-N1 | N | staff 'nobody' at the clinic | read booking name, phone, note; business_customer phone; delivery address; Customer email | decide (G5): today all readable | High (clinic) |
| R2-N2 | N | — | customer deletes account after a debt was put on them by join | decide (G5): today business_customer keeps the account's real name | Med |
| R2-N3 | N | — | every fn_raise message for a customer function contains no phone, address or email | none | Med |
| R2-O1 | O | staff 901, waiter without manage_menu, anon, customer (dev project only) | upload to `products/902/...`, upload as waiter, list/download as anon, read as customer | refused, refused, refused, allowed | Med |
| R2-race | M | two sessions | request_chat and block_customer between the same two people; two concurrent confirmed-debt closes for one guest (`fn_close_debt`; legacy `find_or_create_app_business_customer` dropped in 0440) | no chat after the block; one business_customer | Med |

Every refused test also checks that no row changed (`atk.refused` fingerprints the whole database), and each
gets its allowed twin (the right login succeeds), as in round 1.

## 6. Findings and gaps

### 6.1 Found while reading (please confirm before I write tests for them)

**G1. A function file disagrees with its migration (contradiction, not a live bug). FIXED 2026-11-22: the
file now says `fasolya_sync_apply`, like the database.**
`sql/rpc/apply_sync_batch.sql` line 115 says `OWNER TO fasolya_api`; migration 0025 line 227 sets
`fasolya_sync_apply`, and the built database follows the migration. The RPC ONLY RULE point 5 says it must
have its own owner. The cloud's triggers skip a sync push only while the current role is exactly
`fasolya_sync_apply` (0033). Example: someone rebuilds the function from the `rpc/` file (the files "show what
the database looks like now"); pushes then run as `fasolya_api`, the triggers no longer skip, and Riva's
synced 15,000 sale is refused by the read-only guard or counted twice in the cloud's totals. Fix: correct the file's owner
line (no migration needed: the database is already right). I checked every other function file against the
migrations: this is the only owner mismatch.

**G2. set_line_done does not check the bill (missing check, REQUEST VALIDATION RULE). FIXED 2026-11-22 (0046): a
closed bill is refused. The split-child point below was not changed (not part of the owner's OK).**
It updates `id = p OR parent_order_id = p` with no lock and no "bill still open" check. Examples: after table
5 has paid and left, a tap on an old kitchen screen sets their burger back to "not ready", and it reappears
in the kitchen's list; a child id marks only part of a split line ready. Fix: lock the bill, refuse a closed
bill (BILL_CLOSED) and a child line (SPLIT_CHILD), new migration.

**G3. Owner security actions leave no record (missing safeguard). FIXED 2026-11-22 (0047, 0048): Log rows in cloud
mode, business_sync.server_approved_at / switch_requested_at always; set_owner_pos_login already logged through
update_staff. Tests Q05, guard P10.**
approve_local_server, request_mode_switch, go_back_to_cloud, close_business and set_owner_pos_login write no
Log row (every other staff function does). Example: someone using the owner's phone pairs their own PC as
the server at 02:00; the real PC is switched off, its unsent sales are lost, and nothing says who or when.
In hybrid mode the cloud's Log is read-only (SYNC LOCK GUARD), so a Log row there is not always possible.
Proposal: write the Log row in cloud mode, and for hybrid keep who/when on `business_sync` (cloud only
record). Needs your decision.

**G4. Owner claims are matched by email, not by the Supabase user id (missing safeguard). REPLACED 2026-11-22 by the
owner's decision: the owner stays recognised by email; the real gap was that nothing changed business.email. FIXED
(0049, 0050, OWNER EMAIL CHANGE RULE): business_email_change, request_email_change, confirm_email_change; old-email
logins refused at once. Tests C18 and its three guards.**
`custom_access_token_hook` gives owner claims to whichever Supabase user has `business.email`. Example: the
owner changes the email on their Supabase account (which also cuts the owner off); later anyone who controls
the old address (an expired company domain bought by someone else) signs up with it and gets full owner
rights. Proposal: save the owner's user id at sign-up and match on it. Needs your decision (schema change).

**G5. Privacy (needs your decision, nothing is against a written rule except the first point).**
- DECIDED 2026-11-22, not a bug (owner): the name is kept on purpose so the business always knows who owes it,
  even if the account is deleted before paying (CUSTOMER ACCOUNT DELETION RULE point 4, test L07).
  - `fn_close_debt` (and formerly `find_or_create_app_business_customer`, dropped in 0440) copies the app account's **real name** into `business_customer.name`.
  The CUSTOMER ACCOUNT DELETION RULE keeps business_customer rows because they hold "a name and phone the
  staff typed themselves", which is not true for this copy, so a deleted customer's real name stays at the
  business forever. Two tablets at the same second also get a raw unique error instead of the same row.
- FIXED 2026-11-22 (0051, BOOKING READ RULE) for bookings: they need take_orders; tests N09 and a guard on the tables
  every staff member reads. Delivery phones and addresses FIXED too (0052, 0053, DELIVERY READ RULE; tests N10). Customers' names and emails FIXED too (0054, CUSTOMER NAME READ RULE; tests N11). The customer list FIXED too (0055, DEBT CUSTOMER READ RULE; tests N12).
  - Every active staff member, with any permission, reads every booking's name, phone and note, every
  business customer's phone and every delivery address. At a clinic the booking note is health data
  (an appointment reason) and the kitchen or cleaning login can read it.
- Staff read the name and email of every app customer who ever joined or ordered there, with no time limit.
- The prompt names Ontario PHIPA / PIPEDA; the app is built for Iraqi businesses (IQD, ar/syr/ku). Which law
  applies is yours to decide; I will not assume one.

**G6. Bookings have no overlap, capacity or hours rule.** OVERLAP FIXED 2026-11-22 (0056, BOOKING OVERLAP RULE; tests J05,
race 12); the table constraint was added by 0067 (2026-11-23). Capacity and opening hours: not asked for. Not against any rule (round 1 noted bookings in the
past are allowed). Example: a hotel books room 12 Mon–Wed and Tue–Thu; both guests pay deposits, and the
second is refused only on arrival (PLACE_TAKEN). A proposal, if you want it: an exclusion constraint on
(business, place, booked_for–departure_at) for pending and arrived bookings that have a departure time, so
restaurant bookings without one are not affected.

**G7. Case-only duplicates are allowed** FIXED 2026-11-22 for supplier emails (0057, LOOK-ALIKE NAME RULE; tests G20;
the table index was added by 0067, 2026-11-23). The staff half was wrong: usernames are already saved in lowercase. for staff usernames ('Ali' / 'ali') and supplier emails. Low risk;
whether the login matches case-insensitively is decided by the server program. Your decision.

**G8. A table's join token never changes while the bill is open.** DECIDED 2026-11-22: a feature, not a bug (JOIN CODE
RULE, do not re-open; test B06). Anyone who has a photo of the QR code can
join until the bill closes, see the bill, appear in the people list and send on-site orders (staff still
approve them). By design today; mentioned so you can decide.

**G9. A closed business's old tokens can still read.** FIXED 2026-11-22 (0058, 0059; test L08). Writes are refused, but the RLS read policies do not
check `closed_at`, so a token issued before closing reads until it expires (Supabase default: 1 hour; staff
tokens: set by the server program). Low.

### 6.2 Still open from round 1 (decided by you, kept as they are)
No limit on order size or number; no upper money limit; `app.reconcile` reachable only by a direct SQL
session; a debt pushed by hand from a local database (fixed 2026-11-23 by the DEBT CONFIRMATION RULE, 0066).

### 6.3 Asked for in the prompt, not in this design (gaps, not tested)
- **Locations** (two per business, staff limited to one, stock transfers): a business is one site; a chain is
  several businesses. Customer "locations" are delivery addresses.
- **Supplier login, platform admin role, manager role**: none (owner + staff with permissions; the developer
  uses the database directly).
- **Anonymous storefront / guest checkout / guest booking**: none; every customer action needs a login.
- **Customer self-booking**: `booking.id_customer` exists (and is in the CUSTOMER ID RULE) but no function
  ever sets it. Either a missing feature or an unused field: your decision.
- **Carts, coupons, gift cards, store credit, loyalty points, shipping fees, reviews, product variants,
  bundles, purchase orders separate from invoices, subscriptions, feature flags, invites**: none.
- **Tax**: no tax rule, rate or field anywhere. If businesses must show or report tax, it is a missing
  feature: your decision.
- **Issued sales invoices**: bills are not numbered invoices; only supplier invoices have numbers.

## 7. Cannot be tested from SQL (how to test instead)

Round 1's list (REPORT.md section 4) still holds. Added this round:
- The key that signs staff and server tokens (LOCAL LOGIN RULE, device tokens): it can sign any claim,
  including `role: service_role`. Check where it lives (only the cloud's signing function, TOKEN SIGNING RULE in the
  design notes: never an app, a browser bundle or a shop PC), that it signs only role `authenticated` with claims read
  from the database, and that tokens expire. Test: decode a staff token, change `id_business`,
  re-send it: Supabase must reject the signature.
- `register_business` reads the business type from the request's Origin header, which non-browser clients
  can set to any value. Only the owner's own choice is affected; check the Edge Function / sign-up page
  passes it through and nothing else trusts it.
- pg_cron: confirm on the dev project that the three jobs from 0045 are scheduled and actually run
  (`cron.job_run_details`).
- Realtime with real subscriptions (two customer sockets, one staff socket per business): each receives only
  its own rows, including DELETE events of chat messages.
- Storage scenarios R2-O1 run only on the dev project (the local test database has no storage schema).

## 8. Decisions needed before Step 2

1. **Runner.** The prompt asks for `supabase test db`. This repo has no `supabase/` folder; round 1 runs the
   same pgTAP files with `sql_test/attack/run.sh` (local throwaway database, or the dev project). I recommend
   keeping that runner.
2. **File layout.** The prompt asks for `tests/01_tenant_isolation.sql … 16_function_safety.sql`. Round 1
   uses `sql_test/attack/00–10, 17, 18`. I recommend adding round 2 to the matching existing files and races
   to `concurrency.sh`, so there is one suite and one report.
3. **G1–G9:** for each, "bug: fix it" (I explain the fix and wait for your OK, CLAUDE.md section 0) or "by
   design" (the test documents today's behaviour and passes).

### 6.4 Found in round 2 while fixing

- **Gift wish row shows both account ids to the wisher and the gifter.** DECIDED 2026-11-22: not a bug (PERSON PICK
  RULE's one exception, do not re-open; test B09).
