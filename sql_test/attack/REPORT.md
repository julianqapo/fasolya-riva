# Database attack test — report

What this is: the results of the security, integrity and privacy tests of the database (`sql_test/attack/`), run on
2026-11-22 against a fresh cloud build (`sql_test/run.sh cloud`). Storage, Realtime and roles were also checked on the
development Supabase project (`fasolya`, `ujnhhywkyiucczmmgtto`). How to run: `sql_test/README.md`.

## 1. Summary

Round 2 (same day, [PLAN.md](PLAN.md)): migrations 0046–0059 fixed 11 more findings (rows 15–17 below and the read
rules for bookings, deliveries, customers' names and emails, the customer list, closed businesses, double bookings and
look-alike supplier emails); four were decided as features (JOIN CODE RULE, the debt customer's name, the gift wish
row, owner recognised by email). Suite now: 3,367 tests and 12 races, all passing on the local cloud and local
builds; the 3,367 tests also pass on the dev Supabase project (0001–0060). Its first run there found that no function
could read the login on Supabase ("permission denied for schema auth"), fixed by 0060. The table below is round 1.

| Category | What is attacked | Tests | Open problems |
|---|---|---|---|
| A | Business isolation (four businesses with the same ids) | 86 | 0 |
| B | A customer reaching another customer's rows | 37 | 0 |
| C | Privilege escalation (permission matrix, granting, owner, suspended staff, token hook, servers) | 1,491 | 0 |
| D | Anonymous access (every function, table, sequence) | 262 | 0 |
| E | Skipping the functions (direct writes, session flags, hard deletes) | 323 | 0 |
| F | Values only the database may decide (prices, rates, business, customer) | 12 | 0 |
| G | Bad inputs (NaN, huge, NULL, broken claims, names, SQL text, JSON, sizes) | 244 | 0 |
| H | Stock (never below 0, earliest expiry first, undo once) | 31 | 0 |
| I | Orders and app checkout (approval once, steps, discounts, closed bills) | 34 | 0 |
| J | Bookings | 12 | 0 |
| K | Payments, refunds, debts, request keys, invoice numbers | 34 | 0 |
| L | Deletion and history (soft delete, account deletion, closing a business) | 37 | 0 |
| M | Consistency (a failure halfway saves nothing; the nightly finder finds no drift) | 7 | 0 |
| N | Privacy (people lists, logs, error log, reports), Realtime publication | 32 | 0 |
| P | Function safety (search_path, owners, EXECUTE grants, CREATE rights) | 418 | 0 |
| Q | Mode switch, sync push, printing | 26 | 0 |
| other | RLS on every table, stock and bill invariants, setup checks | 56 | 0 |
| **All** | | **3,156** | **0** |

Concurrency (`concurrency.sh`): 11 races, all pass. Two approvals of one order, two bills on one table, two deposit bills,
two full refunds, two payments of the last debt, the same request key at once, a cost correction during a sale, payments
with change in two currencies (no deadlock), two gifters, two sign-ups with one link name, a permission given during a
suspension.

Fixed during this work (migrations 0031–0043, all applied to the dev project; 0035–0043 are listed in section 2):
- 0031: the read-only guard of a hybrid business's cloud copy did nothing on hosted Supabase (`app.origin` cannot be set
  there). Example: a waiter on `restaurant.fasolya.com` could add a sale that the local server never sees.
- 0032: Supabase's own `rls_auto_enable` function was in the database but not in `sql/`.
- 0033, 0034: a sync push could not run on hosted Supabase (it is not allowed to turn triggers off). Example: Riva's PC
  pushes a 15,000 sale; the cloud refused it, and with triggers on it would have counted the sale twice.

## 2. Problems found, and what happened to each

| # | Problem | Now |
|---|---|---|
| 1 | NaN quantity passed the "> 0" checks | Fixed (0039, 0040): every number column refuses NaN and ±Infinity, and every function refuses them first |
| 2 | Any staff member read the money tables | Fixed (0038, FINANCE READ RULE): view_reports, or the permission of the screen that works on the table |
| 3 | People list and chat worked at clinics and hotels | Fixed (0036): restaurants only |
| 4 | Staff login matched by a `.invalid` Supabase email | Fixed (0035): staff never use Supabase Auth |
| 5 | Photos: no bucket in the migrations; any staff member could replace photos | Fixed (0041): the bucket is created; only the owner or manage_menu staff write photos |
| 6 | Realtime publication empty | Fixed (0037, REALTIME RULE) |
| 7 | A deleted account could still save a push subscription | Fixed (0042): a deleted account is refused by every customer function |
| 8 | A gifted wish stays after the wisher deletes the account | Fixed (0044): it expires; when the wisher only leaves, a gift is kept |
| 9 | No limit on order size or number | Not a bug (owner) |
| 10 | A local PC can push order rows with any customer id | Note only: same root as the forged debt, now answered by the DEBT CONFIRMATION RULE for debts |
| 11 | `app.reconcile` can be set by a direct SQL session | Not a bug (owner): no app login can reach it |
| 12 | No upper limit on money amounts | Not a bug (owner): no limit, as long as the balance allows it |
| 13 | "Hybrid started" accepted before the cloud was frozen | Fixed (0043): refused until the freeze step ran |
| 14 | Two sign-ups with one link name in the same second | Not a bug (owner): one business is made; sign-up also needs a confirmed email |
| 15 | The kitchen's ready / not ready tap changed lines of a closed bill (round 2, G2) | Fixed (0046): refused with BILL_CLOSED; guard test I08 makes every new function that takes a bill or a line be classified for closed bills |
| 16 | Pairing a server, mode-switch requests, going back to cloud and closing the business left no record (round 2, G3) | Fixed (0047, 0048): Log row in cloud mode, timestamps on business_sync in every mode; guard test P10: every function that writes leaves a Log row or is listed with its reason |
| 17 | Nothing changed business.email when the owner's email changed: the owner was locked out, and whoever later got the old address became the owner (round 2, G4) | Fixed (0049, 0050, OWNER EMAIL CHANGE RULE): a request with the password typed again, a code from the new inbox checked by Supabase, then business.email changes and old-email logins are refused at once; tests C18, guards: only confirm_email_change changes business.email, every staff login goes through the old-email check |

| 18 | Round 3 (2026-11-23): the owner's POS login took a 4-character password, nothing limited wrong tries, it was reachable from the internet, and it could close the business, pair a server or switch modes | Fixed (0061, 0062): LOGIN TRY LIMIT RULE (check_staff_password, login_attempt: 5 wrong tries per address + login, 20 per address, in 15 minutes; the person on another address is not affected), STAFF PASSWORD RULE (8+ characters, a letter in any language, a number, a special character), OWNER REAUTH RULE (those actions need the owner's email login with the password just typed). Tests 19_staff_login.sql (S01–S08, with guards: fasolya_login can do nothing else, every function that saves a hash checks the password, every owner-only function asks for the email login or is listed), 30_settings.sql on both servers; the permission matrix has an owner_email login |
| 19 | Round 3: changing a password did not end the logins made with it, and no lifetime was set for staff tokens | Fixed (0063, STAFF TOKEN RULE): staff.login_valid_from; a POS token from before a password or username change, suspension or removal, or without iat / exp, or longer than 12 hours, is refused (LOGIN_AGAIN) and reads nothing; the owner's email login is not affected. Tests S09 in 19_staff_login.sql (with two guards), 30_settings.sql on both servers |
| 20 | Round 3: Supabase's login role (supabase_auth_admin) could read every staff password hash, which nothing needed | Fixed (0064): it only runs the token hook. Tests S10 (dev project), guard: no app or Supabase role reads password_hash |
| 21 | Round 3: the photo bucket had no size or file-type limit (#5 left its limits for later) | Fixed (0065): WebP only, 1 MB at most. Tests 20_photo_storage.sql (dev project): private, its limits, its four policies |
| 22 | Round 3 (pending-issues #1): a debt written by hand on the shop's PC syncs onto any app customer | Fixed (0066, DEBT CONFIRMATION RULE, owner's design): every debt on an app account asks the customer to confirm or deny it, sync pushes included; the answer is cloud-only, final, and never changes the books. Tests 21_debt_confirmation.sql (D01–D10) |
| 23 | Round 3 audit (DATABASE IS THE GATE RULE): 14 rules only the functions held, not the tables | Fixed (0067, 0068, 0069): each table refuses the bad row itself; 22_database_gate.sql writes each one straight into its table (20 of its tests failed on the database before 0068 / 0069) |
| 24 | Round 4 (2026-11-23): nothing said where the key that signs cloud logins lives; in cloud mode with printers the only way to make staff logins work was to copy it onto the shop PC, where it could sign a login for any business | Written (TOKEN SIGNING RULE in the design notes): the key lives only in the cloud's signing function, the local server signs with its own local key in hybrid mode only and passes logins on in cloud mode. Nothing in the database changed; to test when the signing function is built (section 4) |
| 25 | Round 4 (2026-11-23): after the cloud is restored to an earlier time, the rows it lost were never sent again: the local server had marked them sent. Example: restored to 18:00, Riva's 18:00-21:00 sales stayed missing on the cloud for good | Fixed (0070-0072, SYNC POSITION RULE): the cloud saves the last queue row it applied with the rows; before every batch the local server sends again every sent row above it, and refuses (SYNC_RESTORE_TOO_OLD) when those rows were already deleted. Tests Q09 in 18_sync_push.sql (cloud, also on the dev project) and 70_sync.sql (both servers) |
| 26 | Round 4 (2026-11-23): a product sold in pieces, portions or trays can be sold in fractions (0.001 cola saved at 2 IQD) | Not a bug (owner): a whole-number rule would make adding products harder for staff; the app stays as simple as possible |
| 27 | Round 4 (2026-11-23): an app order was billed at the price when staff approved it, and nothing kept the price the customer was shown. Example: Sara orders at 5,000, the price becomes 6,000 before approval, her bill says 6,000 each | Fixed (0073, 0074, SHOWN PRICE RULE): each waiting line keeps the price its payer saw (filled by the table's trigger; for a gift wish, when it is gifted); approval refuses with PRICE_CHANGED when it differs, and staff reject the order. Tests I05 in 07_orders_and_payments.sql, 50_cloud_customers.sql, 70_sync.sql (local) |
| 28 | Round 4 (2026-11-23): "one owner per business" was held only by the owner triggers, which skip during a sync push; the owner's login then picks one of two owner rows at random | Fixed (0075, OWNER ROW RULE): UNIQUE (id_business) WHERE is_admin on staff. Test T20 in 22_database_gate.sql (failed on the dev project before 0075) |
| 29 | Round 4 (2026-11-23): two places could have the same number ("table 5" twice), so tickets and printer alerts pointed to two tables | Step 1 fixed (0076, PLACE NUMBER RULE): create_place and update_place refuse it (PLACE_NUMBER_TAKEN). Step 2 fixed (0084): the table's own UNIQUE rule, duplicates renamed first (done now: no shop runs yet). Tests T21 (22_database_gate.sql, also written straight into the table), 30_settings.sql |
| 30 | Round 4 (2026-11-23): speed. 13 read policies called auth.uid() / auth.jwt() once per row; 44 foreign keys have no index of their own; the nightly full recount was never measured | Policies fixed (0077, RLS SPEED RULE, guard P12; the Supabase advisor no longer reports them). Foreign keys: no index added on purpose: no parent row is ever deleted (SOFT-DELETE RULE) or changes its key, which is when such an index matters, and each index slows every save. Recount measured on the local test database: one business with 30,000 bills, 90,000 lines and 30,000 payments (about 6 busy months) checks every cache in 0.66 s, so a few seconds per business per night; to measure again on the real cloud when it holds a few hundred businesses, since every cloud business runs in one hourly job |
| 31 | Round 4 (2026-11-23): reservation_order_pending.sql still said "pending orders have no timeout", while the WAITING ORDER TIMEOUT RULE (0045) expires them after 30 minutes | Fixed (owner): the table file now points to the timeout rule; the old sentence is marked replaced |
| 32 | Round 4 (2026-11-23): in hybrid mode the shop PC is the only copy of every change it has not sent yet (for example during an internet outage); if its disk fails, those changes are lost | Not a database change (owner): keeping the shop PC healthy, with enough storage, is the business owner's responsibility |
| 33 | Round 5 (2026-11-23): set_pending_order_status (the hybrid approval's step 2) also worked for a cloud-mode business, so the printer PC's login could mark an app order approved that is on no bill. Example: Sara's 2 burgers show "approved", no ticket prints, nobody is charged, staff can no longer approve them | Fixed (0078): refused with SYNC_NOT_HYBRID unless the business is hybrid; the switch to cloud (switch_step 'finish_to_cloud') first approves every waiting order whose line is already on a bill, so an approval whose step 2 never reached the cloud cannot expire on a bill. Tests Q10 in 10_modes_and_consistency.sql (the refusals and the switch fail on the code before 0078) |
| 34 | Round 5 (2026-11-23): one email opens both apps (owner's design), but every customer function refused a login whose email owns a business. Example: Omar owns a bakery; in the customer app he gets "not a customer login", and a customer who later signed up a business could no longer answer a debt or delete the account | Fixed (0079, 0080, ONE LOGIN TWO APPS RULE): an owner's email login is also a customer (POS and shop PC logins never are); push on/off takes the app (p_app); deleting the customer account answers delete_login: false when the login owns a business. Tests L10 in 08_bookings_and_deletion.sql (fail before 0079 / 0080), with a guard: no granted function picks the role from the login itself |
| 35 | Round 5 (2026-11-23): after 0080 a deleted customer account kept its login (it owns a business), and that login could never use the customer app again. Example: Omar deletes his customer account in March, keeps his bakery, and in April gets "this account was deleted" | Fixed (0081, 0082, ONE LOGIN TWO APPS RULE point 4): register_customer opens it again, empty, with a new start time; the customer read policies and list_my_orders, list_my_debts, answer_debt show only rows made since. Tests L11 (08_bookings_and_deletion.sql) and D11 (21_debt_confirmation.sql), which fail on the code before 0082 |
| 36 | Round 5 (2026-11-23): an app order's note and a push subscription's fields had no size limit. Example: a note of a million characters slows Riva's waiting-orders screen and prints metres of kitchen paper | Fixed (0083, INPUT SIZE RULE): the tables refuse a note over 500 characters and a push address over 2000 / keys over 200 (NOT VALID, old rows repaired first); checkout_order and save_push_subscription say it first (INVALID_VALUE). The chat message was already limited (0069). Tests G09 (05_input_abuse.sql) and T22 (22_database_gate.sql), which fail on the code before 0083 |
| 37 | Round 5 (2026-11-23): checkout_order accepted a product of a removed menu section, which get_menu hides, and get_menu still showed a closed business's menu. Example: Riva removes "Breakfast" at 12:00; a phone with the old menu open orders a breakfast plate at 12:05 | Fixed (0085): the table refuses a new app order or gift wish for a closed business or a product the menu does not show (trg_reservation_order_pending_available); checkout_order and create_gift_wish say it first; get_menu refuses a closed business. Tests T23, T24 (22_database_gate.sql), which fail on the code before 0085 |
| 38 | Round 6 (2026-11-23, transactions and inventory review): a fixed ('amount') discount stayed whole when items were returned, so a return paid back the item's full menu price, not what was paid for it; refund_bill saves every complaint as such a discount. Example: 2 burgers at 15,000 with 10,000 off, paid 20,000; 1 returned gave back 15,000, so the kept burger cost 5,000. After a 20,000 complaint refund on a 30,000 bill, 1 of 2 burgers returned gave back 10,000 and the kept one cost nothing | Fixed (0086, RETURN DISCOUNT RULE, owner's decision): return_items shrinks the fixed discount by the bill's share (at least 1; a bill that is now 0 keeps it). Tests K11 in 07_orders_and_payments.sql (6 of them fail on the code before 0086) and 40_corrections.sql |
| 39 | Round 6 (2026-11-23): a batch's cost of one unit is a whole number, so a supplier's total that does not divide by the quantity could not be typed, and the invoice never matched the paper. Example: "3 cartons of cola, 10,000 IQD": at 3,333 each the invoice was 9,999 and paying the 10,000 on the paper was refused (OVERPAY); at 3,334 each 2 IQD stayed owed for good | Fixed (0087, BATCH TOTAL RULE, owner's decision): staff type what the supplier charged for the whole batch (product_finish.total_cost); the invoice counts it exactly and a return at its share of that total (one rounding of the net units returned, 0090); the cost of one is derived. receive_stock and correct_batch take p_total_cost. Tests H11 in 06_stock.sql (fail on the code before 0087) and 20_stock_flow.sql |
| 40 | Round 6 (2026-11-23): two rules for "the supplier owes us": correct_batch and set_discount refuse an invoice paid above its new total (OVERPAY), while a return to the supplier or deleting a batch leave it so. Example: 10,000 paid for 10 cans, only 8 came; correcting the batch to 8 is refused, recording 2 cans returned is accepted | Not a bug (owner, 2026-11-24): the app only records what should be received; settling with the supplier is the business owner's job, and the app stays as simple as possible |
| 41 | Round 6 (2026-11-23): on an open bill already paid, a staff member with cancel_order_line and take_payment can cancel a line and close_bill hands the difference back as cash by itself. Example: 30,000 paid cash for 2 burgers, the customer leaves, one burger is cancelled and 15,000 goes back as "paid above the total" | Not a bug (owner, 2026-11-24): both the cancel and the refund are in the Log with the staff member's name; no extra permission, so the app stays as simple as possible |
| 42 | Round 7 (2026-11-24): close_bill handed what was paid above a bill's total back in cash, however it came in, so a fake card payment became cash out of the drawer, with only the take_payment permission. Example: the bill is 1,500; a waiter types a 100,000 card payment (no card is swiped) and closes; the drawer hands out 98,500 and the night count still matches (unlike row 41, no cash ever came in) | Fixed (0088, CASH BACK RULE, owner's decision): at closing, cash goes back only up to the cash paid on the bill (CASH_BACK_TOO_BIG), the rest goes back to the card or transfer; a cancelled card deposit goes back to the card. Manager corrections are not limited. Tests K12 in 07_orders_and_payments.sql (6 fail on the code before 0088) |
| 43 | Round 7 (2026-11-24): cancel_order_line and set_discount relied on the closed bill's balance check, which misses a change that keeps the total, so a closed bill with a free line, at 100% off or refunded to 0 could still change. Example: 3 comped beers on a bill closed at 0; the next day a waiter cancels them with "put back": stock goes up by 3 beers that were drunk and they vanish from that day's sales; the nightly check sees nothing | Fixed (0089, CLOSED BILL RULE, owner's decision): both functions refuse a closed bill (BILL_CLOSED), and the tables refuse it too (fn_reservation_order_soft_delete, new trg_reservation_discount_guard) unless return_items or refund_bill is running. Tests I09 in 07_orders_and_payments.sql and T25 in 22_database_gate.sql (7 fail on the code before 0089) |
| 44 | Round 7 (2026-11-24): return_items on an open bill gives back what was paid above the new total, so a deposit bigger than everything on the bill at that moment would be handed back with the returned item | Reversed, see row 48. The same day's "not a bug" assumed a stay reservation_order is always on the bill before any extra. mark_booking_arrived does not insert one, so reservation.paid can sit above reservation.final_total |
| 45 | Round 7 (2026-11-24): each return to a supplier was rounded on its own, so returning a batch in parts did not add up to the paper total and could make the invoice negative. Example: 100 napkins bought for 50, returned one at a time, took 1 off each time; the invoice went to −50 and the supplier appeared to owe 50 | Fixed (0090, BATCH TOTAL RULE): a return changes the invoice by the change in ROUND(net units returned × total ÷ quantity). Several returns add up to one return, and returning the whole batch takes the total off exactly. The nightly recount uses the same figure. Tests H12 in 06_stock.sql (fail on the code before 0090) |
| 46 | Round 7 (2026-11-24): cancelling a line as wasted, or returning goods as broken, wrote a damage movement linked to the line. cancel_movement refused it, and a cancelled line cannot be restored, so the units stayed out of stock. Separately, a sale locked only the batches that already had stock, so a batch getting stock back mid-sale could make two sales abort each other | Fixed (0091): cancel_movement undoes a damaged movement even when it points at a line; the line stays cancelled. A sale is still undone only by cancelling the line. Every stock change locks the product before any batch. Test H13 in 06_stock.sql (fails on the code before 0091) |
| 47 | Round 7 (2026-11-24): a piece, portion or tray is a decimal, so 0.001 of a 150,000 item bills as 0 and leaves 9.999 in stock | Not a bug (owner, 2026-11-24): a fraction is allowed for every unit. Checking that a counted item is a whole number is the business's job, not a database rule (product.unit) |
| 48 | Round 7 (2026-11-24): return_items on an open bill gives back reservation.paid − reservation.final_total. A 100,000 cash deposit (reservation_transaction type 'payment') and a 1,500 drink: returning the drink set reservation.final_total to 0 and inserted a refund of −100,000. The deposit left while reservation.is_discharged was still false | Fixed (0092, OPEN BILL RULE, owner's decision): return_items gives money back only when reservation.is_discharged is true. On an open bill the reservation_order is removed and the stock returns; reservation.paid stays. close_bill settles the extra. Tests K13 in 07_orders_and_payments.sql (fail on the code before 0092) |
| 49 | Round 7 (2026-11-24): change in another currency is not checked against the money handed over ("$1 paid, 50,000 IQD change" is accepted on an open bill) | Not a bug (owner, 2026-11-24): the database does not judge change; a bill closes only when reservation.paid, every currency in the base currency, equals reservation.final_total (close_bill BILL_UNPAID, NO CLOSE UNTIL SETTLED), so such a payment leaves the bill short and it cannot close |
| 50 | Round 7 (2026-11-24): owners and customers may log in with their email and password or with a code sent to their email (owner's decision), but fn_owner_reauth counted only a password login, so an owner who logged in with a code could never close the business, pair a server, switch modes or change the email | Fixed (0093, OWNER REAUTH RULE): a login made in the last 10 minutes with the password or an email code (amr 'password' or 'otp') counts; a POS login, an old login and a token refresh are still refused. Tests S07 in 19_staff_login.sql (the code login fails on the code before 0093) |
| 51 | Round 7 (2026-11-24, owner's request): only the owner could start connecting a shop PC, logged in on the PC itself | Built (0094, 0095, SERVER APPROVAL RULE): any staff member asks from the new PC, which only waits (the cloud refuses it, the current PC keeps working); only the owner approves it, with a fresh email login, or rejects it; one request at a time; the table lets the active server change only to the waiting PC. Tests Q11 in 10_modes_and_consistency.sql, T26 in 22_database_gate.sql |
| 52 | Round 8 (2026-11-24): change in another currency was given back for a card or transfer payment, so card money left the drawer as cash with only take_payment. Example: a 15,000 IQD bill; "$100 by card" with 116,000 IQD change; the bill closed balanced, 116,000 IQD left the drawer and the night count matched (row 42's theft, by another way). Found with a 30,000-step random stress test of the money and stock functions that also found no drift | Fixed (0096, CHANGE GIVEN BACK RULE, owner's decision): change only for a cash payment (CHANGE_NEEDS_CASH), in fn_take_payment and in the table (trg_reservation_transaction_change_cash); a change row saved before 0096 can still be cancelled. Tests K14 in 07_orders_and_payments.sql and T27 in 22_database_gate.sql (fail on the code before 0096) |
| 53 | Round 8 (2026-11-24): every active staff member read the whole change history (log), whose rows repeat what the FINANCE READ RULE and DEBT CUSTOMER READ RULE hide. Example: a dishwasher with no permission read "drawer: 500,000 put in", "expense: 300,000", "supplier paid 5,000" and a customer's name and debt note | Fixed (0097, LOG READ RULE, owner's decision): the owner and view_reports read every row; other staff only the rows of their own actions. Tests N13 in 09_privacy.sql (fail on the code before 0097) |
| 54 | Round 8 (2026-11-24): a customer's app order still waiting stayed on the table's bill after they left it, and staff could approve it there. Example: Sara orders 3 dishes (45,000) at table 5, taps Leave table and goes home; a waiter approves them and her friends pay | Fixed (0098, LEAVING RULE, owner's decision): leaving (or joining another table, or deleting the account) expires the customer's waiting orders on that bill; one already on the bill stays and is marked approved when the bill closes. Tests I10 in 07_orders_and_payments.sql (fail on the code before 0098) |

Every test in the suite now passes; no TODO test is left.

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

- Supabase Auth (customers and owners only): confirm email ON, secure email change ON, anonymous sign-ins OFF, the token
  hook enabled, JWT expiry.
- Edge Functions: the customer write API, deleting the Auth user on account deletion, device tokens, DNS TXT records only for the device's own name, push sending.
- The service_role / secret key is in neither app bundle nor the local server.
- Realtime channel authorization (postgres_changes follow RLS; broadcast and presence need `realtime.messages` policies).
- The storage bucket's public flag and limits (#5): now checked in the suite on the dev project (20_photo_storage.sql, 0065).
- The server's staff login (LOCAL LOGIN RULE): token signing, now designed by the TOKEN SIGNING RULE in the design notes
  (the cloud key only in the signing function; in cloud mode the local server passes logins on and signs nothing). The password
  check itself is now check_staff_password (tested here); outside the database: the login servers' database logins are
  members of fasolya_login and nothing more, and the address they send is the one their hosting proxy saw (a
  browser-sent X-Forwarded-For must not be trusted), LOGIN TRY LIMIT RULE point 6.
- PostgREST max rows; statement_timeout (on dev: 8 s for `authenticated`, 3 s for `anon`, set by Supabase, not by a
  migration).
- The local server's JWT shim and its RPC allow-list; the installer's roles and passwords.
- Backups and point-in-time restore; Web Push endpoints.
- Owner email change (OWNER EMAIL CHANGE RULE): Supabase's email-code login sends a code (the email template shows
  the code), the code expires within 1 hour, wrong tries are rate-limited; the app calls it for the new email and sends
  only the new login's call to confirm_email_change; the token carries `amr` with the password time. The hourly job's
  expiry runs only through pg_cron (a procedure with COMMIT cannot run inside a test transaction).
