# Database rules

The rules every table, function and trigger in `sql/` follows, with their why and examples. This file and
the files in `sql/tables/`, `sql/rpc/` and `sql/triggers/` are the ONE source of truth for the database
(CLAUDE.md section 4, SQL FIRST RULE). A table's own rules are in its `sql/tables/` file; this file holds
the rules shared by many of them. Moved word for word from the design notes on 2026-11-22; the notes keep
only what the apps, the local server program and the installer do.

When this file and a `sql/` file seem to disagree, stop and ask the owner (CLAUDE.md section 0).

```text
CURRENCY RULE: id_currency is NOT NULL on reservation_transaction,
invoice_transaction, add_take_money, expenditure.
The app must explicitly pass the currency on every insert.
Never rely on "NULL means base currency" — that convention is banned. One exception: a currency input added to a
function later keeps a default for an app one version back (Going back), which then means what the function did
before; the app itself always sends it (REFUND CURRENCY RULE, 0276).

CURRENCY OFF RULE (owner, 2026-12-07, 0250): a currency stops being offered (is_active goes false) only once nothing is
left in it: its drawer cash, its tips and its supplier debt are all 0. Otherwise CURRENCY_HAS_MONEY and nothing changes.
Held by the table itself (trg_currency_guard_deactivate, the same totals trg_currency_guard_delete checks), on both
servers; a synced row is not checked again (the server that saved it did). Turning it back on is always allowed.
Why: taking cash out, handing out tips and paying an invoice all take only an offered currency, so money left in a
currency turned off could not be moved. Example: Riva stops taking dollars with $200 in the drawer; at closing, "Take
out $200" answered "Currency not found" until someone thought to turn dollars back on. Now Settings says to take the
$200 out first.
  A money row in a currency turned off since may still need correcting (a card payment leaves the drawer at 0): then
  correct_transaction answers CURRENCY_INACTIVE (0260), and the owner turns the currency on again to correct it. Why: it
  answered "currency not found" while the currency was in the list as off. Example: Ahmed's $50 card payment was really cash.
  Nothing moves in a currency turned off (0269): its drawer cash, tips and supplier debt (business_summary.balance, tips,
  debt) may not change, so a cancel that would put money back into it (an expense, cash in or out, a tip payout, an invoice
  payment) answers CURRENCY_INACTIVE, and the owner turns it on again in Settings to do it. Held by the table
  (trg_business_summary_currency_off); a synced row and the nightly recount are not checked. Why: a cancel takes no currency
  of its own, it copies the row's. Example: Riva turns dollars off on Monday; on Tuesday the cashier cancels Saturday's $20
  expense, and the dollar drawer showed $20 that "Take out" could not reach.
  A customer's debt is never in a currency of its own: it is counted in the base currency (business_summary.customer_debt),
  which is always offered, so turning a currency off never leaves a customer's debt in it.

EXCHANGE RATE RULE (closed decision): the app never sends an exchange rate. The database
uses the rate the owner set, the same way fn_place_order_line reads the price (LINE PRICE RULE).
  fn_current_rate(p_id_business bigint, p_id_currency bigint) RETURNS numeric is the ONLY
  place a rate is looked up (internal, never granted to logins, RPC ONLY RULE):
    - the business's base currency → 1;
    - any other currency → exchange_rate.rate WHERE id_currency_from = p_id_currency AND
      id_currency_to = the base currency, read FOR SHARE (LOCK BEFORE READ: a rate change at
      the same second waits for this payment);
    - no such row → RAISE 'no exchange rate set for currency %' with DETAIL code
      RATE_MISSING (table currency, id = p_id_currency), and nothing is saved.
  Who uses it:
    - the fill_base trigger of each money ledger (reservation_transaction,
      invoice_transaction, expenditure, add_take_money) sets NEW.exchange_rate :=
      fn_current_rate(...) on every normal row before converting, overwriting anything sent.
      A cancellation row keeps the original row's rate (REVERSAL RULE).
    - create_invoice sets Invoice.exchange_rate the same way; it then stays locked for the
      invoice's life.
    - trg_invoice_transaction_fill_base also reads the invoice currency's rate, to save what
      a payment in another currency settles in the invoice's currency
      (INVOICE SETTLEMENT RULE).
  exchange_rate is NOT NULL with CHECK (exchange_rate > 0) on those five tables, and
  exchange_rate.rate has CHECK (rate > 0).
  Why: a rate sent by the app could be anything. Example: the owner's rate is 1 USD =
  1,310 IQD; a cashier records a $5 payment with the rate 13,100. The 65,500 IQD bill shows
  fully paid, only $5 is in the drawer, and the drawer report expects only $5, so nothing
  looks wrong. Why NOT NULL and > 0 as well: an empty rate makes the base amount empty, so
  the drawer would count the payment while the bill ignores it.
  RATE PRECISION RULE (closed decision): every rate field (exchange_rate.rate,
  exchange_rate_history.rate, and exchange_rate on invoice, reservation_transaction,
  invoice_transaction, expenditure, add_take_money) is NUMERIC(30, 15): 15 decimals.
  The owner never types a tiny rate: set_exchange_rate takes the rate the way it is read,
  "1 <stronger currency> = X <weaker currency>", and saves it as base units per 1 unit itself.
  Why: a rate is "base units for 1 unit of the other currency", so on a strong base it is a
  small number, and 6 decimals cut it. Example: base USD, 1 USD = 1,310 IQD, so the rate is
  0.00076335…; cut to 0.000763, a 1,000,000 IQD payment on a $763.36 bill
  (reservation.final_total 76,336 cents) saves amount_base 76,300: the bill shows 36 cents
  unpaid and close_bill refuses (BILL_UNPAID), although the customer paid exactly right.
  Lebanese pounds (1 USD ≈ 89,500) would be 1.5% off, and a currency weaker than
  1 USD = 2,000,000 would be cut to 0 and every payment in it refused. With 15 decimals the
  error stays far below 1 fil or 1 cent on any amount. (Replaced: NUMERIC(18, 6).)

PAYMENT METHOD RULE (closed decision): every money row that moves money says how, in
payment_method (ENUM: 'cash', 'card', 'transfer'; 'transfer' covers bank transfers and mobile
wallets).
  - Required on reservation_transaction rows of type 'payment', 'refund', 'debt_payment' and
    'tip' (TIP RULE), on invoice_transaction rows of type 'payment' and 'refund', on every
    expenditure row, and on every add_take_money row (0444: putting cash in or taking cash out
    of the drawer is always 'cash' — held by add_take_money_method_check; tip payouts
    (is_tip_payout = true) may be 'cash', 'card' or 'transfer'). NULL on 'write_off', 'debt'
    and 'debt_write_off' rows, where no money moves (a CHECK on each table).
  - The app always sends it: the cashier picks it on the screen, with cash selected first. A
    cancellation row copies the original's method (REVERSAL RULE).
  - The drawer (business_summary.balance, and the insufficient-funds guard that reads it)
    counts cash rows only. Card and transfer money is reported from the same rows by method.
  Why: the drawer must match what is physically in it. Example: a hotel guest pays a 300,000
  IQD bill by card; counted as cash, the drawer is 300,000 short at night, and real theft can
  hide behind "it was card payments". And a supplier paid by bank transfer would be taken out
  of the drawer and refused as "insufficient funds".

CHANGE GIVEN BACK RULE (closed decision): change handed back to a customer is recorded with
the payment, in the same call (record_payment, or the payment part of close_bill).
  - The payment screen asks for any change given back: amount and currency. Change is always
    cash, and it is given back only for a CASH payment (0096): a card or transfer payment with
    change is refused with CHANGE_NEEDS_CASH, in the same currency and in another one; the card
    is charged the exact amount ("keep the change" by card stays: it is a tip, not change). The
    table holds it too: trg_reservation_transaction_change_cash refuses a new change row whose
    payment is not cash (DATABASE IS THE GATE RULE); a change row saved before 0096 can still be
    cancelled with its payment, and sync pushes are not checked, so no shop's sync stops.
    Why: change is cash leaving the drawer, and for a card payment no cash came in. Example: a
    15,000 IQD bill; a waiter typed "$100 by card" with 116,000 IQD change, no card was swiped;
    the bill closed balanced, 116,000 IQD left the drawer and the night count still matched
    (the same theft the CASH BACK RULE stopped at closing).
  - Change is always worth less than the money handed over, in any currency (0230): the change and the payment are both
    turned into the base currency at the owner's rates, and change worth as much or more is refused (INVALID_VALUE), by
    fn_take_payment first and by trg_reservation_transaction_change_cash in the table. Nobody types a rate: the database
    reads the one the owner set. Why: in the same currency change could never pass the money handed over, but between two
    currencies nothing limited it. Example: a 165,000 bill "paid" by a card never swiped, then "$1 cash, 100,000 IQD
    change"; the bill closed, the drawer count matched, and the cashier kept 100,000 IQD.
  - Change in the SAME currency as the payment: no change row. The function saves one payment
    row with the net amount (handed over − change). Example: the customer hands over 70,000
    IQD for a 65,000 IQD bill and gets 5,000 IQD back: one reservation_transaction row,
    type 'payment', amount 65,000. Why: the drawer really gained 65,000; two rows would only
    add a second row that must be cancelled together with the first.
  - Change in ANOTHER currency: the function saves the payment row first, then the change as
    a reservation_transaction 'refund' row with is_change = true, payment_method 'cash', in
    the change currency, and id_payment_transaction = the payment row. Payment first, so the
    drawer of the payment currency already holds the money before any change leaves.
    While the bill is open, paid may be above its total in between (OPEN BILL RULE, at
    CLOSED BILL BALANCE RULE).
  - The change belongs to its payment: cancel_transaction on the payment cancels its change
    in the same call, and a change row is never cancelled on its own (CHANGE_LINKED).
    CORRECTION CHANGE CAP RULE (owner, 2026-12-09; 0275): correct_transaction re-saves a payment with its change, and
    the copy's rounding cap (trg_reservation_transaction_fill_base) counts that change, exactly as record_payment's
    does (app.payment_change_base); debt payments did since 0258, bill payments since 0275. If a correction changes the
    payment's currency to match an old change row's currency, that change row stays cancelled by its reversal and is never
    re-inserted as same-currency change (0415; trg_reservation_transaction_change_cash also refuses any same-currency change
    row in the table). Callers may also pass p_change_amount and p_change_id_currency (0447) on a payment or debt_payment
    (never with p_revalue): NULL keeps existing change rows unchanged, 0 drops all change rows (also allowing a cash
    payment with change to become card or transfer), and > 0 replaces them with cash change in another active currency
    worth less than the payment (same-currency edits keep the old change row's rate per CORRECTION RATE RULE; new or edited
    foreign change within 1 cent of the extra snaps per CHANGE CURRENCY RULE). Why: without it a mistyped foreign cash
    payment with change (e.g. $50 with 50,500 IQD change instead of $20 with 11,200 IQD change) could never be corrected
    cleanly because the old 50,500 IQD change stayed attached and exceeded $20.
    Example: a 15,000 bill, $20 (26,200 at 1,310) with 11,195 IQD back, typed as $200 and fixed to $20: the bill showed
    15,005 paid and closing refunded 5; now the copy counts 26,195 and the bill is paid exactly 15,000.
    CHANGE CURRENCY RULE (owner, 2026-12-09; 0277): the Bill page gives change in any active currency the cashier chooses
    (cash only, from that currency's drawer: INSUFFICIENT_FUNDS). With all the extra back, the screen offers the smallest
    amount in steps of 0.01 (CENT STEP RULE) worth at least the extra, so the customer never gets less, and the database
    counts that change as exactly what the bill got above what was left when it is within one cent of it (app.change_base,
    set by fn_take_payment for the change row, read by trg_reservation_transaction_fill_base); part back in another
    currency is typed in that currency and the rest is the tip (TIP RULE). Why: rounded to its cent the change is worth a
    little more or less than the extra, and the bill was left short or over. Example: 20,000 IQD on a 15,000 bill, $3.82
    back at 1,310 is worth 5,004.2; counted at that, the bill showed 14,995.8 paid and could not close; now it counts 5,000.
    The same holds for a debt payment's change on the Customers page (0278): record_debt_payment sets app.change_base to
    what the debt got above what was owed, and the debt payment row takes off the same (app.payment_change_base, 0280), so
    the overpay check and the customer's debt agree with the change row. Both bill and debt change snapping run only when
    something is actually still owed (> 0, 0436): on an already-paid/overpaid bill overpayment credit stays intact, and a
    0-debt bill always refuses DEBT_OVERPAY before any change snap can cancel payment and change to 0. Example: 20,000 IQD on a 15,000 debt, $3.82 back:
    the debt is paid, not 4.2 owed; $3.81 back (4,991.1, within one cent of 5,000) is taken, not refused as an overpay.
    (Before 0280 only the change row counted the extra: the Customers page kept 4.2 owed until the nightly recount.)
    The currencies offered are only those the owner set a rate for: the database converts at today's rate, staff never
    type one.
  - A DEBT PAYMENT gives change the same way (0258, record_debt_payment's change inputs): cash only, worth less than the
    money handed over; in the same currency one debt_payment row of what stays; in another currency the debt_payment
    row, then the change as a NEGATIVE cash 'debt_payment' row with is_change, linked to it, of the same customer and
    bill (trg_reservation_transaction_change_cash holds both in the table). Never a 'refund' row: a refund counts on the
    bill's paid, and the bill was already settled by its debt. What stays (handed over − change) is what pays the debt:
    the overpay check, the rounding cap and the customer's debt count only that for the payment row
    (app.payment_change_base), and the change row then changes nothing, so the debt never dips below 0 between the two
    rows; summed, the rows give the same debt fn_reconcile_truth counts. A debt payment has no tip: what stays above the
    debt is refused (DEBT_OVERPAY). Why: a customer paying a debt with a foreign note gets local change back; refused,
    the cashier typed the debt in dinars and both drawers were wrong at night. Example: Ahmed owes 15,000 IQD and hands
    Lana $20 (26,200 at 1,310); she gives 11,200 IQD back: rows $20 and −11,200 IQD, the dollar drawer +20, the dinar
    drawer −11,200, his debt 0. correct_transaction cancels the change before it saves the corrected copy, then saves it
    again with the copy's customer.
  - Reports count is_change rows as change, never as refunds.
  Why: customers hand over more than the bill and get the difference back, often in another
  currency, and each currency has its own drawer (business_summary.balance). Example: the
  bill is 65,000 IQD (reservation.final_total); the customer gives $50 (65,500 IQD at 1,310)
  and gets 500 IQD back. Saved: the $50 payment (reservation.paid 65,500), then the 500 IQD
  change linked to it (reservation.paid 65,000). The USD drawer gets +$50 and the IQD drawer
  −500. One net row cannot say this: $49.62 would leave the USD drawer 38 cents short and the
  IQD drawer would never show the 500 that left it.
  (Replaced: the change row was always saved first, in every currency, so that a per-row
  overpay check saw the net amount. Then a payment with change could never be cancelled —
  cancelling the payment left paid below 0, cancelling the change overpaid the bill — and the
  change row was refused as "insufficient funds" when the drawer held less than the change,
  although the payment was coming in the same call.)

TIP RULE (closed decision): a tip is the staff's money, not the business's, so it is kept
apart from the bill, from sales and from the business's own cash.
  - A tip is a reservation_transaction row of type 'tip': positive, with its currency and
    payment_method. It is never in the bill's paid, total, profit or sales.
  - record_payment and close_bill take it: a tip amount, or "keep the change", which splits
    the money handed over: the payment covers exactly what is left on the bill (with the
    rounding cap of trg_reservation_transaction_fill_base), and the rest becomes the tip,
    in the same currency and method. "Keep the change" may come with change given back (0229): then the payment covers
    what is left plus the change, the change row is saved, and only what remains is the tip. Example: $30 (39,300 IQD)
    for a 31,500 bill, 5,000 IQD back: payment 36,500, change 5,000, tip 2,800 in USD. When nothing is left to pay (the bill is already paid,
    or paid above its total), no payment row is saved and the whole amount is the tip.
    "Keep the change" may also say what this money pays for (record_payment's p_pay_for, 0232; close_bill's too, 0412): the part of the bill it
    settles, in the base currency, when the rest goes on a debt, a write-off or another payer. The payment then covers that
    part (plus any change), and the rest is the tip. More than is left now is refused with BILL_CHANGED: another tablet
    paid meanwhile, so the cashier looks again. The Bill page says it with every payment, both record_payment (2026-12-23)
    and close_bill (0412). Example: 50,000 left,
    Sara's 20,000 is saved on another tablet (30,000 left); 50,000 taken from Omar on the old screen is refused with
    BILL_CHANGED, not saved whole or turned into a 20,000 tip. Why: the database aimed at all that was left and swallowed the tip.
    Example: 31,500 left, 10,000 on Omar's debt, Sara hands 25,000 for the other 21,500 and says keep the change: saved
    were a 25,000 payment and no tip; now a 21,500 payment and a 3,500 tip, and the 10,000 debt closes the bill.
    The rounding cap aims at that part too (0264): one cent less would not cover the part, so the payment is that part
    exactly. Why: aimed at all that was left, money in another currency was saved above its part and the rest no longer fitted.
    Example: a 15,000 bill, $10 keep the change for a 10,000 share, 5,000 on Omar's tab: saved 10,008.4, and closing was
    refused (BILL_UNPAID, "4,991.6 left, the debt makes 5,000"); now 10,000, and the bill closes.
    A share paid with all the extra back says what it pays for too (0281): the change in another currency then counts
    exactly what the payment got above that share (CHANGE CURRENCY RULE), and a payment in the share's own foreign currency
    is capped at it. Why: measured against the whole bill, the change counted at the owner's rate and the debt or write-off
    typed no longer fitted. Example: a 30,000 bill, 15,000 on Ahmed's tab, Sara hands 20,000 IQD and gets $3.82 back: it
    counted 5,004.2, 15,004.2 was left and closing was refused (BILL_UNPAID); now it counts 5,000 and the bill closes.
    Why: a payment row must be above 0, so splitting off "what is left" (0) failed the whole
    action. Example: a family has paid its 65,000 bill, then hands the waiter 5,000 more with
    "keep it"; the tip was refused with "Something went wrong" and never recorded.
  - business_summary.tips (one per currency) is the tip money not yet handed to staff: +
    every tip row, − every tip payout. It can never be lowered below 0
    (trg_business_summary_no_negative_tips: NEW.tips < 0 AND NEW.tips < OLD.tips, 0422;
    only the nightly recount app.reconcile = 'on' may write a negative true value). Handing
    tips out is an add_take_money take-out with is_tip_payout = true, in cash, card or
    transfer (0444): cash payouts lower both business_summary.balance and tips; card and
    transfer payouts lower tips only, leaving the cash drawer untouched so card/transfer tips
    never falsely drain the drawer or get trapped when drawer cash is below tips.
  - business_summary.balance (the drawer) counts cash tips and cash tip payouts only, because
    only cash is physically in the drawer; card and transfer tips and tip payouts move tips
    only (0444).
  - A tip may be added to a closed bill: it is not part of the bill's
    math, and a customer may leave one after paying.
  Why: without it, the extra of "keep the change" would stay on the bill as paid above its
  total, and tip money would mix with the business's cash. Example: the bill is 65,000 IQD; the
  customer gives $50 and says keep the change. Saved: a $49.62 payment (exactly 65,000 after
  the cap) and a $0.38 tip. The USD drawer gets +$50, tips shows $0.38 for the staff, and
  when the cashier hands it out, tips is back to 0.

------

WRITE-FLOW RULE:
  All money and state-changing operations go through a single stored function
  that runs inside one transaction. Either everything commits, or nothing does.
  The app NEVER writes any table directly, on either server: it only calls functions
  (RPC ONLY RULE, next).

  RPC ONLY RULE (closed decision): no login ever writes a table directly, on either server.
    A login is a staff member, an owner, a customer, or a local server's own login on the
    cloud (its sync account, or its device token in cloud mode). Logins only read tables
    (SELECT, limited by RLS) and call the functions granted to them. Every INSERT, UPDATE
    and DELETE happens inside a function, which checks the permission and writes the Log row.
    Exception: the customer app's cloud functions (checkout, joining a table, gift wishes,
    chat, cancelling a waiting order, account changes) write no Log row. They write only
    cloud-only tables, which keep their own record (a waiting order keeps its status, its
    times and who approved it; a join keeps when it started and ended). The business's Log
    gets the row when staff act on it, e.g. approve_online_order on the business's server.
    Why: for a hybrid business, Log on the cloud is read-only (SYNC LOCK GUARD); a customer
    function that wrote a Log row would be refused, and the customer's whole action with it.
    Example: Sara orders a burger from a hybrid restaurant; the cloud saves her order, then
    its Log row is refused, and her order is undone with "Something went wrong".
    A local server's writes to the cloud are function calls too (sync pushes, the error-log push, the approval status of online orders,
    marking lines printed in cloud mode, the mode-switch steps); those functions refuse
    every login that is not that business's active local server (ONE ACTIVE SERVER RULE).
    The functions are the same files on both servers (WHERE EACH TABLE EXISTS), and so is
    this rule.
    How the database enforces it (one migration, RUNS ON: both):
      1. Table rights: the login roles have no INSERT, UPDATE, DELETE or TRUNCATE privilege
         on any table, and default privileges give every new table the same. The login role
         is named authenticated on both servers (plus anon on the cloud, a visitor who is not
         signed in: it may call only get_business, get_menu and list_search_listings, BUSINESS DIRECTORY RULE): the local server
         creates it at install and runs every staff request as it, with the staff member's
         claims set by its JWT claims shim, so the same grants work on both.
         PASSWORD HASH RULE (closed decision): on Staff the login roles get SELECT only on a
         list of columns that leaves out password_hash (REVOKE SELECT ON staff, then GRANT
         SELECT (id, id_business, username, ...) ON staff), so no login can ever read a hash.
         Only functions read it: check_staff_password (the one login check, called by the
         login servers' role fasolya_login, LOGIN TRY LIMIT RULE), the functions that set or
         change a password, and download_rows, which hands the business's ACTIVE shop PC its copy
         of the staff rows, hashes included (0160). Why that one: the shop PC checks logins
         itself without internet (LOCAL LOGIN RULE), so it must hold them; no person's login
         gets them, only the PC the owner approved, and its sync pushes send them back up the
         same way. No login server needs a database role that reads the hash itself,
         and neither does Supabase's login service: its role supabase_auth_admin only runs the
         token hook, which reads staff as its owner (0064). A guard test checks every app and
         Supabase role.
         A column added to Staff later is added to that SELECT list in the same migration
         (a column grant does not cover new columns). The apps name the Staff columns they
         read; "select=*" is refused.
         Why: the hash cannot be turned back into the password, but it can be guessed offline
         as often as one likes, and people choose easy passwords. Example: Omar, a waiter,
         reads the owner's row with GET /rest/v1/staff?select=username,password_hash, tries
         all 1,000,000 six-digit PINs on his laptop in under an hour, and logs in as the owner
         with every permission; every refund he makes shows the owner's name. A row-level
         rule (id_business = the login's business) cannot stop this: it is his own business.
      2. Function rights: EXECUTE is taken from PUBLIC on every function (default privileges
         do the same for new ones) and granted to the login roles only on the functions the
         apps and the local server call. Internal functions are never granted:
         discharge_reservation, the trigger functions, the reconciliation and snapshot jobs,
         log_system_error.
      3. Every granted function is SECURITY DEFINER with SET search_path = '' (every table,
         type and function written with its schema: public.reservation), so it can write what
         its caller cannot. Trigger functions and internal functions set search_path = '' too.
         Why '' and not public, pg_temp: with a search path, a name like "reservation" is looked
         up at run time, so an object with the same name placed earlier in the path would be used
         instead; with full names nothing can be swapped in (owner's decision 2026-11-21, "do
         what is best for security"). (Replaced: SET search_path = public, pg_temp.) It takes id_business, id_staff and
         id_customer from the login (auth.jwt() / auth.uid()), never from its inputs, and
         limits every read and write to that id_business itself, because RLS does not apply
         inside it. Triggers and jobs do the same (BUSINESS ISOLATION RULE, below).
      4. These functions are owned by one role that bypasses RLS but does not own the tables:
         it may SELECT, INSERT and UPDATE them, and DELETE only on the SOFT-DELETE RULE's
         "may be hard-deleted" list, so even a function with a bug cannot hard-delete a bill
         or a payment. Tested on the hosted dev database (2026-11-22): the role can be created
         with BYPASSRLS, and the migration login must be made a member of it (0001), because
         there it is not a superuser and cannot otherwise hand functions to the role.
         On the cloud the function-owner roles (fasolya_api, fasolya_sync_apply) are members of
         Supabase's authenticated role (0060): that is how they may use the auth schema, so
         auth.jwt() and auth.uid() work inside every function. Supabase lets only its own admin
         grant USAGE on auth directly. Why: without it every function that reads the login failed
         on Supabase ("permission denied for schema auth"), and nobody could open a bill. On the
         local server 0001 creates auth.jwt() and grants it itself.
      5. apply_sync_batch has an owner role of its own that owns no other function. Why: the
         SYNC PUSH SESSION RULE fallback skips triggers when app.sync_push = on AND
         current_user is apply_sync_batch's owner; if record_payment had the same owner,
         anyone could set app.sync_push = on, call record_payment and skip every rule.
    The servers' own jobs on their own database (migrations, cron jobs, and the local
    server's sync, upload, log and print workers) are not logins and keep their own roles.
    Why: a permission check inside a function only stops people who go through the function.
    If a login could also write a table, the check could be skipped. Example: a waiter who
    may not give discounts ('corrections', 0262) is refused by set_discount, but with UPDATE rights on
    reservation_order he could set a saved line's price_sell to 0 himself: the bill drops to
    0, and no permission check or Log row sees it.
    (Replaced: older lines gave logins INSERT, UPDATE and DELETE policies on every table and
    limited only the DELETE privilege; see the RLS section and the SOFT-DELETE RULE.)

  BUSINESS ISOLATION RULE (closed decision, STRICT — no exceptions): a request made for one
  business reads and changes only that business's rows. Nothing done for business A ever
  reads, locks or changes a row of business B.
    1. Every table that belongs to a business has an id_business column. The ONE list of
       tables without one (scripts/check-consistency.py reads the next line and refuses any
       other sql/tables/ file that has no id_business column):
         NO ID_BUSINESS: business_type, access_list, business, customer, customer_contact, customer_location, customer_block, schema_migration, customer_push_subscription, login_attempt, passkey_signup, subscription_plan, country, city, admin_user, admin_backup_run, admin_alert_email, admin_push_subscription
       business_type and access_list are fixed lists shared by every business; Business is
       the business itself; the four customer tables belong to the customer's own account,
       not to a business; schema_migration is the server's own list of migrations it ran;
       customer_push_subscription belongs to the customer's account; login_attempt is saved
       before anyone is logged in, often for a link name no business has, and the address
       limit counts tries against every business together (LOGIN TRY LIMIT RULE); passkey_signup counts new customer
       accounts by address before any account exists (PASSKEY SIGN-UP RULE). country and city are
       fixed lists shared by every business and customer (CITY LIST RULE).
       admin_user, admin_backup_run, admin_alert_email and admin_push_subscription are Fasolya's own, for the admin
       app: an admin, a night's backup copy, an alert address and an admin's device belong to no business (ADMIN TABLE
       RULE). admin_action and admin_alert have an id_business, empty when the action or the problem is about no business.
    2. Every link between two business tables is a two-column foreign key:
       (id_business, id_<table>) REFERENCES <table>(id_business, id). The database itself then
       refuses a row of business A that points to a row of business B, even when a function
       has a bug.
    3. Every lock, read, sum, update and delete inside a function, trigger or job filters by
       id_business (WHERE id_business = ... AND ..., SELECT ... FOR UPDATE included):
         - a function called by a business's login (staff, owner, or the business's local
           server) takes it from the login (auth.jwt()), never from its inputs, as the
           RPC ONLY RULE says. If it also has an id_business input (e.g.
           list_deleted_customers), the input must equal the
           login's business, or it raises NOT_FOUND;
         - a customer function takes it from its p_id_business input, the business the
           customer is at (a customer login has no business of its own); point 5 limits
           what it may change;
         - a trigger takes it from the row it fires for (NEW.id_business / OLD.id_business);
         - a job (reconciliation, snapshot, cleanup) takes it from its p_id_business input,
           runs once per business, and is never granted to logins.
       Every formula in this document is for ONE business, also where a short form leaves
       id_business out (e.g. "SUM(amount_in_base_currency) WHERE type = 'debt'").
    4. Every id a function receives (a bill, an order line, a product, an invoice, a row to
       cancel) is looked up together with the caller's business. Not found there → RAISE with
       DETAIL code NOT_FOUND, and nothing is saved (ERROR LAYERS RULE). The answer is the same
       whether the id does not exist or belongs to another business.
       Why the same answer: a different one would tell the caller that another business has a
       bill or an invoice with that number.
    5. A customer request (the customer app's cloud functions, CUSTOMER FROM LOGIN RULE)
       changes only that customer's own rows: their joins, pending orders, chats and blocks,
       at whichever business they are. It never changes a business's own records (bills,
       order lines, payments, stock, menus, order tracking).
    Why: on the cloud the same id belongs to many businesses. Every local server numbers its
    rows from 1, and the rows it pushes keep their ids without moving the cloud's own counter,
    so a cloud-mode business gets ids that other businesses already use. RLS does not apply
    inside functions (RPC ONLY RULE), so nothing else catches a missing id_business. The
    local server holds one business only, so the mistake never shows there.
    Example: Riva's restaurant (hybrid) has a closed 85,000 IQD bill 412 on the cloud. Adam's
    café (cloud mode) gets its own bill 412 and adds a 6,000 IQD coffee. A totals trigger that
    adds up "the lines of bill 412" puts Riva's dinner on Adam's bill (91,000); an overpay
    check that adds up "the payments on bill 412" sees Riva's 85,000 and refuses Adam's real
    6,000 payment; a nightly job without id_business rebuilds Adam's drawer from every
    business's cash.
    How it is checked: scripts/check-consistency.py (point 1), and the SQL is tested on a
    cloud database that holds two businesses using the same ids (CLAUDE.md, Build order
    step 1).

  ADMIN TABLE RULE (owner's decision, 2026-12-20, STRICT): every table of the admin app (Fasolya's own team watching
  every business: its subscription, its shop PC, the system's errors and alerts) is named admin_<what it holds>.
    1. The name: admin_user, admin_action, admin_backup_run, admin_alert, admin_alert_email, admin_push_subscription. A
       table with a column pointing to an admin (id_admin_user...) is an admin table and is named so.
    2. Cloud only (WHERE EACH TABLE EXISTS, group 3): the admin app talks only to the cloud, and a shop PC has no admin.
    3. No login has any right on them: RLS on, no policy, no grant, and none for the sync account either (0378 takes back
       the rights it gets on every new table). Only admin functions read or write them, each starting with fn_admin_login
       (ADMIN LOGIN RULE, below), as staff functions start with fn_staff_login.
    4. Every change an admin makes leaves an admin_action row in the same transaction, with the admin's reason.
    Why the name: the owner tells the admin's tables apart from the businesses' at a glance, and none is mixed with them.
    Example: admin_alert_email sits with the other admin_ tables in every list, never between business_location and
    business_payment_gateway, where it would look like a business's own setting.
    How it is checked: scripts/check-consistency.py refuses a table pointing to an admin whose name does not start
    with admin_, and an admin_ table that is not cloud only; sql_test/attack/117_admin_tables.sql checks every admin_
    table of the database for RLS, no policy and no right for any login.

  ADMIN LOGIN RULE (owner's decision, 2026-12-20, STRICT): who may use the admin app, and how.
    1. An admin is a row of admin_user not switched off (disabled_at NULL), linked to one Supabase login. The admin signs
       in with a 6-digit code sent to the email, as an owner does (EMAIL CODE LOGIN RULE); a password login made through
       Supabase's own sign-up counts for nothing (EMAIL_LOGIN_NEEDED). POS, shop PC and customer logins are never admins.
    2. The first admin is support@fasolya.com, written by migration 0379 with no login yet; every other admin is added by
       an admin (admin_add_admin). The first sign-in with that email's code links the login to the row (admin_sign_in).
       Why: a row cannot be typed in by hand (SQL FIRST RULE), and only the code proves the person reads that mailbox.
       Why the company mailbox: no personal email in the repo, and whoever runs Fasolya's mailbox can always get in.
    3. Every admin function starts with fn_admin_login. Reading needs the email login. A change (a month, an admin, an
       alert address) needs that code typed in the last 10 minutes (ADMIN_CODE_NEEDED), and takes the admin lock, so admin
       changes run one after another. Why 10 minutes, where an owner has none (OWNER REAUTH RULE): an admin login reaches
       every business. Example: an admin's laptop left open in a café; whoever sits down can read, but cannot add a month
       without a new code from the admin's mailbox.
    4. An admin is switched off (admin_disable_admin) or deleted (admin_delete_admin, owner 2026-12-20, 0391), never by
       themself (ADMIN_SELF). A deleted admin is gone from the app's list and refused like a switched-off one (disabled_at
       is set with deleted_at); the row stays, so admin_action keeps who did what. support@fasolya.com is never switched
       off or deleted (ADMIN_KEPT; the table refuses it too, admin_user_kept_check), so one admin is always left.
       Why: it is Fasolya's own mailbox, the admin that can always get in. Example: a new admin deletes it by mistake; the
       next admin to leave would leave nobody who can open the app. A switched-off or deleted admin's devices are
       forgotten, and their open app signs out at its next call (any "not an admin" answer) or within a minute (it asks
       again every minute). Added again, they are on the list again and sign in again with a new code.
       (Replaced, owner 2026-12-20: "an admin is never deleted, only switched off".)
    5. A change that is already so (the same admin or address added twice, switched off or deleted twice) answers "already" and
       saves nothing, so a "Try again" after a lost answer saves once without a request key (REQUEST KEY RULE).
    6. What the admin app calls a business's status and activity is defined once, in fn_admin_businesses (0381), read by
       both the list (admin_list_businesses, TABLE READ RULE) and the overview (admin_business_counts), so their numbers
       always agree: closed; unpaid (subscribed_until empty or past, exactly what the cloud's write gate refuses); in its
       free month; else paid. Active means a change saved in the last 7 days (a Log row) and not closed. Why the Log and
       not logins: a login proves the app was opened, a Log row that work was saved.
       How a shop PC is doing (when it last reached the cloud, changes waiting, OUT_OF_TOUCH / STUCK / SWITCH_REFUSED) is
       likewise defined once, in fn_shop_pc_health (0382), read by the owner's Shop PC card (get_local_server_status) and
       the admin app's table (admin_list_shop_pcs), so Fasolya's team and the owner never see two answers.
    7. What no login calls has no login to check, and is granted to no login (REVOKE FROM PUBLIC): the nightly backup
       workflow's report (admin_record_backup, 0383), run with the database owner's connection it copies through.
       Why: an app or shop PC that could call it could say a backup was made when none was. Example: a fake report every
       night would hide the missing copies of 16 to 19 December 2026.
       A backup is missing when no copy was reported in the last 26 hours (admin_list_backups), one night plus the
       workflow's own delay. Why 26 and not 24: GitHub may start the 00:17 run up to an hour late.
    8. Opening an alert (admin_mark_alerts_seen, 0384) needs no fresh code and keeps no admin_action row, as an admin's
       device does not (admin_save_push_subscription): it changes nothing a business or an admin owns, only the bell's
       count, for every admin. Why: asking for a new code to clear the bell would only teach admins to leave it full.
       The alert sender's own functions (admin_alert_batch, admin_alert_done, 0385) are like point 7: granted to nobody,
       called with the database owner's connection by cloud/functions/admin-alert-sender.

  ADMIN ALERT RULE (owner's decision, 2026-12-20: "notifications in the app and by email"): what Fasolya's team is told,
  and how often (0385).
    1. Every 5 minutes (check_admin_alerts, pg_cron) the job (fn_admin_find_alerts) looks for: a critical error (a
       system_error_log row with severity critical that reached the cloud in the last 24 hours, by its received_at, one
       alert per error code at one business, or at no business for a customer's own account); a silent shop PC and a stuck sync (fn_shop_pc_health: OUT_OF_TOUCH; STUCK
       or SWITCH_REFUSED), for open businesses; a missed nightly check (an open cloud business, made over two days ago,
       whose run_daily_jobs has not done yesterday by 03:00 in its time zone; a hybrid business's check runs on its shop
       PC); notifications waiting over 15 minutes in push_outbox that no device has yet (0403: a row some devices have,
       waiting only for one busy device, is no alert; before, Sara's slow phone told every admin "push not sent" for
       Riva; one given up after two tries with no answer is not waiting any more, it is PUSH_NO_ANSWER in system_error_log); and no backup in 26 hours (ADMIN LOGIN RULE point 7).
    2. One alert per problem, never one per look: the same problem found again while its alert's last_at is under an
       hour old moves that alert on (an error counts up its times; a state moves last_at); seen again after an hour of
       quiet, it is a new alert. Why: without it a shop PC silent all night would be emailed every 5 minutes; with it,
       once, and again only if it comes back after it was fixed. Example: a bug fails 500 times in an hour at Riva; one
       email says "Critical error · Riva · INVALID_VALUE · 500 times".
    3. Each alert is emailed to every address of admin_alert_email and pushed to every device of an admin not switched off,
       once each, tracked apart (email_sent_at, push_sent_at): a failed email is tried again on the next wake without the
       push going twice. An alert not sent within a day is no longer sent (the bell still has it). The email holds the
       problem, the business's name, the error code, how often, and the link to the admin app's Alerts page; never a
       customer's or a business's data beyond its name. Why: emails are kept by other companies' servers.
    4. Every admin sees the same bell: opening an alert marks it seen for all (admin_mark_alerts_seen, point 8 above).
    5. The job runs alone: it takes the admin key space's lock pg_advisory_xact_lock(3, 1) first (LOCK BEFORE READ RULE,
       the admin lock's line).
    6. A critical error is found by when it reached the cloud (system_error_log.received_at, the cloud's own clock, 0387,
       0388), never by when it happened (created_at, the shop PC's moment); an alert's first_at and last_at are when its
       rows arrived. Why: a shop PC offline for a day sends its rows when its internet is back, already older than the 24
       hours read. Example: Riva's PC fails critically on Friday at 21:00 and is offline until Sunday at 10:00; the row
       arrives at 10:00 and is alerted at 10:05. (Replaced, owner 2026-12-20: such a row was never alerted.)

  DATABASE IS THE GATE RULE (owner's decision, 2026-11-23, STRICT — non-negotiable): the database is the real boss and
  the gate for everything; the apps and the local server program are only a front line and a backup.
    1. Every rule about what may be saved (a value's range, which columns go together, uniqueness, no overlap, a state
       that may follow another, a balance that may not go below 0, rows that may never change) is held by the table
       itself wherever Postgres can express it: NOT NULL, CHECK, UNIQUE (also partial and on expressions such as
       lower(email)), EXCLUDE, two-column foreign keys (BUSINESS ISOLATION RULE), and guard triggers for rules that span
       rows or tables. It holds for every writer: every function, every trigger, sync pushes, jobs.
    2. The database functions check the same rule first, only to answer with a friendly error code (ERROR LAYERS RULE)
       and to take their locks in order. A function's check is never the only one.
    3. The apps (Next.js) and the local server program check only to help the user: disable a button, show a message
       before sending. They are never trusted, and no rule lives only there.
    4. What a table cannot hold, the database functions and RLS hold, never app code: who may do it (the login, its
       business and its permissions: RPC ONLY RULE, STAFF STILL ACTIVE RULE) and what a request may contain (MINIMUM
       INPUT RULE, REQUEST VALIDATION RULE).
    5. A new rule gets its table rule in the same change as its function check, with an attack test that writes the
       bad row straight into the table, past the function, as the functions' owner would, and is refused (ATTACK TEST
       RULE). Once real shops exist, the SAFE CONSTRAINT RULE only decides how a new table rule reaches their
       databases (repair first, NOT VALID, two updates on synced tables); it never makes a function check enough.
    6. Audit of 2026-11-23: every rule the functions raised was checked against its table. Moved into the tables:
       overlapping bookings and look-alike supplier emails (0067); no new line on a closed bill except the kept part of
       a return, a ready line stays ready there, a new line needs an active product, a customer who owes is never
       removed, a new debt only on an active customer, write-offs, forgiven debts and corrections carry a note, change is
       cancelled only after its payment, no stock for a dish cooked to order, only a pending booking changes and none is
       cancelled with an open deposit bill, an open bill only on an available place and such a place is not closed,
       usernames and the business email in lowercase (0068); an app order's final status and a gifter never change, chat
       and debt answers are final (0069). Tested by writing each bad row straight into its table
       (sql_test/attack/22_database_gate.sql). Held by the functions and RLS, as point 4 says: permissions and logins,
       "you are not seated", weak passwords, request keys, the owner's email login, and the sync checks.
       Since then: a menu section's or product's name filled in at least one language, a section removed only when it
       holds no active product, and no active product put in a removed section (0123: NAME FILLED RULE, SECTION EMPTY
       RULE).
  Why: a function can be skipped or broken by the next change; a table rule cannot. Example: "no overlapping bookings"
  lived only in create_booking and update_booking; a future "move booking" function that forgot it would have let room
  12 be booked Mon–Wed and Tue–Thu, both guests paying deposits. Since 0067 the table refuses it.

  NAME FILLED RULE (owner's decision, 2026-11-27, 0123): a name the business writes in its languages ({en, ar, syr, ku}:
  a menu section, a product) says something in at least one of them; blanks (spaces, tabs, new lines) count as nothing.
  The four keys must still all be there (an empty one is saved empty and shown as another filled language). Held by the
  tables (trg_menu_guard, trg_product_menu_guard, both through fn_name_filled, skipping sync pushes), checked first by
  create_menu, update_menu, create_product and update_product (NAME_REQUIRED); the Menu page asks for it before sending.
  Only a new or changed name is checked, so a row saved before 0123 with no name can still be removed.
  Why: a product with no name is an empty line on the bill and the kitchen ticket. Example: a "Try again" from an old app
  saves {"en":"","ar":"","syr":"","ku":""}; the waiter sees an empty row and cannot tell what the table ordered.

  SECTION EMPTY RULE (owner's decision, 2026-11-27, 0123): a menu section is removed only when no active product is in
  it (SECTION_NOT_EMPTY), and an active product is never put in a removed section, new or moved (the functions:
  NOT_FOUND; the table: SECTION_REMOVED). Held by the tables (trg_menu_guard, trg_product_menu_guard, skipping sync
  pushes), checked first by update_menu, create_product and update_product; the Menu page turns Remove off while a
  section holds a product. Locks: update_menu locks the section FOR UPDATE before counting its products; create_product,
  update_product and the product guard take it FOR SHARE, so a removal and an addition at the same second never both
  pass (sql_test/attack/concurrency.sh races 18-20). A product left in a removed section before 0123 can still be changed
  and removed there.
  Why: a removed section that still holds products keeps selling them and printing their orders on its printer, while
  the owner can no longer see or rename it. Example: Ali removes "Bar" with Beer still in it; Beer stays on sale and
  prints at the bar, but no screen shows the Bar any more.

  REQUEST VALIDATION RULE (closed decision, STRICT — no exceptions): no request is ever
  trusted. Every function, for every table, first validates the request against the actual
  rows in the database, and writes only when every check passes; otherwise it RAISES with a
  DETAIL code and nothing is saved.
    - It locks and reads the real rows it acts on (LOCK BEFORE READ RULE) and checks each
      condition the action needs: the row exists in the caller's business (NOT_FOUND), its
      current state still allows the action (an order line still active, a bill still open,
      a status still 'pending'), every referenced row exists and is usable, and every value
      is in range.
    - What the screen showed, and what the request says about the row, count for nothing:
      only the row as it is in the database at that moment decides.
    - A list in a request (the items of an order, the lines a waiter refuses, the items that come back, a name in four
      languages) is checked item by item: its shape (an object, whole-number ids, number quantities, text notes) and that
      every row it names is a row of what is being changed. One bad item refuses the whole request (INVALID_VALUE); an
      item is never skipped. Guard: sql_test/attack/55_list_inputs.sql L09 lists every function a login can call that
      takes a list, with where its items are checked (0192, 0193). Why: approve_online_order_cloud skipped a refused
      line that was not in the order, so it approved the whole order. Example: the waiter refuses Sara's drink, the
      request names a line of another order, and the drink is billed and sent to the bar.
    - Triggers and constraints stay as the backstop; they never replace these checks.
    Why: two tablets, a slow reply followed by "Try again", or a changed app can send a
    request that no longer fits the row. Example: cancel_order_line ran
    "UPDATE ... WHERE id_business = ? AND id = ?" without checking the line was still
    active; a second cancel of an already-cancelled cola changed it from "put back" to
    "wasted" while the stock still counted the can as returned.

  REQUEST KEY RULE (closed decision, 2026-11-22): "Try again" after a slow reply never saves the
  same action twice.
    - What went wrong before: the app gives up waiting after its time limit and shows "Try
      again" (CLAUDE.md section 9), but the first request may already be saved; only the reply
      was lost. The retry was a new, valid request, so every check passed and it was saved again.
      Example: table 5's bill (reservation.final_total 65,000) is paid in parts. A friend pays
      20,000 cash (reservation_transaction.amount 20,000); the Wi-Fi drops before the reply; the
      cashier taps "Try again" and a second 20,000 row was saved: reservation.paid 40,000, and
      the drawer (business_summary.balance) 20,000 more than it holds.
    - The fix: when staff or a customer tap a button that saves something, the app makes one
      random key for that tap (newRequestKey, shared/services/request-key.ts: crypto.getRandomValues, never
      crypto.randomUUID, which the emergency page's plain http does not allow) and keeps it IN MEMORY only, never in the
      browser's storage. "Try again" sends the same key. Once the reply says "saved", the app
      forgets it; the next tap gets a new key. Opening a window is not forgetting it: the key stays until the
      action is saved (2026-12-11), or until its window is closed after a failed save, which cancels it (FREEZE RULE below).
      Example: reservation_transaction.amount 20,000 is saved, its reply lost; the cashier taps Try again: the same key, so
      reservation.paid stays 20,000, not 40,000. Closing Pay instead and saving 20,000 again saves it twice, the cost the
      owner accepted (FREEZE RULE below); the Bill, read again after the failure, already shows the first 20,000.
      Each action on each record has its own key, and a save forgets only its own (2026-12-15; before, most pages kept one key
      that any save cleared). Example: 50 boxes (product_finish.quantity) are saved on invoice 12, the reply lost; staff change
      the invoice's due_date, then save the 50 again: the same key, so the stock stays 50, not 100.
      A key kept through a closed window is said, never answered "saved" in silence (owner, 2026-12-15; RequestKeys,
      shared/services/request-key.ts): its save may be that retry or a new action with the same values, and the database
      answers both with the first try's result. So the window stays open with SAVED_WITH_EARLIER ("Saved as one with your
      earlier try, whose answer was lost. Is this another one? Tap the button again.") and the next tap gets a new key; the
      Bill's Send the same once its dishes were cleared. Why: the second of two equal actions was lost while the screen said
      it was saved. Example: expenditure.amount 5,000 to Ali is saved at 14:00, its reply lost and the window closed; at 16:00
      a second 5,000 to Ali was answered "Expense saved" with no row added, so the drawer held 5,000 less than
      business_summary.balance. Guarded by apps/staff/app/request-key.test.ts.
      FREEZE RULE (owner, 2026-12-16): after a save fails, its fields freeze. "Try again" sends the
      exact same request with the same key; to change anything, staff cancel (close the window; on
      the Bill, Clear) and start fresh with a new key. The rule is owned in one place
      (RequestKeys.freeze / frozen / cancel, shared/services/request-key.ts, and Modal's `frozen`
      prop, which disables the window's body; a page asks per thing, frozen(which): the Bill's dishes
      freeze only for a failed Send, its windows only for their own save, so a failed Send never locks
      Take payment, 2026-12-18); the seven pages that save (Bill, Bookings,
      Expenses, Customers, Suppliers and Supplier, Inventory, Corrections) only wire it. Why: the
      key does not carry the typed values, so changing a value after a lost reply and retrying
      with the same key made the database answer with the first try's result: the screen said
      "saved" and the change was never saved. Example: a stock movement's note is corrected after
      a lost reply and retried; the movement kept its old note and the screen said saved. The cost
      the owner accepted: cancelling after a reply was lost on a save that did land, then typing
      the same thing again, saves it twice; the duplicate is visible and cancellable, and
      blocking cancel would trap staff with frozen fields.
      Only when no answer came, on every staff page (owner, 2026-12-18; RequestKeys.failed): the codes that say no answer
      came (NO_ANSWER, shared/services/errors.ts: OFFLINE, TIMEOUT, UNKNOWN, DATABASE_AWAY, DATABASE_BUSY, CLOUD_UNREACHABLE,
      EMERGENCY_CLOSED) freeze; any other code is the database's refusal, and since every keyed function the staff app calls
      looks its key up before it refuses anything (guarded by apps/staff/app/request-key.test.ts; remove_discount checks
      only its inputs first), it saved nothing: the key goes, the fields stay open.
      Why: "Lower the number" over a locked number. Example: product_finish.item_left 2, 3 typed; Save sent 3 again until
      the window was closed. A new keyed function checks after its key, or the guard refuses it.
      If the app is closed before the reply, the key is
      gone and a new tap is a new action (owner's decision: staff then check the bill and cancel a
      duplicate, cancel_transaction, cancel_order_line, cancel_movement).
    - In the database: every function that adds rows takes p_request_key uuid (the list: the
      functions marked [K] in their sql/rpc/ files). Right after the business lock it inserts the
      key into request_key (UNIQUE (id_business, request_key)):
        - new key → the function runs and saves its result on the request_key row;
        - key already there, same function and same inputs → nothing is saved again, and the
          first result is returned, so the app shows "saved";
        - key already there with other inputs → REQUEST_KEY_REUSED, nothing saved. The screen
          says "Your first try was already saved. Check what the screen shows now before trying
          again." (the key exists only if the first try was saved: a refused one saves no key), and
          the staff app shows what was saved and gives the next tap a new key. Example: the
          first 20,000 was saved, the reply was lost, and the cashier changed the amount to 25,000
          before tapping "Try again".
      A retry that arrives while the first try is still running waits on the UNIQUE index: if the
      first commits, the retry finds the key; if it failed, the retry runs normally.
    - Why a random key and not the row's values: two real actions can look exactly the same (two
      friends paying 20,000 each to the same cashier, a second round of the same 2 beers), and
      the database cannot tell them from a retry. Only the tablet knows a tap was retried.
    - Already safe without a key: cancels (the second finds the row already cancelled, REQUEST
      VALIDATION RULE; the money, stock and order cancels below also take a key, so Try again shows the first result),
      online approvals (UNIQUE on
      reservation_order.id_reservation_order_pending).
    - cancel_transaction takes a key too (0231, last input, DEFAULT NULL so an older app still cancels). Nothing was saved
      twice without it, but the retry answered ALREADY_CANCELLED although the first tap had worked. Example: on slow Wi-Fi
      the cashier cancels a mistyped payment, the reply is lost, Try again says "Already cancelled", and they call the
      manager to find out whether it worked; now Try again shows "Cancelled".
    - cancel_movement, cancel_invoice_transaction, cancel_expenditure and cancel_add_take_money take a key the same way
      (0248), so every money and stock cancel answers Try again with its first result. Example: the manager cancels a
      mistyped 50,000 expense, the Wi-Fi drops, and Try again showed "Already cancelled"; now it shows "Cancelled".
    - cancel_order_line, cancel_online_order and remove_discount take a key the same way (0251); the same key with the
      other wasted choice is REQUEST_KEY_REUSED, since put back and wasted move stock differently. Example: a waiter cancels
      table 4's burger on slow Wi-Fi and Try again said "cancelled on another device"; an app order's said "Someone else
      moved this order", read as gone out for delivery. An app order already cancelled now answers ALREADY_CANCELLED.
    - open_bill takes a key too (0106). A table's second call already returned its open bill, but a
      takeaway has no place to match, so a lost reply opened a second bill. Example: the cashier taps
      "New takeaway", the Wi-Fi drops, she taps "Try again": two empty takeaway bills were open.
    - request_key is BOTH, NOT SYNCED (WHERE EACH TABLE EXISTS): a retry always goes to the server
      that took the first try. Rows older than 2 days are hard-deleted by the nightly job
      (SOFT-DELETE RULE). Why safe: nobody taps "Try again" two days later.
    (Replaced: RETRY DUPLICATE, an open issue the owner had left for later on 2026-11-20.)

  INPUT SIZE RULE (closed decision, owner, 2026-11-23): text that anyone who signs up can send has a size limit, held by
  the table (DATABASE IS THE GATE RULE) and checked first by the function for a clear message (INVALID_VALUE):
    - an app order's note (reservation_order_pending.note, checkout_order): at most 500 characters;
    - a staff order line's note (reservation_order.note, send_order): at most 500 characters (0099, 0100; staff
      notes print on the kitchen ticket just like app notes);
    - the items of one "Send" (send_order): at most 1,000 different items (0112). A quantity is never limited: 60
      colas, or 500 cans of oil, are one item. Held by the function only: it is the size of a request, not a rule
      about a saved row. Why: send_order holds the business lock while it saves, so one huge send froze every other
      tablet. Example: a broken tablet sends one hummus 50,000 times; nobody can pay or close a table for minutes.
      A fixed number, not an owner setting (owner, 2026-11-25): no real table, room or basket reaches it.
    - the items of one app checkout (checkout_order): at most 1,000 different items, TOO_MANY_ITEMS (0143), checked before
      the business lock is taken. Why: the same lock is held while the order is saved, and anyone who signs up can check
      out. Example: one checkout of 20,000 items held Riva's lock for 3.5 seconds, so no waiter could send, pay or close a
      bill, and it left 20,000 waiting lines on her Online orders screen.
    - a chat message (customer_chat_message): encrypted on the phone (`CHAT ENCRYPTION RULE`, 0298): `ciphertext` is
      base64 of 24 to 5,600 characters (up to 1,000 characters of plaintext) and `iv` is 16 base64 characters (12 bytes);
      plaintext `p_body` is refused (`CHAT_NOT_ENCRYPTED`);
    - a push subscription (customer_push_subscription, staff_push_subscription, save_push_subscription): endpoint at
      most 2000 characters, p256dh and auth_secret at most 200 each (a real one is a few hundred characters); only a real
      push service's address, at most 10 a person (PUSH RULE point 9).
    Names, nicknames, phones and addresses already have their limits in their column types (varchar). A menu section's
    or product's name (jsonb, one text per language) is exactly en, ar, syr and ku, each at most 120 characters
    (fn_name_valid, 0193): the functions refuse more, and since 0239 the tables too (menu_name_valid_check,
    product_name_valid_check; SAFE CONSTRAINT RULE: the functions first, the tables in a later update).
    Why: without a limit one request can fill the database and the screens. Example: someone writes a note of a million
    characters on one app order; Riva's waiting-orders screen slows down, and once approved the kitchen printer prints
    metres of paper. (0083)

  NUMBER LIMIT RULE (0144, 0145, 0433): a quantity a person sends has at most 3 decimals and is below 100,000,000,000 (every
  quantity column is numeric(14,3)); a money amount, typed or worked out (a payment, change, tip, price, cost, discount, a
  line's price times its quantity, a batch's total or its cost of one), is at most 1,000,000,000,000,000 and has at most 3
  decimals (MONEY IS A NUMBER RULE). Otherwise QUANTITY_DECIMALS, AMOUNT_DECIMALS or NUMBER_TOO_BIG, and nothing is saved. Held by fn_check_quantity and
  fn_check_amount, called by every function that takes such a number, and for money rows and batches by the tables' own
  triggers (the four ledgers' fill_base triggers on both typed and converted base/invoice amounts, 0433; fn_product_finish_set_cost_base; a product's whole stock in
  fn_product_apply_item_left, an invoice's whole total in fn_invoice_apply_stock, 0348, and a bill's cumulative total/profit in fn_reservation_apply_line, 0433).
    Why: such numbers got a bare database error or were rounded quietly. Example: 0.0004 of a dish became 0.000 and was
    refused with "Something went wrong"; 1.0006 was sold as 1.001; a slip of the finger with 19 digits failed deep in a
    total with "bigint out of range". The limit is far above any real bill, and keeps every total far inside numeric(19,3).

  UNIT RULE (owner, 2026-12-16; 0365-0367): a product's unit is piece, kilo or litre, chosen when
  the product is made; none chosen means piece. Portion, tray, gram and millilitre are gone:
  create_product, update_product and fn_receive_lines refuse them (INVALID_VALUE), existing
  portion/tray products became piece, and gram/millilitre products became kilo/litre with every
  quantity divided by 1000 and every price and cost of one unit multiplied by 1000 (the same
  amount, the same money). Piece is whole numbers only, refused in the database itself
  (fn_quantity_whole_piece, QUANTITY_WHOLE) on a batch, a movement, a bill line and, on the
  cloud, a pending online line; kilo and litre keep fractions. Sync pushes skip the guard, so a
  row saved on the local server never stops the queue on the cloud. The enum keeps the dead
  values; nothing can write them.
    Why: seven units made staff choose between gram and kilo for the same flour, and a counted
    thing sold in fractions breaks the money. Example: 0.001 of a 150,000 phone billed as 0 and
    left 9.999 in stock; 1.5 kg of rice is normal and stays allowed.
    (Replaced owner 2026-11-24: a fraction was allowed for every unit.)

  MINIMUM INPUT RULE (closed decision, STRICT — no exceptions): a function takes only the
  minimum: what the user alone can know. Everything the database already knows is read from
  the database, never taken as an input.
    - Inputs are only: which row the user picked (a bill, a product, a line, a payment to
      cancel), how many, the money handed over and its currency and method, the user's
      choice (put back or wasted, refund way), and free text (a note, a reason). Example: an
      order line takes only the bill, the product, the quantity and a note.
    - Never inputs: prices, costs, totals, exchange rates, batches, the business, the staff
      member, the customer, the bill's currency or type, dates, flags, counters, or any id of
      a row the database can find itself.
      A cost or a batch is an input only where the user alone knows it: the supplier's price
      when stock is received or corrected (receive_stock, correct_batch, and the "total" of each line of
      create_invoice_with_stock and receive_stock_lines: INVOICE LINES RULE), and the batch staff
      physically found damaged, expired, returned or used (record_damage, record_write_off,
      record_return_to_supplier, record_consumption). A sale never takes a price, cost or
      batch: fn_place_order_line reads them (LINE PRICE RULE, FEFO/FIFO). The function reads them from the database (and the
      business, staff member and customer from the login, RPC ONLY RULE).
    - Every input that remains is still checked against the database before anything is
      written (REQUEST VALIDATION RULE).
    - The request key (REQUEST KEY RULE) is also an input: it is not data about the action,
      only the label of one tap, which only the tablet knows.
    - The one kind of value that is not from the user: what the business's own server reads
      from the cloud for a step the local database cannot read (approve_online_order gets the
      pending lines this way, CUSTOMER ID RULE). The tablet sends only the order and the lines
      it unticked; the server, never the app, supplies those values. The database enforces it:
      no login can call approve_online_order or fn_place_order_line with values of its own
      (approve_online_order, WHO MAY CALL IT).
    Why: every extra input is something a changed app or a wrong tap can fake. Example: if an
    order took the price, a 15,000 IQD grill could be billed at 1,000; if it took the batch,
    a waiter could sell from the newest batch and leave the older one to expire; if a payment took the staff member, a cashier could put
    a payment on a colleague's balance.
    How it is checked (ATTACK TEST RULE, 2026-11-22): sql_test/attack/11_input_list.sql holds the ONE list
    of every input of every function a login can call, each with its kind: the row picked, how many, the
    money handed over / given back / refunded / written off, its currency, its method, the user's choice
    (a status, a flag such as "active", a type, a booking's time), free text, a list (with the only keys the
    function may read from it), the request key, what the device itself knows (its push address and keys),
    or a value the business's own server supplies. Two kinds are allowed only where this rule names them:
    a price, cost or rate only in the functions whose whole job is to set it (set_product_price,
    set_product_prep_cost, set_exchange_rate), and the supplier's price (what the supplier charged for a
    batch, BATCH TOTAL RULE) only in receive_stock and correct_batch, and as the "total" key of the lines of
    create_invoice_with_stock and receive_stock_lines (INVOICE LINES RULE). The test reads the real database: a new function, a new input or a renamed one fails
    until it is on the list, and an input whose name speaks of a price, cost, rate, total, balance or saved
    stock fails unless it is one of those two kinds.
    From a list the user sends (a json input), only the keys written next to it may be read: by the function itself, and
    by every inner function it hands the list to (owner, 2026-12-08: close_bill's p_debts reaches fn_close_debts, refund_bill's
    fn_money_back). A key an inner function reads from the database's own answer is written in the test with its why.
    Why: an inner function reading a "rate" key from p_debts would let a tablet refund dollars at a rate of its own, while
    the check of the called function alone still passed.
    Why a list and not only a scan of names: the scan (F01) looks for the names it expects. Example: a new
    "sell by weight" function taking p_unit_price would pass the scan, and a waiter could bill a 15,000 IQD
    grill at 1,000; on the list it must be written down with its kind, where it fails.

  ATTACK TEST RULE (closed decision, STRICT — no exceptions, owner 2026-11-22): every change to a table or
  function, and every new one, comes with attack tests in sql_test/attack/ that try to get around it, in the
  same change. They try, as a real attacker would: a login without the permission, another business's ids
  (BUSINESS ISOLATION RULE), another customer's rows, a row in a state that no longer allows the action (a
  closed bill, an already-cancelled line), bad values (NULL, 0, negative, NaN, huge, wrong JSON), extra
  inputs or keys the function must ignore (a price in a checkout line), writing the table directly, and a
  "Try again" with the same request key. Each refusal must return its error code and save nothing
  (atk.refused compares every table before and after).
    - The database must not trust anything from a request: the function validates first (REQUEST
      VALIDATION RULE) and takes only the minimum (MINIMUM INPUT RULE); these tests prove it does.
    - Enforced, not only written:
        - the input list (MINIMUM INPUT RULE, How it is checked) fails on any function or input that is
          not on it;
        - the catalog guards fail on a new function or table that skips a rule: every function has its
          login gate (00_permission_matrix.sql), no login writes a table directly and every writer leaves a
          Log row (04_direct_writes_and_functions.sql);
        - scripts/check-consistency.py refuses a commit that adds a migration without adding or changing
          a file in sql_test/attack/;
        - STORED TOTALS CHECK (owner, 2026-12-10): sql_test/attack/run.sh ends every file, just before its
          finish(), with atk.drift(): every stored total (business_customer.debt, business_summary.balance,
          tips, debt and customer_debt, reservation.paid and final_total, the invoice and supplier totals, the
          stock left) must equal what its rows add up to, or the file fails. It is added by the runner, so no
          file can forget it. Why: a test that checked only the rows passed while a stored total was wrong.
          Example: a debt paid with $3.82 back left business_customer.debt = 4.2 while its rows said 0, and
          every test passed (fixed in 0280). A test that pushes money rows alone by sync sends the shop PC's
          totals after them (atk.push_totals), as a real shop PC does.
    - The commit check cannot judge whether the tests are good; the review of each change still must.
    Why: a rule that no test tries is broken silently by the next change. Example: set_line_done was written
    without the "bill still open" check every other function has, and no test tried it, so a cook could set a
    paid table's burger back to "not ready".

  ATOMICITY — how the guarantee is actually met:
    Every trigger on a money table is a GUARD or a COMPUTE:
      - GUARD triggers RAISE EXCEPTION on any violation (overpay, wrong
        currency conversion, deleting a ledger row, a closed bill that no
        longer balances, un-deleting an order line, insufficient balance, etc.).
      - COMPUTE triggers (fn_reservation_apply_line,
        fn_business_summary_recompute, fn_invoice_recompute_*, etc.) never
        RAISE for business logic — they only recompute derived caches.
        They CAN raise on a real bug (FK violation, missing row) — that is
        fine, it rolls back.

    PostgreSQL guarantees atomicity across all triggers and DML inside one
    transaction. If ANY trigger or statement in the transaction raises,
    EVERY prior INSERT / UPDATE / DELETE / trigger side effect is rolled
    back. The database is left exactly as it was before the transaction
    started — never half-applied.

    Therefore:
      - Cancelling a reservation with a sold order line and a payment
        reversal: if the balance check fails, the reservation is NOT
        cancelled, the order lines are NOT touched, the reversal rows
        are NOT inserted, the business_summary is NOT updated. One
        consistent "no" to the caller.
      - The app must not wrap multiple function calls in its own
        transaction and commit between them, or the guarantee breaks
        per-call. One operation = one function call = one transaction.
      - Any new trigger added to a money table MUST either be a pure
        recompute or RAISE with a specific message on failure. Silent
        `RETURN NULL` / `RETURN NEW` skipping a check is forbidden.

  LOCK BEFORE READ RULE (closed decision, STRICT — no exceptions):
    Every INSERT or UPDATE whose result depends on another value in the database (a
    status, a total, a balance, a stock level, a counter, "is this bill still open",
    "does this already exist") MUST lock what it depends on BEFORE reading it, in the
    same transaction. Never read, decide, then write without the lock.
    How:
      - A single row it reads: SELECT ... FOR UPDATE on that row first.
      - A value computed from many rows (a sum of lines, payments, movements): lock the
        ONE parent row that every writer of that group also locks (the Reservation for
        its lines and payments, the Invoice for its payments, the product_finish batch
        for its movements, the product for its batches, the business_customer for its
        debt). Writers of the same group then queue behind each other.
      - "Only one may exist" checks: a UNIQUE constraint or partial unique index, so the
        database itself refuses the second row.
      - A one-statement compare-and-set is allowed instead of a separate lock, because
        the UPDATE locks the row itself: UPDATE ... SET status = 'approved'
        WHERE id = X AND status = 'pending' (0 rows changed = someone was faster).
    Lock order, always the same, so two transactions never wait on each other in a
    circle (a deadlock, which Postgres resolves by cancelling one cashier's action):
      business lock (fn_block_on_lockdown, both servers)
      → place (a booking's place, BOOKING OVERLAP RULE) → booking → Reservation (the bill) → its debt requests (held by the
        bill: DEBT CONFIRMED FIRST RULE point 11) → business_customer → customer_order_tracking
      → product → menu (the product's section, FOR SHARE: SECTION EMPTY RULE, 0123) → product_finish (batch)
      → product_price (read with FOR SHARE) → Invoice → supplier (FOR SHARE by an invoice change, FOR UPDATE by its
        removal: REMOVED SUPPLIER RULE, 0259)
      → business_supplier_summary → business_summary (the row's own currency first,
        the base-currency row last).
    An app customer's own Customer row (cloud) comes right after the business lock and before any bill:
    join_reservation, request_chat, block_customer, delete_customer_account and leave_table (0109) lock it first (ONE PLACE RULE,
    0105); no function holds a bill while it waits for a Customer row, except one: a bill close
    (fn_discharge_join_tables, 0111) locks the Customer rows of everyone seated at the bill,
    smallest id first, before it ends any seat or deletes any chat. It cannot form a circle:
    the only function that holds a Customer row and then locks a bill is join_reservation, and
    it takes that bill's business lock first, which the close already holds.
    Why: the close went seat by seat, so it could hold a chat a scan at another business needed
    while waiting for the seat that scan held. Example: Omar and Sara chat at Adam's table 7;
    Sara scans Riva's table 5 as Adam's cashier closes table 7; Postgres killed one of them
    (deadlock) and Sara's phone or the cashier got a raw database error.
    The bill comes before the customer (closed decision): whatever is done to a bill locks the
    bill first, so nothing can be added to it or paid on it meanwhile; a debt on it, or a debt
    payment, then locks the customer. Every function that saves a money row on a bill
    (record_payment, record_debt_payment, close_bill, cancel_transaction, the corrections) locks
    the bill itself first, so the order also holds where a trigger that would lock it is
    skipped (e.g. a cancellation row). Example: closing Ahmed's bill on his account and a debt
    payment from Ahmed on the same bill, at the same second, both take the bill first; the
    second waits for the first, and neither can hold the customer while waiting for the bill.
    (Replaced: business_customer came before the bill, while close_bill locked the bill first.)
    This order is the order the existing triggers take them in: a debt payment locks the bill,
    then the customer; a sale locks the bill, then the product, then its batches, then reads the price; a return to supplier locks the product, then the batch, then the invoice; every total ends
    with the summary rows. A new function or trigger must fit into it.
    Five locks outside that chain, which cannot form a circle with it:
      - the admin lock (cloud only, ADMIN LOGIN RULE): pg_advisory_xact_lock(3, 0), its own key space, taken first by
        every admin change (fn_admin_login(true)) and before any business lock it may take after it; nothing else takes it.
        The alert job's lock (ADMIN ALERT RULE) is the same key space's pg_advisory_xact_lock(3, 1), taken first by
        fn_admin_find_alerts and by nothing else; after it the job locks only admin_alert rows. (Two keys: the business lock
        is pg_advisory_xact_lock(id_business), one key, a space of its own.)
      - the Business row (BASE CURRENCY LOCK): money inserts take it FOR KEY SHARE; only a
        base-currency change takes it FOR UPDATE, and that change takes no other lock.
      - the exchange_rate row (EXCHANGE RATE RULE): money inserts read it FOR SHARE through
        fn_current_rate; only set_exchange_rate takes it FOR UPDATE, and that change takes
        no other lock.
      - customer chat (cloud only): request_chat and block_customer lock the two Customer
        rows, smaller id first, and nothing else; request_chat reads the two seats only after
        (0109).
      - the caller's own Staff row (STAFF STILL ACTIVE RULE): every staff action reads it FOR
        SHARE first, right after the business lock; only suspending or removing that staff
        member takes it FOR UPDATE.
    It applies on BOTH servers. The business lock makes the writes of one business run one
    at a time on both servers, so they can never deadlock. The row locks are still always
    written: every function must be correct on its own, without counting on the business
    lock. Why the business lock on the cloud too: the order above is per row, but some
    actions lock several rows of one kind in an order that depends on the data, so two
    actions can hold what the other needs. Example: a dollar payment with dinar change locks
    the dollar drawer row, then the dinar row; a dinar payment with dollar change at the same
    second locks the dinar row, then the dollar row. Without the business lock Postgres cancels one
    of the two cashiers' actions.
    (Replaced: the cloud took no business lock. Also replaced for stock, 0091: a sale locked only
    the batches that already had stock, so a batch that got stock back, or a delivery in the
    middle of the sale, let two sales each hold a batch the other needed and Postgres cancelled
    one. Every stock change now locks that product before any of its batches, so they queue.)
    Every function's and trigger's SQL file lists what it locks (LOCKS line in the
    header, sql/rpc/_template.sql and sql/triggers/_template.sql).
    Why: without the lock, two actions at the same second both read the old value and
    both act on it: two cashiers sell the last can, a refund lands on a bill that was
    closing, the same order is marked "done" twice. Each is a wrong number or a wrong
    status that nobody notices until the money does not add up.

    Required functions:
    open_bill(request_key, id_place, order_type)
                              → opens a bill (Reservation) for a table, room or counter spot,
                                or with id_place NULL for a bill with no place (takeaway, a
                                retailer's checkout). Refuses a place that is removed or
                                'not_available' (PLACE_UNAVAILABLE). If the place already has an open bill, it
                                returns that bill instead of opening a second one: INSERT ...
                                ON CONFLICT on Reservation's one-open-bill-per-place rule DO
                                NOTHING, then it reads the open bill. So two waiters opening
                                table 5 at the same moment both land on one bill. Online
                                orders get their bill from approve_online_order instead.
    open_booking_bill(id_booking)
                              → opens a booking's deposit bill (BOOKING DEPOSIT RULE): locks the
                                booking FOR UPDATE, refuses one not in this business (NOT_FOUND)
                                or not 'pending' (BOOKING_NOT_PENDING), then INSERT Reservation
                                (id_booking, id_place NULL, order_type 'on_site') ON CONFLICT on
                                the one-bill-per-booking rule DO NOTHING, and reads that bill. A
                                "Try again" or a second tablet lands on the same bill. The
                                deposit is then record_payment on it.
    mark_booking_arrived(id_booking, id_place)
                              → locks the booking, then its deposit bill if it has one (LOCK
                                BEFORE READ order). Compare-and-set: UPDATE booking SET status =
                                'arrived', arrived_at = now() WHERE status = 'pending' (0 rows:
                                BOOKING_NOT_PENDING). With a deposit bill still open: sets its
                                id_place = the place staff picked (the screen starts on
                                booking.id_place; staff pick another one when it cannot be used).
                                Refused, nothing saved: a place that is removed or
                                'not_available' (PLACE_UNAVAILABLE, the same check as open_bill),
                                or that already has another open bill (PLACE_TAKEN, the
                                one-open-bill-per-place rule), so staff close or move the earlier
                                guests first or pick another place. Returns the bill.
                                Why the place is picked at arrival: a room booked on Monday can
                                be closed for repairs by Friday. Example: a guest booked room 12
                                with a 100,000 deposit; room 12 is 'not_available' on Friday; the
                                deposit bill was put on room 12 anyway, and staff had no way to
                                seat the guest in another room. (Replaced: it always used
                                booking.id_place, unchecked.)
                                Without a deposit bill: staff open one with open_bill as usual.
    cancel_booking(id_booking, status, note)
                              → status 'cancelled' or 'no_show'. Locks the booking, then its
                                deposit bill. Refused while that bill is open (BOOKING_BILL_OPEN):
                                staff first give the deposit back or keep it as a fee and close
                                the bill (BOOKING DEPOSIT RULE). Compare-and-set on status =
                                'pending' (0 rows: BOOKING_NOT_PENDING); sets cancelled_at.
    record_payment(id_reservation, amount, id_currency, payment_method, change_amount,
                   change_id_currency, tip_amount, keep_change, note)
                              → insert reservation_transaction type 'payment'. Change given
                                back (change_amount > 0), in the same call, and only for a
                                cash payment (CHANGE GIVEN BACK RULE, CHANGE_NEEDS_CASH, 0096):
                                in the payment's own currency, the payment row is saved
                                with the net amount (amount − change_amount) and no change
                                row; in another currency, the payment row is saved first, then
                                a cash 'refund' row with is_change = true and
                                id_payment_transaction = that payment. A tip (tip_amount > 0, or
                                keep_change = true: the part of amount above what is left on
                                the bill) is inserted as a 'tip' row in the payment's
                                currency and method (TIP RULE).
    record_debt_payment(id_business_customer, id_reservation, amount, id_currency, payment_method, note,
                        change_amount, change_id_currency)
                              → inserts one 'debt_payment' row for the customer, on the bill
                                staff choose; the full debt of that bill or part of it. Refused
                                with DEBT_OVERPAY if it is more than is still owed on THAT bill
                                (its open debt, BILL DEBT RULE at DEBT RULE); a bill with no debt
                                of this customer has 0 open, so any payment on it is refused.
                                Cash change given back with it, as with record_payment (0258,
                                CHANGE GIVEN BACK RULE): the same currency nets into the row;
                                another currency adds a linked negative cash 'debt_payment'
                                change row, and only what stays must fit what is owed.
    cancel_transaction        → insert reversal row (the trigger copies currency, rate and staff
                                from the original, see REVERSAL RULE) + insert a Log row with
                                id_staff = the staff member who pressed cancel.
                                A payment with change in another currency: in the same call it
                                cancels the payment first, then every change row whose
                                id_payment_transaction is that payment. A change row on its
                                own is refused (CHANGE_LINKED): it goes only with its payment.
                                Why together: the change belongs to the payment. Example: the
                                $50 payment with 500 IQD change on table 6's bill
                                (reservation.final_total 65,000, paid 65,000) was table 5's
                                money. One call: cancel the $50 (paid −500 for a moment), then
                                the change (paid 0); the bill ends at 0, the USD drawer −$50,
                                the IQD drawer +500. Cancelling only one of them would leave
                                the bill and the drawers wrong.
    record_expenditure        → insert Expenditure (never for a supplier's invoice: that is
                                record_invoice_payment, see Expenditure)
    record_add_take_money     → insert add_take_money (handing tips to staff sets
                                is_tip_payout and accepts cash, card or transfer, 0444, TIP RULE;
                                non-tip drawer cash in/out is always cash)
    register_business         → creates a business and its base currency in one transaction
                                (BUSINESS REGISTRATION RULE, next to the Business table)
    create_invoice            → checks the inputs and inserts the Invoice. It never touches the
                                counter: the number comes from fn_invoice_assign_number (INVOICE
                                NUMBER RULE, at business_invoice_counter). Its exchange_rate
                                comes from fn_current_rate, never from the app
                                (EXCHANGE RATE RULE).
                                Its due day (Invoice.due_date) is the one the supplier's paper
                                gives, or empty (0322; owner, 2026-12-14).
    set_invoice_due_date      → sets, moves or clears an invoice's due day (receive_stock). Locks
                                the Invoice; the same day again saves nothing. A supplier removed
                                refuses it (SUPPLIER_REMOVED). Why: an unpaid invoice past this day
                                shows as overdue on the supplier's page, so the owner pays the late
                                ones first.
    record_invoice_payment(id_invoice, type, amount, id_currency, payment_method, note)
                              → insert invoice_transaction: type 'payment' (we pay the supplier),
                                'refund' (the supplier gives money back) or 'write_off' (the
                                supplier forgives the rest). Locks the Invoice first; the overpay
                                trigger (every row that raises "paid") still applies, except
                                a payment before any goods arrived (PAYING A SUPPLIER IN
                                ADVANCE); supplier
                                and business summaries update through their triggers. The rate
                                is never an input (EXCHANGE RATE RULE). What each row settles
                                is counted in the invoice's currency (INVOICE SETTLEMENT RULE).
    receive_stock(id_product, quantity, total_cost, id_invoice, expiry_date)
                              → insert one product_finish batch on that invoice (no invoice
                                is refused with BATCH_NEEDS_INVOICE since 0371: STOCK FROM AN
                                INVOICE RULE; its source input was removed in 0372), at the
                                total typed from the supplier's paper. Stock and invoice totals
                                update through the existing triggers. Refused with
                                NEGATIVE_VALUE, nothing saved, if the total is below 0
                                (product_finish CHECK (total_cost >= 0) is the backstop).
                                BATCH TOTAL RULE (owner's decision, 2026-11-23): staff type what
                                the supplier charged for the whole batch (total_cost), never the
                                cost of one. The invoice counts the batch at exactly that total.
                                What has been returned is one rounding of the net units returned
                                so far, ROUND(net × total_cost ÷ quantity) (fn_invoice_apply_stock):
                                a new return subtracts only the change in that figure, and a
                                reversal (a negative quantity) lowers the net. Several returns of
                                the same units take off the same as one return, and returning the
                                whole batch takes off exactly total_cost. The cost of one unit
                                (cost, and cost_base in the base currency, used for profit) is
                                derived from the total and rounded once, to 6 decimals (UNIT COST RULE)
                                (fn_product_finish_set_cost_base). The stock cost on the invoice
                                (total_base) stays each movement's ROUND(units × cost_base).
                                Why: the cost of one unit is a whole number, so a total that does
                                not divide by the quantity could not be typed, and the invoice
                                never matched the paper. Example: "3 cartons of cola, 10,000
                                IQD": at 3,333 each the invoice was 9,999 and paying the 10,000
                                on the paper was refused (OVERPAY); at 3,334 each 2 IQD stayed
                                owed for good. Now the invoice is 10,000 and the payment goes
                                through; each carton costs 3,333 in the profit of its sales, and
                                1 carton returned takes 3,333 off the invoice. Returning all 3
                                one at a time also takes off 10,000, not 9,999.
                                (Replaced: each return was rounded on its own, ROUND(that
                                movement's units × total_cost ÷ quantity). 100 napkins bought
                                for 50 and returned one at a time took off 1 each, and the
                                invoice went to −50. Earlier still: receive_stock took the cost
                                of one, and the invoice added ROUND(quantity × cost).) Refused
                                with PRODUCT_IS_PREPARED, nothing saved, if the product is made
                                in the kitchen (Product.is_prepared = true, read FOR SHARE): it
                                has no stock. The batch insert trigger is the backstop
                                (trg_product_finish_init_item_left_insert).
                                Why: a prepared dish never takes from stock, so a batch on it
                                would show "Hummus: 20 left" forever, while the ingredient the
                                worker meant (chickpeas) is 20 short.
    correct_batch(id_product_finish, quantity, total_cost, note, expiry_date, set_expiry)
                              → fixes a batch saved with the wrong quantity, total or expiry date (0446), even after
                                sales, and everything that came from it, in one transaction.
                                BATCH CORRECTION RULE (closed decision):
                                1. Locks, in the LOCK BEFORE READ order: every bill with a line
                                   on this batch (reservation_order.id_product_finish = it), by
                                   id; then the batch FOR UPDATE. If a line on another bill
                                   appeared in between (a sale at the same second), it raises
                                   BATCH_BUSY and saves nothing; the screen says "Try again".
                                2. Checks (REQUEST VALIDATION RULE): the batch is in this
                                   business (NOT_FOUND); quantity > 0 and total >= 0; when
                                   p_set_expiry is true and p_expiry_date is set, it is between
                                   2000-01-01 and 2199-12-31 (EXPIRY_INVALID, 0446; also enforced
                                   on product_finish by fn_product_finish_expiry_range, and by
                                   receive_stock and fn_receive_lines); the new
                                   quantity is not smaller than what already left the batch,
                                   SUM(product_finish_movement.quantity) (BATCH_TOO_SMALL).
                                3. Sets the flag app.correct_batch = 'on' for this transaction
                                   only (set_config(..., true)); the two field-lock triggers
                                   (trg_product_finish_lock_fields, trg_reservation_order_lock_fields)
                                   let quantity, total_cost (with the costs derived from them) and
                                   price_buy change only while it is on.
                                4. UPDATE product_finish SET quantity, total_cost, expiry_date
                                   (keeping the existing expiry_date when p_set_expiry is false). Its triggers then
                                   fix: item_left (= new quantity − what left), cost and cost_base
                                   (trg_product_finish_init_item_left, fn_product_finish_set_cost_base,
                                   BATCH TOTAL RULE),
                                   product.item_left (fn_product_apply_item_left), invoice.total and
                                   total_base (fn_invoice_apply_stock, Trigger C), and through them
                                   final_total, the supplier's debt (business_supplier_summary)
                                   and business_summary.
                                5. If the invoice is now paid more than its new final_total, it
                                   raises OVERPAY and saves nothing: staff record the supplier's
                                   refund first (record_invoice_payment, type 'refund'). The
                                   invoice table holds the same rule for every other way its
                                   total goes down (INVOICE PAID ABOVE TOTAL RULE).
                                6. UPDATE reservation_order SET price_buy = the new cost_base
                                   WHERE id_business = this business AND id_product_finish = this
                                   batch. fn_reservation_apply_line then fixes each active line's
                                   bill profit and final_profit.
                                7. A Log row with the staff member, the old and the new quantity
                                   and total, and expiry_date when changed (0446).
                                What it never changes: what the customer owes or paid
                                (reservation.total, final_total, paid come from price_sell); a
                                prepared product's cost (product_prep.cost is typed by hand,
                                never taken from a batch); a month already saved in
                                monthly_business_summary_snapshot, which never changes.
                                Why: a typo is often seen only after the first sale, and a
                                batch with a movement can be neither edited nor deleted, so
                                stock, the supplier's debt and the bill profits would stay
                                wrong for good. Example: cola saved as 100 cans at 7,500 IQD
                                instead of 10 at 750 (typed as 100 cans for 750,000 instead of 10
                                for 7,500), 2 cans sold at 1,500 each.
                                correct_batch(batch, 10, 7500) fixes:
                                  product_finish.quantity, total_cost 100, 750,000 → 10, 7,500
                                  product_finish.cost (derived)       7,500 → 750
                                  product_finish.item_left            98 → 8
                                  product.item_left                   98 → 8
                                  invoice.total, final_total          750,000 → 7,500
                                  business_supplier_summary.total_due owes 750,000 → owes 7,500
                                  reservation_order.price_buy         7,500 → 750
                                  reservation.profit, final_profit    −12,000 → +1,500
                                A batch nothing was taken from may still be deleted and entered
                                again instead; its invoice or product is never changed here (a
                                batch on the wrong invoice or product is fixed only that way).
    set_discount(id_reservation or id_invoice, type, value) / remove_discount(same)
                              → a bill's needs 'corrections', an invoice's 'receive_stock' (0262,
                                ONE WRITE-OFF PERMISSION RULE); insert or update the one discount row of that bill / invoice, or
                                delete it (a bill's: only while the bill is open; an invoice's: any
                                time, the invoice's final_total is recomputed at once and the
                                overpay check still applies; SOFT-DELETE RULE). Locks the bill or
                                invoice first. On a closed bill it fails
                                (CLOSED BILL BALANCE RULE): money back after closing is
                                refund_bill.
    set_product_price(id_product, price)
                              → update (or first insert) the product's one product_price row,
                                locked FOR UPDATE; the history row is written by its trigger.
                                price >= 0 (0 = a free item), otherwise refused with
                                NEGATIVE_VALUE and nothing saved (product_price CHECK).
    add_staff(username, password) / update_staff(id_staff, username, password,
              is_active, is_deleted)
                              → create or change a staff member of the login's business; the
                                password is stored only as password_hash (bcrypt), and only a
                                strong one (STAFF PASSWORD RULE, WEAK_PASSWORD). Never takes
                                is_admin; the owner's row cannot be suspended or removed
                                (OWNER ROW RULE, ADMIN_LOCKED). Staff always log in through the
                                server with slug + username + password, in both modes, never
                                through Supabase Auth (LOCAL LOGIN RULE), so staff have no
                                Supabase account to keep in step. Log row.
                                Why: the same login in both modes, and it works without internet. Example: with Supabase Auth
                                accounts for staff, anyone who could sign up as waiter@riva.invalid
                                would get the waiter's claims (replaced 2026-11-22, owner's decision).
                                OWNER ONLY (closed decision, 2026-11-22): only the owner
                                (is_admin = true) may call add_staff or update_staff; no
                                permission allows it, and anyone else gets NO_PERMISSION, nothing
                                saved.
                                Why: adding, suspending or removing a person decides who can act
                                in the business at all. Example: a cashier who could add staff
                                creates a second login for himself; when the owner removes his
                                own login, he keeps working with the second one.
    set_staff_permission(id_staff, id_access_list, is_active)
                              → gives (is_active = true) or takes away (false) one permission:
                                switches the one access_permission row of that staff member and
                                permission on or off, creating it the first time (UNIQUE
                                (id_business, id_staff, id_access_list)). Log row.
                                GRANT LIMIT RULE (closed decision, 2026-11-22):
                                  - The caller needs the 'grant_permissions' permission (the owner
                                    holds every permission).
                                  - The caller may give or take away ONLY a permission they hold
                                    themselves. Any other → PERMISSION_NOT_HELD, nothing saved.
                                    'grant_permissions' is a permission like any other: whoever
                                    holds it may give it on too.
                                  - This applies to the caller's own row too: giving themselves a
                                    permission they already hold changes nothing, so nobody can
                                    ever give themselves something new.
                                  - The owner's row is never changed (ADMIN_LOCKED, OWNER ROW RULE).
                                Why: the owner can let a trusted staff member hand out access
                                without handing over the whole business. Example: Karim holds
                                'take_payment' and 'grant_permissions' but not 'corrections';
                                he can let a new waiter take payments, but he can never give
                                'corrections' (write-offs) to anyone, himself included.
                                (Replaced: OWN_PERMISSIONS refused every change to the caller's
                                own permissions, and any staff member with the staff permission
                                could give any permission.)
    set_exchange_rate(id_currency, rate, direction)
                              → same pattern on exchange_rate; history by its trigger. The pair
                                is always that currency → the base currency, read from the
                                database (MINIMUM INPUT RULE): money rows only ever use rates
                                to the base (EXCHANGE RATE RULE).
                                direction is how the owner typed it (RATE PRECISION RULE):
                                  'base_per_unit'  "1 USD = 1,310 IQD" on base IQD → saves 1,310;
                                  'units_per_base' "1 USD = 1,310 IQD" on base USD → saves
                                                   ROUND(1 / 1,310, 15) = 0.000763358778626.
                                rate > 0, otherwise refused. The screen shows "1 <stronger> =
                                ___ <weaker>" with a swap button, starting on the side whose
                                number is 1 or more, and shows saved rates the same way, so
                                the owner always reads and types 1,310, never 0.000763…
    Added 2026-11-22 (MISSING FUNCTION RULE). Each is specified in full in its sql/rpc/ file:
      cancel_expenditure, cancel_add_take_money, cancel_invoice_transaction (one cancel function
        per money ledger, each with its own permission: cancel_transaction is only for a bill's
        money rows)
      create_product / update_product, set_product_prep_cost, add_product_image /
        mark_product_image_uploaded / delete_product_image, create_menu / update_menu,
        set_printer / remove_printer (0208, PRINTER RULE), set_menu_printer / remove_menu_printer, create_place / update_place,
        create_booking / update_booking, create_supplier / update_supplier,
        add_currency / update_currency / delete_currency, create_expenditure_type /
        update_expenditure_type, add_shortcut_order / remove_shortcut_order,
        find_or_create_business_customer / update_business_customer, delete_unused_batch,
        set_my_theme, set_owner_pos_login, set_line_done (the kitchen marks a line ready),
        close_business (cloud, owner only)
      customer (cloud): register_customer, update_my_profile, add_contact / remove_contact,
        add_location / remove_location, answer_chat, unblock_customer, list_my_blocks,
        get_business, get_menu, get_my_bill, list_my_orders
      business directory (cloud, BUSINESS DIRECTORY RULE): set_business_location (owner only, both modes),
        search_businesses, add_favourite_business / remove_favourite_business (customers),
        set_search_listing (owner only, both modes), list_search_listings (visitors: the sitemap)
      push (cloud): save_push_subscription / remove_push_subscription
    Every function in this list: one transaction, the staff permission check first (the
    permission function next to access_permission), locks in the LOCK BEFORE READ order, a
    Log row with the staff member, and the DETAIL error codes (ERROR LAYERS RULE). Each runs
    as the RPC ONLY RULE says: SECURITY DEFINER, with the business and the staff member taken
    from the login, and every id it receives checked against that business
    (BUSINESS ISOLATION RULE, point 4).
    MISSING FUNCTION RULE: if a screen needs to change any table (money, stock, prices and
    rates, but also menus, products, tables, staff or bookings) and no function in this list
    does it, the function is added to this list first. The app never writes a table directly
    (RPC ONLY RULE).
      Why: an older version had no function for paying a supplier. A screen that wrote
      invoice_transaction directly would have no permission check and no Log row: a waiter
      could record a 500,000 IQD supplier payment, the drawer would drop by 500,000, and
      nobody could see who did it.
    record_damage(id_product_finish, quantity, note)
                              → insert product_finish_movement (type='damaged') on the batch
                                staff choose. More than that batch holds → INSUFFICIENT_STOCK,
                                nothing recorded.
                                Why a chosen batch: only the staff member who found the damage
                                knows which batch it was; the app never picks it for them.
                                (Replaced: it took the quantity from the batches in FEFO order.)
    record_return_to_supplier(id_product_finish, quantity, note)
                              → insert product_finish_movement (type='returned_to_supplier') on
                                the batch staff choose. Only a batch with its invoice
                                (id_invoice set); otherwise refused.
                                Why a chosen batch: the money comes back on THAT batch's
                                supplier invoice (fn_invoice_apply_stock).
    record_write_off(id_product_finish, quantity, note)
                              → insert product_finish_movement (type='write_off') on the batch
                                staff choose; the screen lists the product's batches with their
                                expiry dates, expired ones first.
                                Why a chosen batch: staff write off the batch they actually
                                found expired or spoiled, which is not always the next one in
                                the automatic order.
                              All three lock the batches they read (LOCK BEFORE READ) and can
                              never take more than a batch holds (fn_product_finish_apply_movement).
    record_consumption(id_product_finish, quantity, note)
                              → end-of-day estimate of a FINISHED product used up while
                                preparing food, on the batch staff choose: one
                                product_finish_movement (type='consumed'). More than that batch
                                holds → INSUFFICIENT_STOCK, nothing recorded. Why a chosen
                                batch: staff know which batch they used; the app never picks it.
                                (Replaced: it took the quantity from the batches in FEFO order.) A wrong estimate is corrected with
                                cancel_movement, then entered again.
                                Why a function and not a separate table: the stock ledger
                                already takes stock from the right batches, reverses mistakes,
                                syncs and keeps item_left correct; consumption is just one more
                                reason stock leaves.
    cancel_movement           → insert product_finish_movement (reversal row, id_reversed_movement set)
    cancel_order_line(id_reservation_order, is_wasted)
                              → (called once per PARENT line, never one UPDATE across a whole bill.
                                Why: the cancel trigger blocks cancelling a split child line
                                directly; an UPDATE that cancels all lines of a bill at once
                                includes the children and the whole update fails. The parent's
                                trigger cancels its children itself.)
                                UPDATE reservation_order SET is_deleted = true,
                                is_wasted = ?, deleted_by_staff = ?
                                WHERE id_business = ? AND id = ? AND is_deleted = false
                                0 rows changed → RAISE LINE_ALREADY_CANCELLED, nothing saved
                                (REQUEST VALIDATION RULE: a second cancel must never change
                                "put back" into "wasted" without moving stock).
                                (trg_reservation_order_soft_delete reverses the sold
                                movement, and for a wasted line records the damage;
                                fn_reservation_apply_line subtracts the line from
                                the totals and fn_reservation_set_is_paid the paid flag,
                                automatically.
                                WASTED LINE RULE (closed decision): staff choose when they
                                cancel. "Put back in stock" (is_wasted = false): the item was
                                not used, the sold movement is reversed and the stock goes
                                back. "Wasted" (is_wasted = true): it was opened, cooked or
                                served; the line still leaves the bill and the sold movement
                                is still reversed, but in the same step a 'damaged' movement
                                of the same quantity is recorded on the same batch, so the
                                stock stays out and reports show a loss, not a sale.
                                Why: a can of cola that was opened and poured, then
                                cancelled, would otherwise go back into stock, and the
                                system would show one more can than the fridge holds.
                                A mistaken "wasted", and units marked broken by return_items,
                                are undone with cancel_movement on that damaged movement:
                                the units go back, the line stays cancelled (the customer
                                was not charged), and the reversal is the history of the
                                mistake. Never call DELETE and never call cancel_movement on a
                                sold movement separately — that would put the units back
                                while the line is still on the bill.)
    cancel_online_order(id_customer_order_tracking, reason, is_wasted)
                              → staff cancel an approved delivery / takeaway order (the customer
                                phoned, the kitchen ran out). One transaction:
                                0. LOCK BEFORE READ: lock the Reservation, then its
                                   customer_order_tracking row (FOR UPDATE, in that order),
                                   so a payment or a status tap at the same moment waits.
                                1. Refuse unless the tracking status is 'preparing' or 'done'
                                   (too late once it is shipping or handed over).
                                2. Refuse with REFUND_FIRST if the bill is still paid at all:
                                   SUM(amount_in_base_currency) of its 'payment', 'refund',
                                   'write_off' and 'debt' rows (cancellation rows included)
                                   > 0, the same "paid" formula as everywhere else. Money must
                                   be refunded first, as a normal refund row.
                                   Why not payments only: after a correct refund the payments
                                   alone are still > 0, so the order (paid 30,000, refunded
                                   30,000) could never be cancelled and would show "Preparing"
                                   on the customer's phone forever.
                                3. cancel_order_line(line, is_wasted) for every active parent
                                   line of the bill: stock returns to its batches, unless
                                   is_wasted (WASTED LINE RULE). The screen suggests "Wasted"
                                   when the order is already 'done' (ready).
                                4. Insert order_status 'cancelled' with cancel_reason = reason
                                   (the customer sees it and gets a push).
                                5. close_bill for that bill (nothing is left to pay).
                                Customers never cancel an approved order themselves: they call
                                the restaurant. Why: once approved, the kitchen may already be
                                cooking.
    set_order_status(id_customer_order_tracking, status)
                              → staff tap a delivery or takeaway order's next step: 'done',
                                'shipping', 'delivered' or 'picked_up'. Inserts one order_status
                                row; trg_order_status_validate_transition locks the tracking row
                                and refuses a step that is not the next one
                                (STATUS_ALREADY_CHANGED). Refused with STATUS_NOT_ALLOWED,
                                nothing saved, for 'preparing' (only approval sets it) and
                                'cancelled' (only cancel_online_order sets it). Staff permission,
                                Log row; 'done' sends the customer's push (CLAUDE.md section 8).
                                close_bill also moves an order to 'picked_up' or 'delivered'
                                itself (close_bill step 3b).
                                Why 'cancelled' is refused here: cancel_online_order refuses
                                while the customer has paid, takes the food off the bill, puts
                                the stock back and closes the bill. Example: Sara's pizza
                                (15,000, paid by card in advance) is 'preparing'; a waiter taps
                                "Cancelled" through a general status function; Sara's app says
                                cancelled while her 15,000 stays unrefunded, the pizza stays
                                billed and the stock stays taken.
    fn_place_order_line        → FIRST: lock the parent Reservation (SELECT ... FOR UPDATE,
                              LOCK BEFORE READ: a dish added while the bill is closing must
                              not read "still open"), then check if it has
                              is_discharged = true. If yes, raise
                              'cannot add order line to discharged reservation %.%' (DETAIL code BILL_CLOSED, table reservation, id = the bill)
                              and return before doing anything else. A discharged
                              bill is closed — no new lines, ever.
                              Then: lock product_finish batches (FEFO/FIFO), split, insert reservation_order,
                              insert one product_finish_movement (type='sold') per split part,
                              with id_reservation_order = the reservation_order row just inserted.
                              LINE PRICE RULE (closed decision): this function sets both prices
                              itself; the app never sends a price.
                                price_sell := the product's current product_price.price (base
                                  currency), read with SELECT ... FOR SHARE (LOCK BEFORE READ: a
                                  price change at the same second waits for this sale).
                                price_buy := pf.cost_base of the batch (finished product), or
                                  product_prep.cost (prepared product, base currency per unit).
                                A cheaper price for one customer is a bill discount
                                (reservation_discount), never a changed line price.
                              Before it saves a new line it refuses, and saves nothing:
                                - a removed or inactive product (Product.is_deleted = true or
                                  is_active = false): PRODUCT_UNAVAILABLE;
                                - a product with no product_price row: PRICE_MISSING;
                                - a prepared product with no product_prep row: COST_MISSING.
                              The menus never show what would be refused here (owner, 2026-12-13: "if a
                              product can't be ordered, then it should not appear in the menu"): fn_sale_reasons
                              names why (no_price, no_cost, no_stock); the Bill shows only list_products_on_sale,
                              the Menu page lists the reasons, get_menu leaves out a dish with no cost (0305, 0306).
                              Why refuse: an empty price is saved as an empty line price and
                              the bill total skips it, so the dish goes out free; an empty cost
                              makes profit count the whole sale; and a tablet still showing an
                              old menu could sell "Fish of the day" hours after it was removed.
                              Why: if the tablet sent the price, a 15,000 IQD grill could be
                              billed at 1,000 with nothing looking wrong; and without a cost on
                              prepared dishes, profit counts the whole sale as profit (50 hummus
                              plates at 4,000 costing 1,500 each would show 200,000 profit, not
                              125,000).
                              product.item_left is updated by trigger, not by the function.
                              TWO ENTRY POINTS (closed decision): the sale logic in this entry is
                              ONE internal function, fn_place_order_line(p_id_reservation,
                              p_id_product, p_quantity, p_note, p_id_reservation_order_pending,
                              p_id_customer, p_id_reservation_gift_receiver), never granted to any
                              login (RPC ONLY RULE).
                                - send_order(p_id_reservation, p_lines) is the one function staff
                                  call to add dishes: the "Send" button, every chosen item in one
                                  transaction (SEND ORDER RULE). It calls fn_place_order_line for
                                  each item with the last three empty.
                                - Only approve_online_order calls fn_place_order_line with them.
                              In this document "fn_place_order_line" means this sale logic, whichever
                              of the two runs it.
                              (Replaced, 0107: staff added one dish per call with place_order_line.)
                              Why: the database cannot tell who called a function, so an input
                              meant only for the approval could be filled in by any waiter.
                              Example: Omar adds a coffee with p_id_reservation_order_pending 500
                              and p_id_customer = Sara; the bill says Sara ordered it from her
                              phone, and when Sara's real app order 500 is approved it counts as
                              "already on a bill", is marked approved and is never cooked.
                              (Replaced: the staff function itself took the three values.)
                              When called by approve_online_order (a line approved from the
                              customer app): fn_place_order_line receives every value as an input
                              and never reads a CLOUD ONLY table:
                                p_id_reservation (the bill; for online orders always given by
                                approve_online_order), p_id_product, p_quantity, p_note,
                                p_id_reservation_order_pending, p_id_customer,
                                p_id_reservation_gift_receiver (set only for an approved gift
                                wish: the wisher's bill, copied into
                                reservation_order.id_reservation_gift_receiver; for a gift,
                                p_id_reservation is the GIFTER's bill and p_id_customer the
                                gifter, see GIFT WISH RULE step 4). For a gift it also locks the
                                wisher's bill (both bills in id order, LOCK BEFORE READ) and
                                refuses with BILL_CLOSED if that bill is closed: the wisher has
                                left, so nobody would receive it (REQUEST VALIDATION RULE).
                              It copies p_id_customer into reservation_order.id_customer, sets
                              id_staff = the staff member who approved (from the login, RPC ONLY
                              RULE), and sets id_reservation_order_pending on the parent row.
                              Why the approver: the repair steps that mark a waiting app order
                              'approved' on the cloud take the staff member from the line
                              (APPROVAL CHECK, BILL CLOSED, ORDERS WAITING), and 'approved'
                              requires one (reservation_order_pending CHECK). With an empty
                              id_staff the database refused every repair. Example: Ali's tea is
                              approved, the internet drops before the cloud hears it, Ali pays
                              and leaves; on reconnect the cloud's closing step for his bill
                              failed on every retry, his app said "Waiting" forever, and in
                              cloud mode the bill could not be closed at all.
                              (Replaced: id_staff stayed NULL on app lines.)
                              fn_place_order_line NEVER creates a bill. A new online order's bill is
                              created once, by approve_online_order.
                              Before anything else, even before the discharged check: if a
                              reservation_order with this id_reservation_order_pending already
                              exists, even one staff cancelled since, return that line and insert
                              nothing (ONE LINE PER APP DISH, 0265; replaced 0218, where a
                              cancelled one did not count).
                              Why: the approval may be retried after the cloud status update
                              failed (see reservation_order_pending "Approval order"). A retry
                              must not add the dish to the bill a second time. It runs before
                              the discharged check because the line is already on the bill; a
                              retry after the bill was closed must still succeed so the cloud
                              status can be set to 'approved'.
                              Called through send_order (staff adding dishes): sets
                              id_staff; id_customer, id_reservation_order_pending and
                              id_reservation_gift_receiver stay NULL.
                              HARD FAIL on insufficient stock: if the sum of available item_left
                              across the product's batches (expired ones included), counted as
                              COALESCE(SUM(item_left), 0) so a product with no stock left is 0,
                              is less than the requested quantity, raises 'insufficient stock for product %: requested %,
                              available %' and the entire order line rolls back. No reservation_order
                              row, no product_finish_movement row, no item_left change. Staff must
                              reduce the quantity or receive a new batch. Full decision in the
                              FEFO section's INSUFFICIENT STOCK note.

    approve_online_order(p_lines, p_order_type, p_id_customer, p_id_reservation,
                         p_delivery_phone, p_delivery_address, p_id_reservation_gift_receiver)
                            → approves ONE whole online order (one checkout = one order_group) in
                              ONE transaction. Staff tap "Approve order" once; items they untick
                              are rejected with a reason and are not passed in.
                              p_lines = the approved lines: for each, its pending id, product,
                              quantity and note. Every value is fetched from the cloud by the
                              server just before the call (reservation_order_pending, "Approval
                              order", step 0); this function never reads a CLOUD ONLY table.
                              Why inputs and not a lookup: in hybrid mode it runs in the LOCAL
                              database, where reservation_order_pending, customer_contact and
                              customer_location do not exist (CLOUD ONLY, CUSTOMER ID RULE); a
                              lookup would find nothing and every online order would fail. The
                              same inputs are used in cloud mode, so there is one code path.
                              WHO MAY CALL IT (closed decision): no login calls it directly; its
                              inputs come only from the business's real pending rows.
                                - Hybrid: the local server calls it itself, right after reading
                                  the order from the cloud ("Approval order", step 0). It is not
                                  granted to staff logins on the local database, so a tablet can
                                  never send it values.
                                - Cloud: it is not granted to any login (the cloud migration that
                                  creates approve_online_order_cloud takes EXECUTE on it away
                                  from the login roles on the cloud). Staff call the cloud-only
                                  approve_online_order_cloud(p_order_group, p_rejected), where
                                  p_rejected = the unticked lines, each with its reason. In ONE
                                  transaction it: locks this business's pending rows of
                                  p_order_group FOR UPDATE (the business from the login); refuses
                                  with ORDER_NOT_PENDING and saves nothing if one of them is no
                                  longer 'pending' (the customer cancelled it, another waiter
                                  handled it), or is a gift wish with no gifter; calls
                                  approve_online_order with the rows' own values; then sets the
                                  approved rows 'approved' (id_staff_approved = the login's staff,
                                  approved_at = now()) and the unticked rows 'rejected' with
                                  their reason ("Approval order", step 2). If every line is
                                  unticked, it only rejects them.
                                  Why one transaction: in cloud mode both steps are on the same
                                  database, so the status can never be lost between them, and no
                                  repair is needed there.
                              Why: the same reason as fn_place_order_line. A waiter calling it
                              directly could put any customer, bill, address or app-order number
                              on a bill. Example: a fake delivery order with Sara as the customer
                              sends her "your order is ready" for food she never ordered.
                              (Replaced: in cloud mode staff could call it with their own values.)
                              1. RETRY: if a reservation_order already exists, even one staff
                                 cancelled since (ONE LINE PER APP DISH, 0265), whose
                                 id_reservation_order_pending is one of p_lines' pending ids
                                 (the cloud status update failed and staff tapped again), use
                                 its bill and go on to step 3. It does NOT stop here: each line
                                 is checked on its own in step 3.
                                 Why: a line unticked the first time and ticked the second time
                                 must still be added. Example: fries unticked, burger and cola
                                 approved, internet drops; on the second approval the fries are
                                 ticked; stopping at "burger already on the bill" would leave
                                 the fries off the bill while the cloud marks them approved.
                                 (Replaced: it returned the bill and inserted nothing.)
                              2. THE BILL (only when step 1 found no line): p_id_reservation
                                 given (an on-site customer who joined
                                 a table, or a gift: the GIFTER's bill) → use it. Otherwise create
                                 one Reservation with order_type = p_order_type, and for delivery
                                 / takeaway its customer_order_tracking row (id_customer =
                                 p_id_customer, delivery_phone, delivery_address) plus its first
                                 order_status 'preparing'.
                              3. LINES: fn_place_order_line once per line, on that bill, in
                                 pending-id order. A line already on the bill (same
                                 id_reservation_order_pending) is returned as it is and not
                                 added again (fn_place_order_line's own first check).
                              4. Returns the bill id and the pending ids now on the bill; the
                                 server marks exactly those 'approved' on the cloud.
                              Why one call per order (closed decision): all lines of one checkout
                              must land on ONE bill, on both servers, with no extra field or
                              lock. If two staff tap "Approve order" at the same second, both
                              create a bill, then both insert the first line; the existing
                              UNIQUE (id_business, id_reservation_order_pending) among the lines not
                              cancelled of reservation_order lets only one through. The other transaction
                              waits, fails and is undone completely, its bill included. The
                              server then calls once more: step 1 finds the lines, step 3 adds
                              nothing new, and that staff member sees "already approved". An older
                              version approved line by line and relied on the local server's
                              business lock, which the cloud does not have, so in cloud mode two
                              taps on the burger and the fries created two bills and two
                              deliveries.
                              Why pending-id order: both transactions meet on the same first
                              line, instead of each holding a line the other needs (a deadlock).
    close_bill              → THE final step. Called when the customer leaves.
                              Intermediate payments via record_payment /
                              record_debt_payment may have already happened
                              before this call — close_bill does not assume
                              the bill is unpaid. It only settles whatever is
                              STILL outstanding at the moment it runs.
                              One transaction that does ALL of (v_biz = the login's business;
                              every statement filters by it, BUSINESS ISOLATION RULE):
                                1. LOCK the bill: SELECT ... FROM Reservation
                                   WHERE id_business = v_biz AND id = ? FOR UPDATE.
                                   Not found → NOT_FOUND.
                                2. Compute remaining unpaid at this moment, from the bill
                                   row locked in step 1:
                                     remaining = Reservation.final_total - Reservation.paid
                                   (paid is SUM of its 'payment', 'refund', 'write_off' and
                                   'debt' rows, kept by fn_reservation_recompute_paid; both
                                   are NOT NULL, default 0.)
                                   Why from the row and not a new SUM: a bill nobody has
                                   paid yet (the normal case at closing) has no payment
                                   row, and a SUM of no rows is empty, not 0, so remaining
                                   would be empty. Example: table 5's bill
                                   (reservation.final_total 65,000, no reservation_transaction
                                   row yet) gives remaining 65,000, not empty. (Replaced:
                                   remaining = final_total - SUM(amount_in_base_currency ...).)
                                   If remaining = 0 (bill was already exactly
                                   settled by earlier payments), insert NOTHING.
                                   If remaining > 0, insert reservation_transaction
                                   rows totalling `remaining` — payment (cash,
                                   card or transfer: PAYMENT METHOD RULE; change
                                   given back is recorded with it,
                                   CHANGE GIVEN BACK RULE, and so is a tip,
                                   TIP RULE), debt (registered
                                   or business_customer takes the tab), or
                                   write_off (the business forgives the remainder).
                                   Or any mix (settle way 'split', 0229): p_debt_amount
                                   and p_write_off_amount, which together must equal
                                   remaining exactly, else BILL_UNPAID and nothing saved;
                                   a debt needs its customer, a write-off its note and
                                   permission. Payments are saved before, by
                                   record_payment. Example: 31,500 left; 20,000 on Omar's
                                   debt and 11,500 written off.
                                   SEVERAL ON THE TAB RULE (owner, 2026-12-07, 0253): with
                                   'split', p_debts puts the debt on several people at
                                   once instead of p_debt_amount and one customer:
                                   [{"id_business_customer" or "id_debt_request" (with
                                   "name"), "amount"}], 1 to 50, each person once
                                   (INVALID_VALUE), each part above 0 (NEGATIVE_VALUE,
                                   INVALID_VALUE); the parts and the write-off together
                                   exactly what is left (BILL_UNPAID). Each part is
                                   checked as one debt is (fn_close_debt: a customer
                                   without the app, or a guest's confirmed request for
                                   exactly that amount, DEBT CONFIRMED FIRST RULE), the
                                   customers locked first in id order (fn_close_debts).
                                   One 'debt' row each; the receipt names each person and
                                   their part. Why: friends at one table each take their
                                   share home. Example: table 5's 50,000; Sara pays
                                   10,000 cash, 30,000 goes on Ali's tab and 10,000 on
                                   Omar's (Omar confirmed it on his phone). Before 0253
                                   close_bill took one person only, so the cashier had to
                                   put Omar's 10,000 on Ali too.
                                   Each person once is checked before anything is read
                                   or saved (0255): the same request or customer twice
                                   is INVALID_VALUE. Why: checked after each part, a
                                   request's second debt hit its unique index and the
                                   screen said "Something went wrong".
                                   WRITE-OFF PERMISSION RULE (closed decision): a
                                   write_off row needs the caller to hold the
                                   'corrections' permission (an access_list entry
                                   the owner gives), checked by the permission
                                   check on top of closing the bill, and a note saying
                                   why ("complaint", "staff meal"); without it, NO_PERMISSION
                                   and nothing is saved. A cashier closes with a
                                   payment or a debt as before. Only a login that holds
                                   'corrections' sees Write-off in the Close window
                                   (owner, 2026-12-05); when one is needed, someone who
                                   holds it closes that bill on their own login, so the
                                   Log row names them. Why: a waiter who typed an amount
                                   and a reason only to get NO_PERMISSION wasted the
                                   customer's time. (Replaced 2026-12-05: the app was to
                                   log the manager in on the cashier's tablet for that
                                   one call; never built.) The same permission is
                                   needed for correct_transaction's settle_way
                                   'write_off'.
                                   Why: a write-off forgives money like a correction does,
                                   and every correction already needs its own permission. Example:
                                   table 6 pays 65,000 cash; the cashier closes the bill
                                   as a 65,000 write-off and keeps the cash. The drawer
                                   expects no cash from table 6, so the night count
                                   matches, and the write-off hides among the comped
                                   meals. (Replaced: any staff member who could close a
                                   bill could write off any amount.)
                                   ONE WRITE-OFF PERMISSION RULE (owner, 2026-12-09,
                                   0261): writing off a bill (here, and
                                   correct_transaction's short payment) and writing
                                   off a customer's debt (write_off_debt) need the same
                                   permission, 'corrections' (now "Discounts, write-offs,
                                   corrections and refunds"). Why: both mean the money never comes;
                                   with two permissions, a login refused one did the
                                   other. Example: Omar may not write off his friend's
                                   15,000 bill; he closed it as Ahmed's debt, then wrote
                                   off Ahmed's debt. 'write_off_bill' is retired: no
                                   function checks it and the staff page does not show
                                   it. (Replaced: 'write_off_bill' for a bill's
                                   write-off, 'corrections' for a debt's.)
                                   Taking a write-off back needs it too (0268):
                                   cancel_transaction on a 'write_off' or
                                   'debt_write_off' row needs 'corrections' besides
                                   'cancel_payment'. Why: cancelling one brings the
                                   debt back, and cancelling a negative one lowers it.
                                   Example: the owner forgives Ahmed's 4,500; a waiter
                                   with only "cancel payment" cancelled that row and
                                   Ahmed owed 4,500 again.
                                   A bill's discount is in the same permission (owner,
                                   2026-12-09, 0262): set_discount and remove_discount
                                   on a bill need 'corrections' ("Discounts, write-offs,
                                   corrections and refunds"); 'give_discount' is retired
                                   the same way. Why: a discount forgives money too.
                                   Example: a table pays Omar 15,000 cash; with only
                                   'give_discount' he set 100% off and closed, the app
                                   handed the 15,000 back out of the drawer, the night
                                   count matched, and Omar kept the cash. An invoice's
                                   discount still needs 'receive_stock'.
                                   If remaining < 0 (paid above the total, allowed
                                   while the bill was open: OPEN BILL RULE), give
                                   the extra back: one 'refund' row worth −remaining
                                   on the bill, handed over in the currency chosen
                                   (REFUND CURRENCY RULE), with the method chosen on
                                   the closing screen (cash first). Cash only up to
                                   the cash paid on the bill; above that, card or
                                   transfer (CASH BACK RULE, CASH_BACK_TOO_BIG).
                                   Example: table 6 paid 70,000 and then a 5,000
                                   dish was cancelled (reservation.final_total
                                   65,000, reservation.paid 70,000): close_bill saves
                                   a 5,000 cash refund and the bill closes at 65,000.
                                3. If paid is still not equal to final_total,
                                   RAISE with DETAIL code BILL_UNPAID and save nothing.
                                   (The database refuses it anyway: NO CLOSE UNTIL
                                   SETTLED in fn_reservation_set_is_paid.)
                                   Otherwise set Reservation.is_discharged = true,
                                   discharged_at = now() (CLOSED BILL BALANCE RULE).
                                3b. A takeaway or delivery bill (it has a
                                   customer_order_tracking row, locked after the bill): the
                                   order is finished in the same step. 'done' → insert
                                   'picked_up' (takeaway), or 'shipping' then 'delivered'
                                   (delivery); 'shipping' → insert 'delivered'; already
                                   'picked_up', 'delivered' or 'cancelled' → nothing. Still
                                   'preparing' → RAISE ORDER_NOT_READY before anything is saved:
                                   the food was not handed over yet (taking a payment does not
                                   need closing). Why: closing the bill means the customer has
                                   the order; without this, a cashier who closes without
                                   tapping "Picked up" leaves the app showing "Ready" forever,
                                   and the customer can never delete their account
                                   (CUSTOMER ACCOUNT DELETION RULE, step 0).
                                4. set all reservation_order.is_done = true
                                   WHERE id_business = v_biz AND id_reservation = ?
                                     AND is_deleted = false
                                   (deleted lines are not "done" — they were cancelled)
                                5. join_table is NOT touched here, in either mode: it is CLOUD ONLY,
                                   and close_bill is the same function on both servers (WHERE EACH
                                   TABLE EXISTS). Ending the joins is the cloud's own trigger
                                   trg_reservation_discharge_joins, which runs the moment the closed
                                   bill is saved on the cloud, in both modes (BILL CLOSED CLEANUP
                                   RULE, at JOIN TABLE OWNERSHIP RULE).
                                6. insert Log row
                              Either the whole bill closes correctly, or nothing changes.
                              App calls close_bill (NOT discharge_reservation) when the customer leaves.

    CORRECTIONS (CLOSED BILL BALANCE RULE): the only functions that change a closed bill's
    money; correct_transaction and return_items also work on an open bill. (correct_batch
    may also change a closed bill's profit and final_profit, never its money:
    BATCH CORRECTION RULE.) Each: its own staff
    permission (an access_list entry the owner gives), a required note saying why, locks in
    the LOCK BEFORE READ order (bill → business_customer → product → batch), a Log row with
    the staff member, and its rows carry today's date. Money given back is counted on the bill in the base
    currency, so it matches the bill exactly; the money itself is handed over in the currency staff chose (REFUND
    CURRENCY RULE, below).
    MONEY BACK (refund_bill, and return_items and correct_transaction when the bill is already
    closed): money back first undoes what
    was settled without money, and only the rest is given back as money. Four steps, in this
    order, all in the base currency; each takes the smallest of what is still to go back and
    its own limit, and the next step gets what is left:
      1. WHAT THE PEOPLE ON THE TAB STILL OWE. Everyone on the bill's tab (their 'debt' rows on
         it add up to more than 0), the first put on it first: for each, one 'debt' row with a
         NEGATIVE amount. Limit: what they still owe on this bill (BILL DEBT RULE) and in all
         (business_customer.debt). The triggers lower business_customer.debt
         (fn_business_customer_debt) and the bill's paid (fn_reservation_recompute_paid) by
         the same amount. SEVERAL ON THE TAB RULE (0253): staff may choose instead whose tab
         and how much (p_debts of refund_bill, return_items, correct_transaction:
         [{"id_business_customer", "amount"}], the window lists everyone on the tab, ticked):
         a part typed comes off exactly (more than they owe: BILL_CHANGED, someone paid
         meanwhile; together more than goes back: INVALID_VALUE); a person listed without an
         amount gives as much as they owe of what is left, after the parts typed; an empty
         list takes nothing off any tab. A person not on the tab is NOT_FOUND. (Before 0253
         only the first person on the tab was looked at: Ali 40,000 and Omar 10,000 on table
         5's tab, 50,000 given back, took Ali's 40,000 and handed 10,000 from the drawer while
         Omar still owed 10,000.)
      2. WHAT THE OWNER FORGAVE ON THIS BILL. If the bill's 'write_off' rows add up to more
         than 0: one 'write_off' row with a NEGATIVE amount. Limit: the bill's write-offs. It
         lowers the bill's paid.
      3. WHAT WAS FORGIVEN OF THIS BILL'S DEBT. For each person on the tab, the first put on it
         first, whose 'debt_write_off' rows on this bill add up to more than 0: one
         'debt_write_off' row and one 'debt' row, both NEGATIVE, of the same amount, for that
         person. Limit: their debt write-offs on this bill, and what is left of their debt on
         it after step 1. The 'debt_write_off'
         row is saved first, so business_customer.debt goes up before the 'debt' row brings it
         back down and never passes below 0 (its CHECK is checked at once, row by row). The
         bill's paid goes down; business_customer.debt ends where it was. A removed customer may
         never owe, not even for that moment, so for one the step is refused with CUSTOMER_REMOVED
         (0252). Example: Ahmed's forgiven bill 12, refunded after Ahmed was removed, said
         "Something went wrong" before 0252.
      4. The rest, if any, is given back as a 'refund' row with the method chosen on the
         screen: refund_way 'cash', 'card' or 'transfer' (cash first), in the currency chosen
         (REFUND CURRENCY RULE). Never more than the
         money that really came in on this bill (its payments and refunds, change included,
         and what was paid back of its debts, base currency): more is REFUND_MORE_THAN_PAID,
         also held by the table as a deferred constraint trigger across payment, refund and
         debt_payment rows (trg_reservation_transaction_refund_cap, DATABASE IS THE GATE
         RULE, 0253, 0414), so cancelling or lowering a debt payment or payment after a refund
         is refused too. Why: what is on a tab or was forgiven never came in, so it can never
         leave the drawer. Example: table 5 paid 10,000 cash and put 90,000 on tabs; 50,000
         back as cash would hand out 40,000 nobody paid.
    Only MONEY BACK writes negative 'write_off' and 'debt_write_off' rows.
    REFUND CURRENCY RULE (owner, 2026-12-09; 0276, 0430): money handed back to a customer (MONEY BACK step 4, close_bill's
    refund when paid above the total, and refund_overpayment) is saved in the currency staff chose, any active currency of the business
    (p_refund_id_currency), never only in the base currency. fn_refund_money and refund_overpayment save the row: at the owner's
    rate (EXCHANGE RATE RULE), exact in the base currency or any 1:1 currency (rate = 1, 0430), and in any other currency the
    smallest amount in steps of 0.01 (CENT STEP RULE) worth at least what goes back, so the
    customer never gets less; the bill counts exactly what goes back (app.refund_base, read by
    trg_reservation_transaction_fill_base, which takes it only within one cent when rate <> 1). Cash leaves that currency's drawer, so
    cash goes back only while that drawer holds it (INSUFFICIENT_FUNDS, business_summary). The amounts chosen and checked
    (how much goes back, REFUND_MORE_THAN_PAID, CASH BACK RULE) stay in the base currency, by value. The answer says what
    is handed over (refund_money: amount and currency), so the screen tells staff exactly what to give. An empty
    p_refund_id_currency means the base currency, only so an app one version back still works (Going back); the app
    always sends it (CURRENCY RULE).
    Why: the money went back only in the base currency on the record, whatever was handed over. Example: a 5,000 dish
    is cancelled after Ali paid $50; the cashier hands back $3.82 (at 1,310); the record said 5,000 IQD out of the dinar
    drawer, so at night the dinar drawer had 5,000 more and the dollar drawer $3.82 less than the app.
    Why: someone who returns an item gets back exactly what they paid for it, a debt is never
    kept alive while the shop owes the customer money, and money that never came in is never
    paid out. Example (steps 1 and 4): Ahmed's bill of 2 shirts at 25,000
    (reservation.final_total 50,000) went fully on his debt (business_customer.debt 50,000);
    he paid back 40,000 (debt 10,000), then returns one shirt (bill 25,000). 10,000 comes off
    his debt (a 'debt' row of −10,000: debt 0) and 15,000 is given back in cash (a 'refund'
    row of −15,000). The bill ends at paid 25,000 = final_total.
    Example (step 2): table 4's 65,000 meal was comped (a 'write_off' row of 65,000).
    refund_bill(65,000) takes the write-off back (−65,000) and no cash leaves the drawer.
    Before, it paid 65,000 cash to a customer who never paid anything, and the bill still
    looked balanced.
    Example (step 3): the owner forgave Ahmed's 50,000 shirt debt (business_customer.debt 0).
    He returns one shirt: −25,000 'debt_write_off' and −25,000 'debt'; his debt stays 0 and
    he gets no cash. Before, he got 25,000 cash for a shirt he never paid for.
    (Replaced: steps 2 and 3 did not exist, so a write-off or a forgiven debt was given back
    as money. Earlier still: refund way 'debt' cancelled the bill's debt row and entered it
    again lower. That made business_customer.debt go below 0 for a moment whenever the
    customer had already paid part of it, which its CHECK refuses, so the return failed.)
    correct_transaction(id_transaction, payment_method, id_business_customer, id_currency,
                        amount, settle_way, note)
                              → a money row saved with the wrong method (payment, refund,
                                debt_payment, tip), a debt on the wrong customer (debt,
                                debt_payment), or the wrong currency or amount (payment,
                                refund, debt_payment, tip). Inserts the row's cancellation, then
                                a copy with the right values and id_corrected_transaction = the
                                row. id_currency and amount are the money really handed over;
                                left empty, they stay the row's own.
                                - Only method or customer changed: the copy keeps the row's
                                  currency, amount and rate (trg_reservation_transaction_fill_base),
                                  so the bill's paid ends exactly where it was; the drawer or the
                                  debt moves to the right place.
                                - Amount changed in the same currency: the copy keeps the row's
                                  own rate (CORRECTION RATE RULE, below). Currency changed: the
                                  copy is converted at today's rate, like any new money row
                                  (EXCHANGE RATE RULE; the rate is never an input). On a closed bill, any gap this leaves
                                  between paid and final_total is settled in the same call, the
                                  way close_bill settles a bill: paid short → settle_way
                                  'write_off' (the business forgives it; needs 'corrections',
                                  WRITE-OFF PERMISSION RULE) or 'debt' (on the
                                  id_business_customer given, an active one, DEBT RULE); paid
                                  above → the extra goes back as MONEY BACK says (off what the
                                  customer still owes, off write-offs and forgiven debt, and only
                                  the rest as a 'refund' row with settle_way as its method).
                                  Why: a correction must never hand out money that is still owed.
                                  Example: a 65,000 bill was paid 50,000 cash, typed as 5,000, and
                                  60,000 went on Ahmed's debt; correcting 5,000 → 50,000 takes
                                  45,000 off his debt (now 15,000). Before, it refunded 45,000
                                  cash and Ahmed still owed 60,000.
                                  All in the base currency, so the bill ends balanced
                                  (CLOSED BILL BALANCE RULE). On an open bill nothing is settled
                                  here; close_bill does it (OPEN BILL RULE). A debt_payment's
                                  new amount still may not be more than is still owed on its
                                  bill (DEBT_OVERPAY, BILL DEBT RULE).
                                Why currency and amount too: dinars and dollars are used side by
                                side, and picking the wrong one is a common slip. Example 1:
                                table 2's bill (reservation.final_total 65,500 IQD) is paid with
                                $50, but the cashier saves reservation_transaction.id_currency
                                IQD, amount 65,500; the bill closes. The correction saves the $50
                                instead: the IQD drawer (business_summary.balance) drops by
                                65,500, the USD drawer gains $50, and a few dinars of rate
                                difference are written off. A payment saved at a mistyped rate is
                                fixed with today's rate (WRONG RATE CORRECTION RULE, below).
                                CORRECTION RATE RULE (owner, 2026-12-09, 0271): a corrected amount
                                in the same currency keeps the row's own rate, the one the money
                                was handed over at; only a change of currency takes today's
                                (trg_reservation_transaction_fill_base). Why: the money was handed
                                over at that day's rate, and the bill was measured by it.
                                Example: $11.46 paid a 15,000 bill at 1,310; the dollar is now
                                1,320; fixed to $11.45, today's rate made it 15,114 and refunded
                                114 when the guest was really 0.5 short. (Replaced: "currency or
                                amount changed: today's rate".)
                                WRONG RATE CORRECTION RULE (owner, 2026-12-09, 0274): a row saved
                                while the owner's rate was mistyped is corrected with "count it at
                                today's rate" (correct_transaction p_revalue): the copy, and the
                                change given back with it, take today's rate even with the same
                                currency and amount (app.correction_todays_rate, read by
                                trg_reservation_transaction_fill_base and _change_cash). It needs
                                'corrections', the same permission as correcting a bill and writing
                                off, because the gap it makes is settled the same way: on a closed
                                bill short → 'write_off' (or 'debt'), extra → money back the way the
                                row was paid. Only rows of payment, refund, debt payment and tip, and
                                only when today's rate differs from the row's own or its change's
                                (else "nothing to correct", INVALID_VALUE). Why: a mistyped rate
                                counts money that never came in. Example: the dollar typed 13,100
                                instead of 1,310; a $5 payment counted 65,500 and closed a 65,500
                                bill. Fixed at today's 1,310, it is 6,550, and 58,950 is written
                                off, so the loss shows in the reports instead of income that never
                                existed. Why a choice and not every correction: the CORRECTION RATE
                                RULE keeps the row's rate for an honest typo in the amount.
                                The change given back with it is cash already handed out at the
                                mistyped rate: its copy is not checked for being worth less than the
                                payment (trg_reservation_transaction_change_cash), nor against the
                                money that came in (trg_reservation_transaction_refund_cap, checked
                                from the rows themselves so non-change money in still stays >= 0,
                                0414): only those checks, only for a change copy saved by a same-currency
                                revalue in correct_transaction. Example: $2
                                cash at 13,100 on a 15,000 bill gave 11,200 IQD back; at 1,310 the $2
                                is 2,620, so 23,580 (15,000 + 8,580 of cash given out) is written off.
                                Debt payments and refunds at a mistyped rate (0437): on a
                                debt_payment revalued at today's rate (same customer, currency and
                                amount), if today's rate makes it worth more than what is owed on
                                the bill plus its change (beyond the 1-cent cap), the debt_payment
                                copy covers what is owed (plus change) and the extra is saved as an
                                'overpayment' and refunded immediately (by p_settle_way, defaulting
                                to the payment method, in p_refund_id_currency) so DEBT_OVERPAY does
                                not block fixing the mistyped rate; if today's rate makes cash
                                change exceed the payment, the cash-change loss is written off as
                                'debt_write_off' so business_customer.debt never rises above what
                                was owed before the payment (or the whole shortfall is written off
                                when p_settle_way = 'write_off'). On a foreign-currency refund
                                revalued at today's rate, trg_reservation_transaction_refund_cap
                                allows the copy when its currency and exact native amount match its
                                reversed original, only the rate changed, and net money on the bill
                                was >= 0 before active same-amount refund rate jumps (correct_transaction
                                writes off the gap on a closed bill). Example: $38.17 refunded at
                                131 (counted 5,000) on a 15,000 bill; at 1,310 it is 50,002.7, and
                                45,002.7 is written off.
                                CORRECTION CHECKED AT THE END RULE (owner, 2026-12-09, 0270): a
                                correction checks the drawer and the tips once, on its final
                                result, never between taking the old row out and putting the new
                                one in (app.money_check_at_end: the two guards wait, and
                                correct_transaction applies the same two rules at its end: a
                                drawer may not end below 0 and lower than it was, INSUFFICIENT_FUNDS;
                                tips may not end below 0 and lower than they were, TIPS_EXCEEDED, 0422). Why:
                                halfway, the old row is gone and the new one not yet there.
                                Example: a 10,000 cash debt payment is moved from Ahmed to Omar
                                after the drawer was emptied; taking Ahmed's out made the drawer
                                −10,000 for a moment, and the right fix was refused. A cash tip
                                already handed out, fixed to card, was refused the same way.
                                Change rows (is_change) and write-offs have nothing to
                                correct and are refused. A payment that has change rows
                                (id_payment_transaction points to it): in the same call each
                                change row is cancelled too and either saved again linked to
                                the new payment row (p_change_amount NULL) or replaced /
                                cleared via p_change_amount and p_change_id_currency (0447),
                                so the change always belongs to a payment that exists
                                (CHANGE GIVEN BACK RULE).
    write_off_debt(id_business_customer, id_reservation, amount, note)
                              → forgives all or part of a customer's debt: a customer who will
                                never pay. Inserts one 'debt_write_off' row for the customer, on
                                the bill of that debt, in the base currency; no money moves and
                                the bill does not change. Refused with DEBT_OVERPAY if it is
                                more than is still owed on that bill (BILL DEBT RULE).
    return_items(id_reservation, items, back_to_stock, refund_way, note)
                              → a customer brings items back after paying (above all a
                                retailer's return the next day). items = each returned parent
                                line and how many units come back.
                                1. A whole line is cancelled with the cancel_order_line logic
                                   (its split children too): back_to_stock = true puts the units
                                   back in their batches; false records them 'damaged'
                                   (WASTED LINE RULE: they came back used or broken).
                                2. Part of a line (1 of 3): the whole line is cancelled (units
                                   back to their batches), then the kept units go back on the
                                   bill, from the same batches in the same order (the returned
                                   units are those of the last batches), saved like any line
                                   split over batches (SPLIT-PRINTING RULE): one reservation_order
                                   row per batch, the first the parent and the others pointing
                                   to it (parent_order_id), each with its own id_product_finish
                                   and the price_buy of the original row of that batch, the
                                   same price_sell, one 'sold' movement per batch, and
                                   is_printed = true (nothing goes to the kitchen). The other
                                   fields (note, customer_number, id_staff, id_customer, id_menu,
                                   id_reservation_gift_receiver) are copied from the original
                                   line; id_reservation_order_pending is NOT copied and stays
                                   empty. Not fn_place_order_line: no FEFO, no current price. If
                                   back_to_stock is false, the returned units are then recorded
                                   'damaged' on the batches they came back to, linked to
                                   the returned line (id_reservation_order).
                                   Why one row per batch: one row points to one batch and holds
                                   one cost. Example: 10 bottles of shampoo were sold as 7 from
                                   delivery 1 (reservation_order.price_buy 4,000) and 3 from
                                   delivery 2 (4,500); 2 come back, so the kept 8 are saved as
                                   7 at 4,000 and 1 at 4,500, and reservation.profit stays right.
                                   Why the app-order link is not copied: the cancelled original
                                   keeps it and still shows where the order came from; the kept
                                   line is what the return made, not the app order. Example:
                                   Sara's 3 colas ordered in the app
                                   (reservation_order.id_reservation_order_pending 77), 1
                                   returned: the cancelled line of 3 shows 77, the kept line of 2
                                   shows none.
                                   (Replaced: the kept units were "a new line with the same
                                   price_sell and price_buy" and "the original line's other
                                   fields".)
                                3. RETURN DISCOUNT RULE (owner's decision, 2026-11-23): a fixed
                                   ('amount') discount shrinks by the same share as the bill:
                                   new value = old value × total after the return ÷ total
                                   before, rounded half away from zero to 3 decimals, at least 0.001 (the table
                                   refuses 0; MONEY IS A NUMBER RULE, 0244). A bill that is now 0 keeps its discount (its
                                   final_total is 0 either way). A percent discount is not
                                   touched: it already shrinks with the bill. The return's Log
                                   row names the discount's old and new value. Open and closed
                                   bills alike; cancel_order_line does not shrink it (on an
                                   open bill staff see the new total before anyone pays).
                                   Why: a fixed discount is given for the items bought
                                   together; kept whole on the smaller bill, it pays back the
                                   full menu price of what comes back, not what was paid for
                                   it. Example: 2 burgers at 15,000 with 10,000 off
                                   (reservation.final_total 20,000), paid 20,000; 1 comes back:
                                   the discount becomes 5,000, the bill 10,000, and on a closed
                                   bill 10,000 goes back. Before, the discount stayed 10,000, the
                                   bill became 5,000 and 15,000 went back: the kept burger cost
                                   5,000. refund_bill saves a complaint as an 'amount' discount,
                                   so the same held after every complaint: 30,000 paid, 20,000
                                   back for a complaint, 1 of 2 burgers returned → 10,000 went
                                   back and the kept burger cost nothing (now, on a closed bill,
                                   5,000 goes back). On an open bill the discount still shrinks
                                   and no money moves (step 4).
                                4. Money. On an open bill (reservation.is_discharged false) nothing
                                   is given back. reservation.paid stays, even when it is above
                                   the new reservation.final_total. close_bill gives that extra
                                   back when the bill closes (OPEN BILL RULE). Why: a deposit is
                                   a reservation_transaction of type 'payment'. Example:
                                   reservation.paid 100,000 and the only reservation_order is a
                                   drink of 1,500; returning it sets that
                                   reservation_order.is_deleted and reservation.final_total to 0.
                                   Giving back paid − final_total here inserted a
                                   reservation_transaction of type 'refund', amount −100,000, and
                                   the deposit left the drawer while the guest was still here.
                                   Now the 100,000 stays until close_bill.
                                   On a closed bill, the money back is what was paid above the
                                   bill's new final_total: exactly what the final total went down
                                   by (the shrunk discount is counted). It goes back as MONEY
                                   BACK says: first off what the customer still owes, off
                                   write-offs and forgiven debt, the rest by refund_way.
                                Prepared products (no batch) only leave the bill.
    refund_bill(id_reservation, amount, refund_way, note)
                              → money back on a closed bill with no item coming back, e.g.
                                after a complaint. Raises the bill's discount by amount (an
                                'amount' discount; a 'percent' discount is first turned into the
                                amount it took off), then gives the same amount back as MONEY
                                BACK says (first off what the customer still owes, off
                                write-offs and forgiven debt, the rest by refund_way). Refused if amount is more than the bill's
                                final_total.

  Note: discharge_reservation is internal — called ONLY by close_bill.
        The app never calls it directly: it is never granted to logins (RPC ONLY RULE),
        so the database refuses a direct call.

  Triggers on ledger tables remain as a backstop (overpay check, reversal fill,
  image cap): they run on every write, so they also catch a function with a bug.
  Logins cannot go around the functions at all (RPC ONLY RULE).

  Status flags:
    Reservation.is_discharged, reservation_order.is_done
      written ONLY by these functions. The app never writes them directly.
    Reservation.is_paid
      derived cache. Written ONLY by fn_reservation_set_is_paid, the bill
      row's own trigger, from its paid and final_total (PAID FLAG RULE).
      No function and no app code writes it.
```

## Rules that were written between the tables

Moved word for word from the table part of the design notes on 2026-11-22. Each table's own
text is in its `sql/tables/` file's header.

```text
CLOSED BUSINESS RULE (closed decision): a business is never deleted; it is CLOSED.
  1. Only the owner closes it, from settings, after a warning that the app cannot undo it.
     A cloud function sets Business.closed_at = now() on the cloud.
     A hybrid business is first switched to cloud (SYNC BARRIER), then closed; an unpaid one subscribes first,
     because the switch needs sync (SUBSCRIPTION RULE point 7). Why: the
     switch already drains every queued row and leaves the local server read-only for good,
     so nothing is lost and no late push can reach the cloud after the close.
  2. Once closed:
     - every write is refused with BUSINESS_CLOSED: fn_block_on_lockdown checks closed_at on
       both servers, and every customer cloud function (checkout, joining a table, gift
       wishes, chat) checks it too; a new app order or gift wish is also refused by the table itself
       (trg_reservation_order_pending_available, 0085), and get_menu refuses a closed business (0085), so its link never
       shows the menu;
     - nobody can log in to the staff app; the customer link go.fasolya.com/<slug> shows
       "This business is closed";
     - nobody reads its rows any more, also with a login issued before it closed: the RLS helpers
       (fn_rls_staff_business, fn_rls_staff_business_with, fn_rls_server_business) return nothing for it
       (0058, 0059), and its shop PC's login is refused by every function made for it (fn_server_login, 0211; tested for
       every function at once, sql_test/attack/00_permission_matrix.sql). Why: a cashier let go and still logged in could otherwise download the customer list;
     - the slug stays taken (the row is kept), so a new business can never take over the old
       link and receive its customers.
  3. All data is kept on the cloud: bills, payments and invoices are accounting records the
     business may need later, e.g. for tax. The owner cannot download it, before or after closing
     (owner's decision, 2026-11-25: NO BACKUP WITHOUT A SUBSCRIPTION RULE, no export at all).
     (Replaced: "Before closing, the owner can download their data.")
  4. A full erase is done only by the developer, on the owner's written request, with a
     documented manual procedure (written before the first such request). Never a button in
     the app. Why: one wrong tap would erase years of records for good.
  Why close and not delete: a half delete is worse than none. An older note said the monthly
  snapshots are deleted with the account; that would erase the yearly totals while the
  payments behind them stay, and on a hybrid business the still-running local server would
  keep pushing rows to a business that no longer exists.

SUBSCRIPTION RULE (closed decision, owner, 2026-11-25; 0113, 0114): each business pays a monthly fee to use the cloud,
after one free month. The local version (a hybrid business's shop PC) is free and always works fully.
  1. MONTHS. business_subscription has one row per month: the free month, made by register_business, then one row per
     payment, made by record_subscription_payment, which the billing Edge Function calls after the payment provider
     confirms a payment (Stripe, on the owner's account in Canada, in US dollars: owner's decision, 2026-11-25), or, for a
     payment by hand, by admin_add_month (point 9). The
     table sets each month's dates itself
     (trg_business_subscription_period): paid before the paid time ends → the month starts where it ends; paid after
     → it starts now. A month is one calendar month: Postgres counts 31 Jan + 1 month = 28 Feb, and the next month counts
     from 28 Feb, so a business that starts on the 31st renews on the 28th from then on (it loses a few days once, then
     never again: owner's decision, simpler than keeping a renewal day). The months are append-only receipts; each
     copies the plan and the price it was paid at, so it is also the price history (no separate history table); the
     one change allowed is marking a paid month reversed (point 8). The end of the newest month not reversed is copied
     to business.subscribed_until (trg_business_subscription_apply; held by
     trg_business_subscribed_until_guard), which every check reads. One payment id buys one month: the same "paid"
     message sent twice returns the first month (UNIQUE payment_ref). A payment whose amount or currency is not exactly
     the plan's price buys nothing (PAYMENT_MISMATCH).
     Why the fee is checked in the function and not taken from the provider: the provider's message says what was
     charged; if our checkout were ever built with a wrong price, a month would be sold for 1 dinar.
  2. PLANS. subscription_plan is read only (a plan or price changes only by a migration). One plan today, 'regular':
     15 US dollars a month (fee 1500 cents, 0115; owner's decision 2026-11-25).
     Every month names its plan, so a later feature limit is one check in fn_require_subscription (the plan of the
     business's current month), with nothing to change in old rows.
  3. UNPAID (business.subscribed_until is NULL or past). On the cloud, only what STARTS something new is refused, with
     SUBSCRIPTION_EXPIRED:
       - a new bill or booking; a new supplier, supplier invoice or product (staff, any mode on the cloud);
       - online orders: a customer's checkout and gift wish, and staff approving an app order (approve_online_order_cloud);
       - customers' requests: joining a table, asking for a chat;
       - sync: apply_sync_batch refuses the push of an unpaid hybrid business. Nothing is lost: the rows wait in the
         shop's sync_queue and are sent, in order, once the business pays. The local server program then waits and tries
         about once an hour, not every 30 seconds, and shows the owner "Cloud backup paused since <date>: subscribe to
         back up your data". An unpaid business has no cloud backup: a shop PC that dies loses what it made since then
         (owner's decision, 2026-11-25). NO BACKUP WITHOUT A SUBSCRIPTION RULE (closed decision, owner, 2026-11-25; do not
         re-open as an issue): the cloud copy is the only backup. The shop PC makes no backup of its own (no USB copy, no
         local copy file) and the app has no export or import of a business's data. Why: the local version is free and
         the cloud copy is what the subscription pays for; a free backup plus an import would let a business copy its data
         out, sign up again for a new free month, and load it back, every month. A business that does not subscribe
         accepts that a dead shop PC loses what it made since it stopped paying. This includes closing: a closing
         business downloads nothing either (CLOSED BUSINESS RULE point 3).
     Each is held by the table itself (trg_<table>_subscription on reservation, booking, supplier, invoice, product,
     reservation_order_pending, join_table, customer_chat → fn_require_subscription_row → fn_require_subscription), so a
     future function cannot forget it (DATABASE IS THE GATE RULE). Everything else keeps working, also on the cloud: what
     is already open is finished (more dishes on an open bill, a cancelled dish, payments, closing, printing, order
     statuses, an invoice's payments), settings, reading, logging in, paying the subscription, switching to hybrid,
     approving a new local server, the certificate of the local address, closing the business, customers leaving a table,
     answering a debt, cancelling their own order and deleting their account, and the nightly reconciliation.
     Example: Riva's paid time ends at 21:00 on Friday with 10 tables open on restaurant.fasolya.com: those 10 are served,
     paid and closed as usual; at 21:05 "New table" is refused. Her customers' app shows "not taking orders right now"
     (get_business: takes_orders = false).
     Why no grace days: the owner's decision (the time ends when it ends); the reminders below warn before.
  4. LOCAL SERVER: fn_require_subscription does nothing there (app.origin = 'local'), and business.subscribed_until stays
     NULL and is never read. The shop PC never asks the cloud whether it may sell. Why: the local version is free.
  5. REMINDERS: the owner gets a push 7, 3 and 1 days before business.subscribed_until (CLAUDE.md section 8), sent by the
     cloud's push sender, which reads that one column; each reminder is sent once (PUSH RULE).
  6. WHERE A NEW TABLE STANDS: the guard test S20 (sql_test/attack/23_subscription.sql) lists every table that does not
     refuse an unpaid business's new rows, with its reason; a new table fails it until it is given the trigger or listed.
  7. CLOSING AN UNPAID HYBRID BUSINESS needs a paid month first (owner's decision, 2026-11-25). Closing a hybrid business
     first switches it to cloud (CLOSED BUSINESS RULE step 1), and that switch sends the shop's waiting rows through
     apply_sync_batch, which an unpaid business may not use. There is no exception for the switch, not even "only to
     close". Why: a switch to cloud can still be cancelled ("Go back to cloud"), so an exception would give a free full
     backup to anyone who starts a switch and cancels it, then comes back to the free local version. Example: Riva used
     the free local version from March to June; to close in June she pays one month, her shop's rows reach the cloud,
     the business switches to cloud, and she closes it. The close screen says so before she starts.
  8. NO REFUNDS, BUT A LOST CHARGEBACK ENDS ITS MONTH (owner's decisions, 2026-11-25; 0121): a paid month is never
     refunded. A card owner's bank can still take a payment back (a chargeback), which no policy can stop. When Stripe
     closes that dispute as lost, the billing Edge Function calls reverse_subscription_payment: the month is marked
     reversed (reversed_at, reversal_ref), and business.subscribed_until moves back to the end of the latest month not
     reversed, usually already past, so the cloud takes no new orders until the business pays again; the next payment
     starts at once (a reversed month is left out of the no-overlap rule). The same message twice reverses once; a
     reversal is never undone; the free month cannot be reversed. The table holds all of it
     (fn_business_subscription_reversal_only, the CHECK and UNIQUE on the reversal columns).
     Why: Adam pays on 3 March and his bank takes it back; without this his café keeps the cloud until 3 April for free.
     Why at "lost" and not when the dispute opens: Stripe can still decide for us; a month taken away and then given
     back would confuse the owner.
     Shortcut: a business that paid two months ahead and loses a chargeback on the first keeps the second (its paid
     time does not move back); it costs at most one month, and needs a payment ahead plus a chargeback.
  9. A MONTH ADDED BY AN ADMIN (owner, 2026-12-20; 0380): until the payment gateway is integrated, a business that paid by
     hand (cash, a bank transfer) is given its month from the admin app (admin_add_month, ADMIN LOGIN RULE). It is a paid
     month like Stripe's, at the plan's price, through the same table and triggers; its payment id is 'admin:' and the
     tap's request key, looked up before anything is refused (fn_request_key_begin, 0386), so a "Try again" returns the month
     the first try saved even if the business closed or locked down meanwhile, and two payments are two taps. The admin's
     reason ("cash, receipt 41") and who did it are kept on admin_action. A month added by mistake is taken back with
     admin_reverse_month, marked reversed as in point 8, but only a month an admin added (MONTH_PAID_ONLINE: Stripe's are
     taken back only by a lost dispute) and only the business's latest month not reversed (ADMIN_NOT_LATEST_MONTH), so
     the paid time moves back by exactly that month. Why the latest only: reversing an earlier one would leave the later
     months in place, and the business would keep time it never paid for. Example: a month meant for Riva is added to
     Adam on 3 March; it is Adam's latest, so reversing it puts his paid time back where it was, and the admin adds it
     to Riva.

SLUG RULE (closed decision): the database itself checks every organization_slug, not only the
sign-up screen.
  CHECK (organization_slug ~ '^[a-z][a-z0-9-]{1,38}[a-z0-9]$')
    -- 3 to 40 characters: lowercase English letters, digits and hyphens; starts with a
    -- letter, does not end with a hyphen. Allowed: riva, riva-erbil, cafe-2.
    -- Why: the slug is part of a web address and of a domain name. "Riva Café" or Arabic
    -- letters break the link when it is shared, and riva café.local.fasolya.com is not a valid
    -- name, so no certificate can be issued and staff tablets cannot install the app or get
    -- push notifications. The business's own name (Business.name) can be in any language.
  CHECK (organization_slug NOT IN ('login', 'logout', 'signup', 'account', 'orders',
                                   'settings', 'help', 'offline'))
    -- RESERVED NAMES: every top-level page name of the customer app (apps/customer/app/).
    -- This is the ONE list (CLAUDE.md section 1 points here).
    -- Why: a business called "orders" would get go.fasolya.com/orders, which opens the
    -- customer app's own orders page, so its customers could never reach its menu.
  Adding a top-level customer page: first check that no business already has that word as
  its slug; if one does, choose another page name. Then add the word to this list, in a new
  migration, in the same change as the page.
  Why: the migration that adds the CHECK would fail on that business, or the business would
  lose its link.

fn_business_today(p_id_business bigint) RETURNS date
  SELECT (now() AT TIME ZONE timezone)::date FROM Business WHERE id = p_id_business;
  -- Every rule that means "today for this business" uses this, never
  -- CURRENT_DATE (see Business.timezone for why).

CITY LIST RULE (closed decision, owner, 2026-11-25; 0116): a business's location and a customer's delivery address pick
their city from one fixed list, never typed text.
  - Two read-only tables, cloud only: country (Iraq, Saudi Arabia, Canada) and city (every town of at least 1,000 people
    and every province or district seat in those countries), each with its name in en, ar, syr and ku where known, its
    province, and its map point. The city gives the country.
  - Built from GeoNames (geonames.org, CC BY 4.0). The license asks for credit: the customer app and the staff app show
    "City data: GeoNames" on their About page.
  - A name missing in the user's language shows the English one. GeoNames has almost no Syriac names; they are added by
    a migration, checked by a Syriac speaker (pending-issues.md).
  - Where it is used: business_location.id_city (BUSINESS DIRECTORY RULE) and customer_location.id_city (0118: a
    delivery address picks its city; every new address must have one, by the table itself; an address saved before
    keeps its typed city and province, NOT VALID, SAFE CONSTRAINT RULE). checkout_order copies the names onto the order.
  - A missing town or a new country is added only by a numbered migration (SQL FIRST RULE); no login and no function
    writes these tables. The ids are GeoNames' own, so a later import keeps every saved city pointing to the same town.
  Why: one city is written many ways ("Erbil", "Hawler", "أربيل", "ھەولێر"). With typed text, a customer searching
  "Erbil" never finds a shop whose owner typed "أربيل", and "near me" has no map point to measure from.

BUSINESS DIRECTORY RULE (closed decision, owner, 2026-11-25; 0117, 0119): customers find businesses by name, type, city
and "near me", pin their favourites, and may look at a business before they sign in.
  1. WHERE A BUSINESS IS (0117): business_location, cloud only, one row per business: its city from the city list
     (CITY LIST RULE), street, building or unit, a directions note, and its exact map point. Only the owner sets it, with
     set_business_location, from the settings page of <type>.fasolya.com; the point comes from the owner's device ("Use
     my current location" while standing at the business), so no map service is needed.
     - Both modes. A hybrid business sets it on the cloud too: it is the one setting that is not view only on a hybrid
       business's <type>.fasolya.com (CLAUDE.md section 2, Hybrid view-only mode). Why: search runs only on the cloud,
       so the location only needs to live there, and the cloud copy of a hybrid business accepts no other write.
     - No Log row, because a hybrid business's Log on the cloud is read-only (SYNC LOCK GUARD); the row keeps who set
       it last (id_staff) and when (updated_at).
     - Any owner login may set it, the POS login too (OWNER REAUTH RULE): it is a public address and switches nothing
       off. An unpaid business may set it (SUBSCRIPTION RULE: it starts nothing new); a closed one may not.
     - Without a point the business is still found by name and city, only not by "near me".
     - The point is at most 50 km from the centre of the chosen city (0120, owner's decision 2026-11-25): the table's
       trigger trg_business_location_near_city refuses it (LOCATION_TOO_FAR), and set_business_location checks first.
       Why: an owner who picks Erbil but taps "Use my current location" at home in Duhok (about 120 km away) would show
       up as "near me" in Duhok. 50 km leaves room for the edge of a big city.
     - get_business shows it on the business's page; every staff member of the business may read it (it is public).
  2. SEARCH (0119): search_businesses, for signed-in customers only. go.fasolya.com is the customer's login page and the
     place to install the app; once signed in, the home list is every open business of every type, and the customer
     filters it by any mix of typed text, business type, city, and "near me".
     - The typed text finds part of the name, the link name, or the city's name in any of the four languages (0214). The Arabic
       letters people type either way count as one: أ إ آ as ا, ة as ه, ى as ي. Why: the search box says "places or cities";
       Lana typed "اربيل" (most people leave out the hamza of أربيل) and was told nothing is there, although Riva is in Erbil.
     - "Near me" sends the phone's own point for that one search; it is never saved. It shows only businesses with a
       map point, nearest first, with the distance in km.
     - Order: the customer's pinned businesses first, then the nearest ("near me") or by name. 30 a page.
     - A closed business never appears (CLOSED BUSINESS RULE). An unpaid one appears, marked "not taking orders right
       now" (SUBSCRIPTION RULE).
  3. FAVOURITES (0119): customer_favourite_business, cloud only, the customer's own pins. add_favourite_business pins
     (pinning one already pinned changes nothing, so a double tap is safe; a closed business cannot be pinned);
     remove_favourite_business unpins (hard delete, SOFT-DELETE RULE list), also for a business that closed since.
     No business and no other customer sees who pinned what; the customer reads their pins only through search.
     Deleting the account deletes them (CUSTOMER ACCOUNT DELETION RULE).
  4. LOOK BEFORE SIGNING IN (0119): a business's own link, go.fasolya.com/<organization_slug> (a QR code, a shared
     link), opens its page and menu without an account: get_business and get_menu (and list_search_listings, point 5) are the only functions a visitor
     (Supabase's anon role) may call, on the cloud only. Ordering, joining a table, chat, gift wishes, search and pins
     still need an account. A POS staff login or the shop PC is still refused, as before. On the page, a visitor's Add puts
     nothing in a basket: it asks them to sign in (owner, 2026-12-11; docs/customer/[slug]/README.md). The staff Menu page
     shows this link as a QR code to print (Menu QR, docs/staff/(shared)/menu/README.md).
     Why: a customer who scans the QR on table 5 only to see the menu leaves if they must make an account first.
  5. SEARCH LISTING RULE (owner, 2026-12-12; 0290, 0294): every open business is shown to search engines unless its owner
     turns it off.
     - business_search_listing, cloud only, one row per business: is_listed, who set it (id_staff) and when. Only the owner
       sets it, with set_search_listing, from Settings → General on <type>.fasolya.com, in both modes (a hybrid business
       sets it on the cloud too, like the location: one more setting that is not view only there). No row = never chosen =
       listed (0294). No Log row (the cloud Log of a hybrid business is read-only); the row keeps who and when.
     - Listed: the customer app's sitemap (go.fasolya.com/sitemap.xml) names go.fasolya.com/<slug>, read with
       list_search_listings, which a visitor (anon) may call and which gives only the listed open businesses' link names
       and when each was set (or, never chosen, when it signed up); and the page lets search engines show it. Not listed: the page tells them to leave it out
       (get_business's in_search, "noindex"), even when someone links to it.
     - A closed business is never listed, whatever its row says (CLOSED BUSINESS RULE).
     - Any owner login may set it, the POS login too (OWNER REAUTH RULE): it makes public only the page anyone with the link
       already sees; an unpaid business may set it (it starts nothing new); a closed one may not.
     Why on by default (owner, 2026-12-12, 0294; replaced the same day: "opt-in, off until the owner turns it on"): a new
     restaurant should be found in Google from its first day, without first finding a setting; the owner who does not want
     it turns it off. The cost, accepted: the sitemap names every open business's link (only its link name, never its
     name or place), so a test business or one still setting up is shown too until its owner turns it off. Example: Riva
     signs up, and "Riva Erbil" in Google finds go.fasolya.com/riva; a home kitchen that takes orders only from its
     regulars turns it off and its page is left out.
  Why: a customer in Erbil opens the app, taps "near me", and Riva's restaurant appears 2 km away with its street and
  "next to the big mosque", first in her list because she pinned it. Without a location table the app could only
  search by name.

ONLINE PAYMENT GATEWAY RULE (owner, 2026-12-13; 0295, 0299, 0300, 0301, 0302, 0303, 0304, 0307, 0314, 0315, 0318, 0319, 0320, 0321, 0342, 0359, 0360, 0361, 0370, 0375, 0407, 0425, 0435): each business takes online payments into its own ZainCash,
FastPay or Qi Card account (one, two or all three; the customer chooses among those switched on), never through Fasolya,
which never holds the money.
  1. The account: business_payment_gateway, cloud only, one row per business and provider. What is not secret is in
     settings (fn_payment_gateway_settings_ok: ZainCash {"client_id"}; FastPay {"store_id"}; Qi Card {"terminal_id", "username"},
     in plain English letters, digits and signs, 0315: Qi Card's header and Basic login carry nothing else, so a terminal
     typed in Arabic digits (٢٣٧٩٨٤) never reached Qi Card; the Settings page turns those digits into 0-9 as they are typed); the provider's
     secret is kept encrypted in the project's Vault (vault.secrets, named payment_gateway/<id_business>/<provider>), and
     the row keeps only its id and last 4 characters. No login reads or writes the table; the owner reads it through
     get_payment_gateways, which never gives the Vault id.
     Why the Vault: the secret lets anyone take or refund the business's money; in a column, one wrong policy, a copied
     backup or the shop PC's sync would show it in plain text.
  2. Saving: only through the payment-gateway cloud function (cloud/functions/payment-gateway). With the owner's own login
     it asks payment_gateway_owner (the owner's email login, never the POS login, since the logins decide where customers'
     money goes: EMAIL_LOGIN_NEEDED; at any time, owner 2026-12-13, 0310: "they should be able to change it no matter how long
     they have been logged in"; replaced: an email login made in the last 10 minutes, OWNER REAUTH RULE); then it asks the provider whether the logins typed work (ZainCash: a
     login; FastPay: an order that cannot exist, answered "not found" to a store it knows; Qi Card: a payment's status) (or the
     saved secret, when only the settings change); only if the provider gives one does it write the secret to the Vault
     and call save_payment_gateway, as the role fasolya_payments, in one transaction. A refused check saves nothing.
     Example: a waiter who saw the owner's POS password cannot put his own ZainCash account on Riva's bills.
     Another account (other settings, or test and live) is saved at any time, even while a customer pays (owner, 2026-12-18,
     0370): each try keeps a copy of the account it is paid into (customer_online_payment.gateway_settings, gateway_secret_id,
     gateway_is_test_mode), made by the table when the try is saved and never changed (trg_online_payment_account), and is
     started, and asked about by the customer's way back and the payment sweep, with that copy only. Another account gets its
     own Vault secret (trg_payment_gateway_own_secret); the payment-gateway function keeps the old secret, renamed, for the old
     account's tries, and no other business or provider may take it. A new secret alone is the same account, written over the
     same secret. Why: a try was asked about with the account as it is now, so a try paid into the old one was looked for in
     the new one. Example: Sara pays 30,000 at 20:25 into FastPay store "riva-old", FastPay's status service is down, and at
     21:40 Riva saves "riva-new"; her try is still asked at riva-old, and table 4's bill shows it paid. (Replaced 0370: 0359
     refused another account with PAYMENTS_IN_PROGRESS while a try of the old one was pending and under an hour old, while a
     try is asked about for 24 hours.)
  3. Switching on: set_payment_gateway_enabled, any owner login (it changes where no money goes). Only an account whose
     last check passed (test_passed) may be switched on; the table holds it (CHECK NOT is_enabled OR test_passed).
     "Test connection" checks the saved logins again (record_payment_gateway_test, fasolya_payments); a failed check
     switches it off. Example: Riva types her secret with one letter wrong; the check fails, nothing is saved, and her
     customers never meet a payment that cannot work.
  4. Test or live: is_test_mode sends the business's payments to the provider's test server (no real money). FastPay's
     live server is in its documentation; ZainCash's and Qi Card's are set on the cloud function (ZAINCASH_LIVE_URL,
     QICARD_LIVE_URL) once each gives it at the contract, and until then a live account with it cannot be saved
     (GATEWAY_LIVE_UNAVAILABLE). ZainCash and Qi Card publish test logins; FastPay gives each merchant its own test store.
     Test payments only on the development project and the developer's computer (owner, 2026-12-13: "it should show only on
     development, not on production"): the payment-gateway cloud function tells them apart by the project's own address
     (testPaymentsAllowed), and on production never saves or checks a test account (TEST_PAYMENTS_OFF), nor starts or asks
     about a payment with one (the customer gets PAYMENTS_UNAVAILABLE; the try, with no page, holds the bill only its first
     minute); the sweep skips one. The
     Settings page shows Test or Live only where test payments are taken; elsewhere every account is live.
     Why the function and not the table: hosted Supabase lets no migration set a database setting, so the database cannot
     tell the development project from production; the function is the only way a secret reaches a provider.
     Example: an owner left Qi Card on its test server; a customer paid 40,000 IQD with Qi Card's published test card,
     the bill closed and no money was taken.
  5. Both modes: a hybrid business sets it on its <type>.fasolya.com (a cloud-only setting, not view only there), as its
     location. No Log row (the cloud Log of a hybrid business is read-only); the row keeps who (id_staff) and when.
  6. The customers' payments: customer_online_payment, cloud only, the cloud their source of truth in both modes: a cloud
     business's bill gets its payment at once; a hybrid shop PC takes each confirmed payment from the cloud and puts it
     on its own bill (point 8); the customer sees their own payments in the app (the table's
     Bill tab and History) at once, also while the shop PC is offline. The functions that write it come with the
     customer's "Pay online" (0296, below).
  7. Pay online (owner, 2026-12-13; 0296, 0299): a seated customer's Bill tab offers it when one of the place's accounts is
     on and its base currency is the Iraqi dinar; with more than one on (get_my_bill's pay_methods), the customer picks the
     way (start_online_payment's p_provider, only one switched on, else PAYMENTS_OFF). Three choices: Pay full (all that is left), Pay mine (my dishes with my share of the
     discount, less what I already paid online), Custom (up to what is left); start_online_payment works out
     the amount, counting the tries still waiting (pending and holding the bill: 15 minutes once the provider gave its page,
     1 minute before, fn_online_payment_holds, 0317), and on a hybrid business the tries already paid that the cloud's bill
     does not show yet (not taken by the shop PC, or taken but their payment row not synced back: 0338, as start_debt_payment), so
     the bill is never paid twice (PAYMENT_WAITING). Why the paid ones: a hybrid bill lives on the shop PC, so the cloud's
     reservation.paid shows a payment only after the PC takes it (every 20 seconds) and syncs. Example: Sara pays table 4's
     40,000; a few seconds later Ali's Pay full asked for 40,000 more. Only a paid try not yet on any bill counts: one the cloud put on
     the bill before a move to the shop PC is never taken by the PC (0339). The Pay online window shows the same numbers before
     anyone pays (get_my_bill's pay_amounts, one calculation with start_online_payment: fn_bill_online_amounts, 0339): the bill's
     total, what is paid, what is pending until it is confirmed, and what is left, which is exactly what Pay full charges; with a
     payment pending it advises waiting until it is confirmed before paying a second time (owner, 2026-12-15). Example: table 4
     owes 40,000 and Sara is paying 15,000; Ali reads 15,000 pending and 25,000 left, and Pay full charges 25,000.
     ONE ROUNDING, THE PROVIDER'S STEP (owner, 2026-12-15, 0342): every amount is exact (my dishes, my share of the discount,
     what is left), and only the amount charged goes down to the smallest amount the provider can charge
     (fn_online_payment_step: whole dinars for ZainCash, FastPay and Qi Card); a custom amount must be a whole number of it
     (AMOUNT_DECIMALS). The step belongs to the provider, not the currency (a currency has no decimals, 0244), so a provider
     that charges USD or CAD in cents is added there with 0.01. Why: each dish was rounded to a whole number, so in a USD
     business a $3.50 coffee and a $2.50 tea showed "Only mine: $7" of a $6 bill. Example: 7,502.5 IQD left charges 7,502
     with ZainCash, and the 0.5 stays on the bill. A try with no page
     after that minute gets none (set_online_payment_ref and the table's trg_online_payment_ref_in_time: PAYMENT_TRY_FAILED;
     the customer taps again). Only the provider's answer ends a try, paid or failed (owner, 2026-12-15): a failure of the
     payment-gateway function's own (the provider unreachable, no account, the page too late) leaves the try as it is, and
     with no page it stops holding the bill after its minute. Once that minute is over, such a try can never get its page,
     so no provider answer can come for it: every minute wake_payment_sweep marks it failed ("no payment page within a
     minute", 0345). Why: it stayed pending for ever, so the customer's bill showed "Waiting" all night, and each Try again
     on it asked the provider for a new payment nobody could pay. Why the first rule: a "Try again" runs beside the first tap on the same try;
     its failed call marked failed the try the first tap had just given a page. Example: Sara pays 1,000 on Qi Card's page
     from her first tap; her Try again cannot reach Qi Card and marked the try failed; Qi Card's "paid" was then ignored,
     and the 1,000 never reached table 7's bill. Why a minute: a start takes about 20
     seconds, and a try whose start broke (a database error) held the table 15 minutes with nobody paying. Example: Sara's
     Pay full of 48,000 never reached Qi Card's page, and for 15 minutes Ali read "Someone at your table is paying right
     now". Why no page after it: Ali may then be paying the same 48,000, and both would pay.
     The page is saved under the bill's lock, the one start_online_payment holds while it counts the tries on their way, and
     a bill's try gets it only while the bill's money still covers it: final_total less paid less every try on its way, this
     one included, not below 0 (0361; set_online_payment_ref locks the try, then the bill; trg_online_payment_ref_in_time
     counts it: PAYMENT_TRY_FAILED). Why: the minute was counted from when the save began. Example: Sara's save began at 59.9
     seconds and Ali's Pay full of 48,000 started at 60.1; both got a page and both paid 48,000. It also refuses a page once
     the cashier took the money meanwhile. A debt's try is not counted so: only its customer pays it, and a debt paid at the
     cashier meanwhile goes to Corrections (point 12). A tap's request key gives back only its own try (0314, REQUEST KEY RULE): the same key with another
     place, choice, amount or provider is refused (REQUEST_KEY_REUSED), and the try is started and asked about with the
     provider it was saved with. The customer's own earlier tap answers for itself, never as "someone at your table": it
     already reached the provider's page (PAYMENT_STARTED) or it ended (PAYMENT_TRY_FAILED), and the app's next tap is a new
     try. Example: Sara taps Pay with ZainCash, gets no answer, picks Qi Card and taps again; before 0314 the first tap's try
     came back and was started at Qi Card while it named ZainCash, so the sweep asked ZainCash about it for an hour.
     The same holds when both requests of one tap reach the provider (owner, 2026-12-15): the one whose page is saved second
     answers from the try as it is then (PAYMENT_STARTED, or PAYMENT_TRY_FAILED once it ended), and its own page is never
     shown. Why: it answered INVALID_VALUE, the customer read an unclear error while their page was open, and the developer's
     log got a "critical" entry for a normal retry. Example: Sara's Pay is slow, she taps Try again, both reach Qi Card.
     The payment-gateway cloud function starts the payment with that provider (set_online_payment_ref keeps
     its reference: ZainCash's transaction id, FastPay's order id, Qi Card's payment id), sends the customer to the provider's
     own page (its own address and nothing else: payzaincash.iq is not ZainCash), and on the way back asks the provider itself (never trusting the return; a "paid" reply is credited only when it explicitly reports both the expected amount and IQD currency — missing, blank, or mismatched fields fail closed and log PAYMENT_AMOUNT_MISMATCH) and
     records the answer with finish_online_payment (fasolya_payments only): paid puts a card payment with no staff member on
     a cloud business's bill (owner: "it should be card"), at most once, noted with its provider and try ("Qi Card · online
     payment 812", 0302; before, every one was noted "ZainCash", so the owner looked for a Qi Card payment in ZainCash's
     statement); failed keeps the provider's reason. A phone that never comes back is covered by the sweep (point 9).
     A paid try whose bill was closed meanwhile is recorded on that reservation as `reservation_transaction.type = 'overpayment'`
     and staff return it directly on the bill via `refund_overpayment` (point 10, 0424–0426).
     Why the database works out the amount: a phone could send any number. Example: two friends both tap Pay full on a
     40,000 bill; the second is refused while the first is on the provider's page.
     Why the cloud: it always has internet, so a payment is never lost or unnoticed on a shop PC. Example: Riva's internet
     drops while Sara pays 25,000 IQD; Sara's phone shows "Paid online", and the payment reaches table 4's bill when the
     shop PC is back.
     A failure nobody foresaw in the payment-gateway function or the sweep is written to system_error_log (PROGRAM_ERROR,
     or the database's own code; critical for a customer's payment), never only to the function's console, which nobody reads.
  8. A hybrid business (owner, 2026-12-13: "build the fetch"; 0300, 0301): the cloud cannot write a hybrid business's bill
     (SYNC LOCK GUARD), so finish_online_payment leaves the paid payment without a bill row, and the business's active shop
     PC takes it: list_online_payments (cloud, its own login; a cloud business gets none) gives the paid payments it has not
     taken; apply_online_payment (local, the PC program's role only) puts each on its own bill as a card payment with no
     staff member, the same call finish_online_payment makes on the cloud, its note naming the provider and the cloud's
     payment ("ZainCash · online payment 812"); mark_online_payments_taken (cloud) marks it taken (customer_online_payment.
     taken_at) with the row it made — including a `type = 'overpayment'` row when the bill was already closed (0426) — or
     with none only if the bill does not exist on the PC (point 10). The PC looks when it starts and every 20 seconds
     (shop-pc/server/src/cloud/online-payments.ts): the payments table cannot be watched live, since no login may read it.
     Once only: apply_online_payment's request key is made from the cloud's payment id (REQUEST KEY RULE), so a payment put
     on the bill and then listed again (the internet dropped before the cloud heard it was taken) adds nothing. And for good
     (owner, 2026-12-15, audit #7; 0344): the key is deleted after 2 days, so every payment the PC takes, applied or not, is
     also kept in online_payment_taken (local only, never deleted), and the same payment listed again even weeks later
     answers the first answer. Example: the internet drops just as Sara's 18,000 goes on table 4 and is back 3 days later;
     the cloud lists it again, and the bill still shows 18,000 paid. Not taken
     while it cannot be put on the bill (moving back to the cloud, an error): the next look tries again.
     Why 20 seconds: the cashier must see it paid before taking the money a second time. Example: Riva (hybrid); Sara pays
     18,000 IQD with ZainCash at table 4; within 20 seconds the cashier's tablet shows it paid.
     NEW SHOP PC TAKES AGAIN (owner, 2026-12-19, 0375): the PC tells the cloud it took a payment, and its sync sends the
     payment row a moment later. When the owner approves another PC (approve_local_server), every paid payment marked
     taken whose payment row is not on the cloud has its mark and its row number emptied, in the same transaction, so the
     PC approved now is given it again and puts it on its own bill (or records `type = 'overpayment'` on that reservation
     when the bill is already closed, point 10). A payment whose row arrived, and one taken with no row, stay as they are;
     the PC before can send nothing more (ONE ACTIVE SERVER RULE).
     Why: the cloud hands out only payments not taken, and Corrections (`list_overpaid_bills`) lists reservations with
     unreturned `overpayment` rows, so a payment whose row died with the old PC was in no list. Example: the old PC puts
     Sara's 18,000 on table 4 and tells the cloud, then its disk dies before the row is sent; the new PC had table 4 unpaid,
     the cashier asked Sara for 18,000 again, and no screen showed the money she paid.
  9. The payment sweep (owner, 2026-12-13: fix "a customer who pays but doesn't come back pays twice"; 0302): a try was asked
     about only when the customer's phone came back from the provider's page. Now every minute (pg_cron) wake_payment_sweep
     first ends each try with no page over a minute old (point 7, 0345), then wakes the payment-sweep cloud function when a try waits without an answer; it asks the provider about the tries
     list_waiting_online_payments gives (pending, started by the provider, at most 100) and records the answer with
     finish_online_payment as soon as the provider gives it: "paid", so the bill gets it as if the customer had come back (a
     hybrid business's shop PC then takes it, point 8), or "failed" (0360; replaced: "failed" only once the try was over an
     hour old). A try is asked for 24 hours: every minute in its first hour, then every 10 minutes from its last ask (0316;
     replaced: 1 to 60 minutes, only "paid"; 0360 replaced: when its age in whole minutes ended in 0). Each run takes the tries
     never asked first, then the ones asked longest ago (customer_online_payment.asked_at, marked as it lists them; 0360,
     replaced: the 100 newest every run). Why: abandoned pages stay pending at the provider all day, so on a busy night the
     100 newest filled every run and an older paid try was never asked. Example: Sara pays 40,000 at 21:00 (try 812) and
     loses signal; with more than 100 newer tries always waiting, 812 left the list at 21:00 the next day, still pending,
     and table 4 paid again in cash.
     A run works at most 25 seconds; the tries it listed but never reached are given back, marked never asked
     (release_waiting_online_payments, 0369), so the next run asks them first. Why: they stayed marked asked, and the
     oldest, at the end of the list again each time, were never really asked. Example: on a busy Friday Sara pays 30,000
     for table 4 with ZainCash at 20:50 and her phone dies; her friend pays the 30,000 again in cash, and the sweep hears
     "paid" only at 23:30.
     Why 24 hours: a provider that cannot answer for an hour left a paid try pending for ever. Example: Sara pays 40,000 at
     21:00, Qi Card's status service is down until 22:10, and the money sat in Riva's account on no bill and no screen. Why
     every 10 minutes after the first hour: an abandoned try asked every minute for a day is 1,440 calls. A failed try is
     final (owner, 2026-12-15: "if a payment failed, then it failed"): the customer's next tap is a new try, a new
     customer_online_payment row. Recording "failed" takes the abandoned tries off the list. A try still waiting stops holding the bill after 15 minutes anyway (point 7). Every payment keeps
     the provider's own id (customer_online_payment.provider_ref), so it can be asked about at any time.
     An account is asked nothing more in a run only when its provider gives no answer (down, too many questions, logins
     refused); an answer about one payment (Qi Card's "payment not found", an id the provider cannot read) leaves only that
     payment waiting (0316). Why: that one try, asked first every minute, stopped the whole account. Example: Qi Card does
     not know try 901; tries 880 and 885, paid by customers who lost signal, were never asked.
     Its address and key are in each project's Vault ('payment_sweep_url', 'payment_sweep_key', and PAYMENT_SWEEP_KEY on the
     function); until they are set nothing is asked, and a payment is recorded only when the phone comes back.
     Why: after 15 minutes the bill asked for the money again. Example: Sara pays 40,000 IQD with Qi Card at table 4 and
     loses signal on Qi Card's page; a minute or two later the bill shows it paid, before the cashier takes 40,000 cash
     from her friend.
  10. Late online payments & overpayments on the reservation (owner, 2026-12-26; 0423–0426; supersedes the pre-0424
     add_take_money / two-server give-back flow for all new payments):
     - Every online payment confirmed after its bill closed (or after a debt was already paid) is recorded directly on
       that reservation's `reservation_transaction` with `type = 'overpayment'`, `payment_method = 'card'`, positive
       `amount`, and `customer_online_payment.id_reservation_transaction` set (finish_online_payment on cloud;
       apply_online_payment and apply_online_debt_payment on local). It does NOT change `reservation.paid`, closed-bill
       balance checks, or sales reports (`report_period_sales`).
     - Staff see unreturned overpayments (`SUM(amount_in_base_currency) WHERE type = 'overpayment' > 0`) on Corrections
       via `list_overpaid_bills` (both cloud and local, works offline on hybrid) and right on the bill's Money list.
     - Staff return the overpayment directly on that reservation via `refund_overpayment` (inserting a negative
       `type = 'overpayment'` row on `reservation_transaction`, even when the bill is closed): `'cash'` lowers
       `business_summary.balance` automatically (subject to `INSUFFICIENT_FUNDS`); `'card'` / `'transfer'` (returned in
       the provider's app) leaves the cash drawer untouched. `trg_reservation_transaction_refund_cap` refuses returning
       more than was overpaid (`REFUND_MORE_THAN_PAID`). On hybrid, returning runs 100% locally with no cloud round-trip
       and syncs up like any other bill transaction.
     - Replaced in 0438–0439 (owner, 2026-12-27): the pre-0424 `add_take_money` / cloud-relay path
       (`list_late_online_payments`, `give_back_online_payment`, their `_server` helpers, `fn_late_online_payments`,
       `fn_give_back_online_payment`, and local `record_online_payment_given_back`) was removed after migrating any
       stranded pre-0424 rows onto `reservation_transaction` (`type = 'overpayment'`), so every reservation payment and
       refund goes through `reservation_transaction`.
     Why: the money was in the business's account and nobody saw it, so the customer was never given it back. Example: Sara
     pays 18,000 IQD with ZainCash as the cashier closes table 4 with cash; Corrections shows "Overpaid bills — Bill #4:
     18,000 IQD" (`reservation_transaction.type = 'overpayment'`); the cashier returns 18,000 from the drawer via
     `refund_overpayment`.
  11. No online payment during a move (owner, 2026-12-13: "just block the payment if the restaurant is doing migration from
     cloud to local or vice versa"; 0307): from the owner's "Move back to the cloud" or "Switch to the shop PC" until the move
     ends or is cancelled (business_sync.switch_requested_to set), start_online_payment refuses a new try (PAYMENTS_PAUSED:
     "pay the cashier"). It takes the business lock that request_mode_switch takes, so no try begins in the middle of it.
     The table holds it too: trg_online_payment_not_during_move refuses a new try row with the same code.
     - The move waits for the payments already started (fn_online_payments_waiting): tries still on the provider's page
       (pending and holding the bill, point 7: 15 minutes with the provider's page, 1 minute without, 0317) and, on a
       hybrid business, payments paid that the shop PC has not taken yet. Back to
       the cloud: the shop PC locks (SYNC BARRIER step 2) only once get_sync_position says none is waiting. To the shop PC:
       switch_step('freeze_for_hybrid') refuses (PAYMENTS_IN_PROGRESS) and the PC asks again.
     - One confirmed after the PC locked (a customer on the provider's page more than 15 minutes): the lock ends by its own
       5 minutes, the PC puts it on its bill, and the move is tried again (SYNC BARRIER step 2); switch_step('finish_to_cloud')
       refuses with PAYMENTS_IN_PROGRESS while one waits (0343, audit #21), so the cloud never takes over before the bill has
       it. (Replaced: "left on purpose: it reaches no bill; Corrections lists it".)
     Why: a payment that finished in the middle of a move reached no bill. Example: Sara pays 18,000 IQD with ZainCash while
     Riva moves back to the cloud; the shop PC, already locked, cannot put it on table 4's bill, and the cloud then lists it
     as paid after the bill closed, although table 4 is still open on the cloud.
  12. Pay a debt online (owner, 2026-12-13: "the customer should be able to make an online payment to the selected debt, and
     it will automatically deduct from the debt"; 0318, 0319, 0320): in the customer app, Account → Debts shows Pay beside a
     debt the customer confirmed (DEBT CONFIRMATION RULE) that is still owed, when the place takes payments online
     (list_my_debts' pay_methods). start_debt_payment (cloud, the customer's own login) takes the debt (list_my_debts' id),
     the amount (none: all that is still owed) and the provider; it refuses a debt not theirs (NOT_FOUND), not confirmed
     (DEBT_NOT_CONFIRMED), more than is left (OVERPAY), and counts the tries on their way (PAYMENT_WAITING) as Pay online does
     (points 7 and 11). The try is a customer_online_payment row on the debt's bill that names the debt's customer
     (id_business_customer).
     - Paid, it becomes a card 'debt_payment' row on that customer, by no staff member, noted with the provider and the try
       (fn_take_online_debt_payment, one step for both servers): the debt goes down (business_customer.debt), and the closed
       bill's paid never moves (CLOSED BILL BALANCE RULE: a debt payment is not in the bill's paid). Cloud: inside
       finish_online_payment. Hybrid: the shop PC takes it (list_online_payments gives id_business_customer) and calls
       apply_online_debt_payment, once per payment (its request key, and for good online_payment_taken, 0344: Ahmed's 10,000
       comes off his 30,000 once, even when the internet was down 3 days before the cloud heard it was taken).
     - All or nothing: a payment bigger than what is still owed (the cashier took cash meanwhile) is recorded directly on
       the debt's reservation as `reservation_transaction.type = 'overpayment'` (0425, 0426, 0428, 0429), naming the
       provider, payment id, and customer in `note` so staff see it in Corrections (`list_overpaid_bills`) and return it via
       `refund_overpayment`. Why not part of it: the rest would be money nobody sees.
     - Hybrid: until the shop PC's debt payment reaches the cloud, a paid try still counts as on its way, so the same debt is
       never paid twice from the app; meanwhile the app shows the old amount still owed, for about half a minute.
     - A shop PC still on a version before 0320 sends a debt's payment to apply_online_payment, which finds the bill closed:
       Corrections lists it, nothing is lost.
     Why: a debt could be paid only at the counter, so a customer far from the place could not pay it. Example: Ahmed owes
     Riva 25,000 IQD from Friday; at home he taps Pay, pays 10,000 with ZainCash, and his debt shows 15,000; the closed
     bill still balances.

TIME RULE (closed decision):
  - Every time field in this document (created_at, updated_at, changed_at, booked_for,
    discharged_at, ... written as "timestamp") is timestamptz: it stores the exact moment,
    not a wall-clock reading. Plain `timestamp` (without time zone) is never used.
  - Both databases run in UTC: ALTER DATABASE <db> SET timezone = 'UTC' on the local server
    (set by the installer) and on the cloud (Supabase default).
  - Times are shown to people in Business.timezone by the app, and "today" is always
    fn_business_today. Neither depends on the server's time zone.
  Why: Postgres writes a timestamptz as text in the session's time zone. With the local PC
  on Baghdad time and the cloud on UTC, the same moment is written '...10:00:00+03:00' on one
  side and '...07:00:00+00:00' on the other. Any comparison of the two as text (the retry
  check in CONFLICT HANDLING, and the comparison's old checksum until 0240) then says "different" although nothing differs.
  And with plain `timestamp`, a business that switches modes would see every time move by
  3 hours, because one server saved Baghdad clock times and the other UTC clock times.

BUSINESS REGISTRATION RULE (closed decision): a business is created ONLY by the cloud function
register_business(p_name, p_organization_slug, p_timezone, p_base_currency),
called by the sign-up step of <type>.fasolya.com's login page (EMAIL CODE LOGIN RULE point 1), in ONE transaction. The
business type comes from the address, never from an input (CLAUDE.md section 1); on a developer's computer the address
http://<type>.localhost counts the same (0122): the Origin is only trusted to pick the caller's own new business's type,
so a forged or local one can do nothing more.
  0. The owner first creates their Supabase Auth account and confirms its email. Business.email
     is then taken from that login (auth.jwt() ->> 'email'), never from a typed value; a login
     whose email is not confirmed yet is refused with EMAIL_NOT_VERIFIED and nothing is saved. A Face ID account's
     stand-in address counts as no email (2026-12-22, 0392, 0393; PASSKEY SIGN-UP RULE point 4), and the business table
     refuses it (business_email_real_check): it is marked confirmed, but no inbox receives it, so nobody could ever reach
     that owner. With a real email added on Account, the same login may sign up.
     Why: the owner later logs in with Business.email and each email owns at most one business
     (UNIQUE (email)). A typed email lets anyone take someone else's. Example: Omar signs up a
     fake restaurant with riva.owner@gmail.com; a week later Riva's own sign-up is refused with
     "this email is already registered". (Replaced: register_business took p_email.)
  1. Insert the Business row. Three AFTER INSERT triggers then create:
     a. trg_business_create_owner_staff: the owner's Staff row
          id_business = NEW.id, username = NULL, password_hash = NULL,
          is_admin = true, is_active = true, is_deleted = false.
        This is the ONLY place is_admin is set to true. The owner logs in via Supabase Auth
        with Business.email (his Staff row has no email), and can set a POS username and
        password in settings to work offline. Every other staff row has is_admin = false.
     b. trg_business_create_invoice_counter: the invoice counter
          INSERT INTO business_invoice_counter (id, id_business, counter) VALUES (NEW.id, NEW.id, 0)
          ON CONFLICT (id_business) DO NOTHING
        Why here: the counter exists the moment the business exists, so any code that reads
        it (dashboards, reconciliation, admin tools) never meets a missing row.
     c. trg_business_create_sync_state: the business_sync row (see business_sync below).
  2. Insert the BASE CURRENCY the owner chose (p_base_currency: code and symbol, no
     decimal places: MONEY IS A NUMBER RULE; is_base = true). Its trigger trg_currency_create_summaries creates the business_summary
     row.
  If any step fails, nothing is saved: no business, no staff, no counter, no business_sync,
  no currency, no business_summary.
  THE TIME ZONE IS CONFIRMED (owner, 2026-12-20): p_timezone is saved in Business.timezone and no function changes it
  later, so the sign-up step suggests the device's own zone, shows its city and its clock now, says it can never be
  changed, and "Create my business" opens a window where the owner ticks that they checked it (docs/staff/login/README.md).
  The tick is the screen's only: the database cannot know a person read a line; it still refuses a zone that does not
  exist. Why: a wrong zone puts every time and every "today" hours off. Example: Riva Test was made on Baghdad while its
  owner works in Toronto, and the Dashboard read 18:36 at 10:36.
  A duplicate email is refused by UNIQUE (email) above; the app shows "this email is already
  registered".
  BASE CURRENCY IS A REQUIRED SIGN-UP STEP (closed decision): the sign-up page has a step
  "Your base currency". Its "Create my business" button stays disabled until a currency is
  chosen, and the owner stays on that step, with this explanation shown, until they choose:
    "This is the currency your whole business is counted in: prices, totals, profit and every
     report. Even if you only ever use one currency, you must choose it now. Every sale,
     payment and cost is saved in this currency; if you later accept another currency (for
     example US dollars), the app converts it into your base currency, so all your numbers
     always add up. You can correct it until your first payment, invoice or exchange rate is
     saved; after that it can never change, because all your money is counted in it (BASE
     CURRENCY CHANGE RULE). If you correct it after entering prices, enter your prices again:
     they are saved as numbers in this currency. Choose the currency you keep your accounts in."
  (The text goes into the sign-up page's four translation files and its help entry.)
  Why inside sign-up, not a page after it: if the business were created first and the currency
  asked for later, an owner who closed the browser in between would have a business with no
  base currency, and its first sale would fail (every payment trigger looks up the base
  currency). Inside one transaction that moment can never exist.
  Why this note was rewritten: an older version said "fires two triggers", left out
  business_sync and never said who creates the base currency, so a sign-up built from it
  could not make a single sale.

OWNER EMAIL CHANGE RULE (closed decision, 2026-11-22): the owner is recognised by business.email (the Supabase login
only proves that the person can read that inbox; nothing points to the Supabase account). So when the owner changes
their email, business.email changes, and only after the new inbox is proven:
  1. The owner types the new email, from their email login (a Supabase login with an email code to the current email, at
     any time: OWNER REAUTH RULE, 0313; replaced: one made in the last 10 minutes). request_email_change saves a business_email_change row 'pending', valid 1 hour,
     and expires any older open request: only the newest can be confirmed. An address that receives no mail (a Face ID
     account's stand-in, @passkey.fasolya.com) is refused with INVALID_VALUE (0393).
  2. The app asks Supabase to send a code to the new email (its email-code login, used only as an inbox check). The
     code is made, stored and checked by Supabase, expires and limits wrong tries there; it never reaches the screen
     and is never in our tables.
  3. The owner types the code on the screen still logged in with the old email. Supabase checks it and gives that
     screen a login for the new email, which calls confirm_email_change(request): the login's confirmed email must be
     exactly the request's new email, the request still pending and in its hour, the email not another business's.
     Then business.email = the new email and the request is 'verified'.
  4. From that moment every owner login with the old email is refused on its next tap (LOGIN_AGAIN, fn_staff_login)
     and reads nothing (the RLS helpers), so the owner logs in again with the new email. A POS login carries no email
     and is not affected.
  Only confirm_email_change changes business.email (and register_business sets it at sign-up); a guard test checks
  every function for it. The rows are never deleted: they are the record of who changed it and when.
  Why: business.email is the key to the business. Example: Riva moves from riva@rivacafe.com to riva@gmail.com.
  Without this, nothing changed business.email: she was locked out, and whoever later got the old address became the
  owner. Why the email login: someone who saw the owner's POS password could otherwise move the business to their own
  inbox. Why the code is Supabase's: the database cannot send email, and a code that passed through the app would
  prove nothing.

LOGIN TRY LIMIT RULE (closed decision, 2026-11-23): every staff and owner POS login (link name + username + password)
is checked by ONE database function, check_staff_password, on both servers. The login server (on the cloud the signing
function, the only holder of the cloud key; on the shop's network the local server in hybrid mode: TOKEN SIGNING
RULE) calls it as the role fasolya_login with what the person typed and the address of the device;
on success it signs the person's token. fasolya_login may call nothing else and read no table;
the login servers' own database logins are made members of it at setup (their passwords are never in a migration).
  1. Every wrong try is saved in login_attempt: the address, the link name and the username typed (lowercased), and the
     time. Never the password, right or wrong. (A right login is kept only on a shop PC, without the password, with the
     fingerprint of the tablet's own name: point 7.)
  2. An address with 5 wrong tries for the same link name + username in the last 15 minutes is refused for that login
     (LOGIN_BLOCKED, with the time it may try again), even with the right password. An address with 20 wrong tries
     in the last 15 minutes, for any usernames and businesses, is refused for every login. Tries while blocked are not
     saved. So one address gets at most 5 guesses per login, and 20 in all, in any 15 minutes.
  3. The person on another address is not affected: these two counts are per address, never per username (on a shop PC
     point 7 adds one per username, which never slows a tablet that person uses). Two waiters on
     the same Wi-Fi share an address, so the first limit is per username: one waiter mistyping does not stop the
     other.
  4. A correct login deletes that address's wrong tries for that login. Wrong tries older than 24 hours are deleted every
     night (cleanup_login_attempts, run_daily_jobs).
  5. The answer is the same WRONG_LOGIN for a wrong password, a username or a business that does not exist, and a
     removed member, and bcrypt runs every time, so neither the answer nor its timing tells whether a username exists.
     The right password at a closed business answers BUSINESS_CLOSED; for a suspended member, STAFF_INACTIVE.
  6. The address must be the one the login server saw: on the cloud, read from its hosting proxy's own header, never
     from a header the browser can send; on the local server, the tablet's address on the shop's network. That is why
     only fasolya_login may call the function: a login could send any address.
  7. On the shop's own network (the local server's database) the username is watched too (owner, 2026-12-22, 0397): once one
     link name + username has 20 wrong tries in 15 minutes, from all addresses together, it gets one try a minute
     (LOGIN_SLOWED, with the time to try again), even with the right password, except on a tablet that same username logged
     in on in the last 7 days: there only points 2 to 4 hold. For that a right login is kept in login_attempt (succeeded)
     for 7 days on the shop PC; the cloud keeps none.
     The tablet is known by its address or by its own name (review, 2026-12-22, 0400): the staff app's browser makes a
     random name for itself once, keeps it on the device and sends it with every staff login (p_device;
     shared/services/device-name.ts); the shop PC keeps only its fingerprint (login_attempt.device, SHA-256) with the
     right login. The name opens nothing: the password is checked as always, and points 2 to 4 hold on that tablet.
     Why: the router changes addresses. Example: somebody guesses "omar" and takes each minute's try; after a power cut
     the router gives every tablet a new address, none is known by its address any more, and Omar could not log in
     anywhere for as long as the guessing ran. Now his tablet says its name and logs in at once.
     Why: on a local network anyone takes a new address after every 5 tries, so points 1 to 3 alone let through about
     120,000 guesses a day against one username; now about 2,000. Example: a customer who knows Riva's Wi-Fi password
     guesses "omar" from a new address every few seconds; after 20 he gets one try a minute, while Omar logs in on the
     tablet he uses every day as usual, and whoever is logged in stays so.
     Why the same username, not just any login there: otherwise a waiter logs in as himself from each new address and
     earns 5 more guesses at the owner's password every time.
     Why not on the cloud: an internet address is not changed at will, and staff phones there change theirs all day, so
     anyone on the internet could slow a whole restaurant's logins down.
     Limits: while somebody guesses, the person may have to wait, longer than a minute if the guesser takes each minute's
     try, on a tablet they have not used in 7 days, or one that got a new address and whose browser keeps no name (private
     mode, or its site data was cleared); someone who takes the address of a switched-off tablet gets that tablet's own 5
     tries in 15 minutes; and someone who reads a tablet's name out of its browser is not slowed for that username (the
     name never crosses the Wi-Fi readable, except on the plain emergency page, where the password crosses too).
  Why: a short password with no try limit can be guessed from the internet in minutes. Example: Omar sees Riva's link
  name in her customer link, guesses her username "riva", and tries all 10,000 four-digit PINs on
  restaurant.fasolya.com; with the owner's POS login he adds himself as staff with every permission. Now his address
  is stopped after 5 wrong tries, while Riva logs in from her own phone as usual. Limit: someone with many addresses
  (a botnet) gets 5 guesses per address; the STAFF PASSWORD RULE makes that far too few, and the OWNER REAUTH RULE
  keeps the actions that cannot be undone out of a POS login's reach.

STAFF PASSWORD RULE (closed decision, 2026-11-23): every staff and owner POS password has 8 characters or more (at most
72 bytes: bcrypt ignores the rest), with at least one letter in any language, one number and one special character.
add_staff and update_staff (and set_owner_pos_login through it) check it with fn_check_password before hashing;
anything else is refused with WEAK_PASSWORD and nothing is saved. Numbers: 0-9 and the Arabic-Indic and Persian /
Kurdish digits. Special: the ASCII symbols and the Arabic ، ؛ ؟ ٪ ٫ ٬ ۔. Letter: any other character that is not a
space or a control character, so Arabic, Kurdish, Syriac and English letters all count (owner's decision: no capital
letter is required, so people can use any language). The classes are written by code point, so every server answers
the same whatever its language setting. No business uses the app yet, so there are no old weak passwords to replace.
  Why: a 4-character password is guessed in minutes. Example: "1234" or "riva" are refused; "Riva#2026", "ريڤا#2026"
  and "ܪܝܒܐ!123" are accepted.

OWNER REAUTH RULE (closed decision, 2026-11-23; at any time since 2026-12-13, 0313): on the cloud, the owner's actions that
cannot be undone or that hand the business to someone else need the owner's own email login (Supabase Auth), made with a
code sent to the email (EMAIL CODE LOGIN RULE; amr method 'otp' only, 0186; a password login counts for nothing), however
long ago: close_business, approve_local_server, disconnect_local_server, request_mode_switch, go_back_to_cloud, request_owner_pos_password (OWNER
PASSWORD FROM THE CLOUD RULE) and request_email_change (OWNER EMAIL CHANGE RULE). All seven call fn_owner_reauth right after
the owner check; it looks for the email code in the token's amr, which a POS token never has (the login servers never add
one), so the owner's POS login is refused with EMAIL_LOGIN_NEEDED.
The other owner-only functions (staff, currencies, exchange rates, the owner's POS login) run on both servers and
accept the POS login, because the local server has no email login. Saving or testing a payment account (payment_gateway_owner,
ONLINE PAYMENT GATEWAY RULE) takes the same login with a check of its own (owner, 2026-12-13, 0310). A guard test makes every
new owner-only function either call fn_owner_reauth or be listed with its reason.
  Why: the owner's POS login is reachable from the internet. Example: a waiter watches the owner type the POS password
  on a tablet; at home he pairs his laptop as Riva's server (the real PC is switched off and its unsent sales are lost),
  or closes the business for good. With this rule he would also need Riva's mailbox.
  Why the email code: it is how owners log in (EMAIL CODE LOGIN RULE), and it proves the person holds the owner's
  mailbox. Example: Riva logs in with the code from her email and approves her new shop PC.
  Why at any time (owner, 2026-12-13: "Drop it too"): a login from the last 10 minutes sent the owner to sign in again in
  the middle of a day's work. Example: Riva, signed in since 9 am, was told to sign in again before she could approve her
  new shop PC at 6 pm. Accepted by the owner: someone holding her unlocked phone, signed in, can now do these with no new code.
  (Replaced: only a password login counted, so an owner who logged in with an email code was refused every time; then
  "password or email code", replaced by the EMAIL CODE LOGIN RULE; then an email login made in the last 10 minutes,
  REAUTH_NEEDED, 0062 to 0312.)

OWNER ROW RULE (closed decision): the owner's Staff row is created by registration and no staff
function can make anyone else the owner or take the owner out. (No manager role exists: only the
owner and staff with permissions, owner's decision 2026-11-21.)
  trg_staff_admin_insert (BEFORE INSERT ON Staff, WHEN (NEW.is_admin = true)): refused with
    ADMIN_LOCKED unless the business has no Staff row yet (the owner's own row, created by
    trg_business_create_owner_staff at registration).
  trg_staff_admin_update (BEFORE UPDATE ON Staff, WHEN (OLD.is_admin = true OR NEW.is_admin = true)):
    refused with ADMIN_LOCKED if is_admin changes, or if the owner's row is suspended or removed
    (is_active or is_deleted changes on it).
  update_staff checks the same first, before the username (0238): an owner who signed up by email has no
    username yet, and was told "a username is 3 to 50 letters" instead of the real cause (CLEAR ERRORS).
  (Two triggers, TRIGGER CONDITION RULE. Sync pushes and the LOCAL START download run with
  triggers off and copy the rows as they are.)
  The table itself also holds "one owner per business": UNIQUE (id_business) WHERE is_admin (0075,
  DATABASE IS THE GATE RULE). Why: the two triggers skip during a sync push, so a wrong pushed row could
  give a business a second owner on the cloud; the owner's login (custom_access_token_hook) would then
  pick one of the two rows at random.
  The staff functions (add_staff, update_staff, set_staff_permission, in the required functions
  list) never take is_admin, and set_staff_permission gives or takes away only a permission the
  caller holds themselves (GRANT LIMIT RULE).
  Why: "is_admin is set only at sign-up" was a sentence, not a rule the database kept, and the
  triggers hold even if a function has a bug. Example: with a buggy staff function or an edit
  screen built with every field, Karim could tick is_admin on his own row and take the owner's powers, or suspend the owner's row so
  the owner is refused on every action (STAFF STILL ACTIVE RULE); or he gives himself
  'corrections' to write off bills.

FINANCE READ RULE (closed decision, 2026-11-22): staff read the money tables only with a money
permission; the owner always can (0038). Each table opens with view_reports or the permission of
the screen that works on it:
  business_summary, add_take_money          view_reports, cash_drawer, cancel_cash_drawer
  monthly_business_summary_snapshot         view_reports
  expenditure                               view_reports, expenses, cancel_expense
  invoice, invoice_discount,
  business_supplier_summary                 view_reports, receive_stock, pay_suppliers, cancel_supplier_payment
  invoice_transaction                       view_reports, pay_suppliers, cancel_supplier_payment
The policies call fn_rls_staff_business_with(codes). Bill payments (reservation_transaction),
supplier and expense-type names stay readable by every active staff member: the cashier needs a
bill's payments to close it.
Why: owner's decision: only staff with a finance permission see money. Example: Ali, a waiter
with only take_orders, could open the drawer total, the expenses and the supplier bills. The
screen permissions are in each list because those screens show the rows they work on: the
person receiving stock must see the invoice the stock goes onto.
  COST READ RULE (closed decision, owner, 2026-11-24, 0104): the same numbers stored outside the money tables follow
  the same rule. Logins do not read these columns from their tables at all (column SELECT lists; every other column of
  the row stays readable, so the stock, order and bill screens work as before):
    product_finish.cost, cost_base, total_cost      read_costs('batch', ids): the owner, view_reports, receive_stock
    reservation_order.price_buy                     read_costs('line', ids):  the owner, view_reports
    reservation.profit, final_profit                read_costs('bill', ids):  the owner, view_reports
  product_prep, whose whole row is a cost, is read only by the owner, view_reports and manage_menu (its read policy).
  A screen reads the rows from the table as usual, then asks read_costs for the costs of the ids it shows; another
  business's ids are simply not in the answer. A column added to those three tables later is added to their SELECT
  list for logins in the same migration (a column grant does not cover new columns). Guard N10 (09_privacy.sql): any
  column named like cost, profit or price_buy that a login can read must be on a table whose read policy needs a money
  permission.
  Why: hiding the invoices alone did not hide the supplier's prices: they were in every batch and every sold line.
  Example: Ali, a dishwasher with no permission, saw no invoice, but read that cola costs Riva 750 a can, the 7,650
  total of two deliveries, and the profit of every bill and every day.
  The Insights reads (0355) count the same costs on the database's side and answer only the owner and advanced_reports
  (ADVANCED REPORTS RULE): insight_waste (the cost of what was thrown away), insight_profit (each item's cost and profit),
  insight_suppliers (each supplier's price for one unit).

MENU MAKES PREPARED RULE (owner's decision, 2026-12-15, 0357): the Menu page adds only products the business makes
(create_product always saves is_prepared = true, with no input for it). A product bought to sell or to cook with is added
only on a supplier's paper (fn_receive_lines: receive_stock_lines, create_invoice_with_stock), together with its first
stock. update_product keeps its p_is_prepared input, and a kind still changes only before the product has stock, a cost
or a sale (PRODUCT_LOCKED).
  Why: the switch on the Menu had one right answer. Example: a burger added with the switch left on "bought" has no stock,
  so the Bill would refuse every burger.

STOCK FROM AN INVOICE RULE (owner's decision, 2026-12-19, 0371, 0372): stock comes in only on a supplier's invoice. No new
batch is made here (product_finish.id_invoice NULL): receive_stock refuses it, and the batch table's guard
(trg_product_finish_not_prepared) refuses the same row written straight into the table, both with BATCH_NEEDS_INVOICE. A
batch is corrected, returned or deleted on its invoice, on the Supplier page; Inventory only takes stock out (damaged,
expired, used) and cancels that. Batches made here before 0371 (no invoice) stay and keep working (sold, taken out,
recounted, costed in the base currency; never returned to a supplier); a sync push and the first copy of a business skip
the guard, so a shop PC's older rows still reach the cloud. Since 0372 the batch has no source column: whether it was
bought is whether it has its invoice (owner, 2026-12-19). Example: product_finish.source 'purchase' only ever came with
id_invoice 5, and 'production' only with none, so the two said the same thing.
  Why: what the business makes is a prepared product, with a kitchen cost and no stock (MENU MAKES PREPARED RULE,
  PRODUCT_IS_PREPARED), so a batch made here could only add stock to a bought product. Example: Inventory's Made batch put
  10 kg "made here" on Basmati rice (product.is_prepared false, product_finish.id_invoice NULL), stock no invoice ever
  bought, at a cost no supplier was paid.

ADVANCED REPORTS RULE (owner's decision, 2026-12-15, 0355): the Insights page (the stock forecast, where to buy each
product, the waste, each item's profit, the busy hours) is read by the owner and by staff with the advanced_reports
permission (access_list id 23), and by nobody else. view_reports alone does not open it. Each of its functions
(insight_forecast, insight_suppliers, insight_waste, insight_profit, insight_busy_hours, and the shopping list
insight_shopping_list, 0356) starts with
fn_staff_login('advanced_reports'), reads only the login's own business, and writes nothing.
  Why its own permission: the page puts every item's profit and every supplier's price on one screen. Example: a
  manager who counts the day's cash (view_reports) should not see which supplier sells Riva cola at 420 a can.

INSIGHT OCCASION RULE (owner's decision, 2026-12-15, 0355): a forecast compares a coming day with the same day of last
year, and a day of an occasion with the same occasion last year, never with the month before. The occasions are kept
in one calendar function, fn_occasions: Ramadan (the whole month), Eid al-Fitr (3 days), Eid al-Adha (4 days),
Christmas (24-26 December), New Year (31 December - 1 January), Nowruz (20-22 March) and Easter (Good Friday - Easter
Monday). The Islamic dates come from the tabular Hijri calendar (a day from the moon seen in a country at most).
  Why: Ramadan and the Eids move about 11 days earlier every year. Example: a café's December next to its November
  would forecast 40 colas a day for Christmas week, when last Christmas week it sold 70.

INSIGHT FORECAST RULE (owner's decision, 2026-12-15, 0355): how fn_stock_forecast counts a product's next 7 and 30
days, for insight_forecast and insight_shopping_list (the full steps are in sql/rpc/fn_stock_forecast.sql):
  1. Use is what was sold or used while cooking (movements 'sold' and 'consumed', their reversals taken off), per day of
     the business's own time zone. Damage, write-offs and returns are waste, never use.
  2. The usual day is the average of the last 28 days without their occasion days. Under 7 days of history: no forecast.
  3. Each coming day is the usual day times a factor from last year (INSIGHT OCCASION RULE), between 0.2 and 5, or 1
     where last year has no history. A year and 28 days of history makes the forecast 'good', less 'rough'.
  4. Batches are used soonest expiry first; what a batch still holds on its expiry day after the forecast use is
     expected to be thrown away, and is not counted as stock when it says what to buy.
  5. It is counted once per page opened, and its work grows in step with the products, never with their square (owner,
     2026-12-23, 0401; counted in rows by sql_test/65_insights.sql). Why: a staff read holds the business lock, so the
     whole shop waits while it counts. Example: with 300 products the old count passed the shop PC's 10 seconds; the owner
     opened Insights at 8 pm, no waiter's order was sent for those 10 seconds, and no forecast came either.
  Why: an owner orders from what will be used, not from what is on the shelf. Example: 150 cans on the shelf, 100 of
  them expiring in 3 days at 10 a day; 70 of those will be thrown away, so the month needs 220 more, not 150.

LOG READ RULE (closed decision, owner, 2026-11-24): the change history (log) is read in full by the owner and by staff
with view_reports; any other active staff member reads only the rows of their own actions (log.id_staff = their login's
id_staff), never another person's rows or the system's (0097).
Why: every Log row repeats the facts of its action (amounts, supplier costs, customer names and debts), so a history open
to everyone undid the FINANCE READ RULE and the DEBT CUSTOMER READ RULE. Example: a dishwasher with no permission saw
nothing in the drawer, expenses or customer list, but read "drawer: 500,000 put in", "expense: 300,000" and "Ahmed
Karim, note: owes for the wedding" in the history. A waiter still sees what they did themselves ("I cancelled that line").

BOOKING READ RULE (closed decision, 2026-11-22): staff read bookings only with the take_orders permission (the one
every booking button needs); the owner always can (0051). Others read no booking.
Why: a booking holds a person's name, phone and note, and at a clinic the note is the reason for the visit. Example: a
dental clinic's cleaner, with a login and no permission, read "Layla Hassan, 0770 123 4567, note: pregnancy, 3 months".

DELIVERY READ RULE (closed decision, 2026-11-22): staff read delivery and takeaway orders (customer_order_tracking) and
app orders still waiting (reservation_order_pending) only with the online_orders permission (the one every online-order
button needs); the owner always can (0052, 0053). Others read none of them.
Why: they hold customers' phones and home addresses, for every delivery ever made. Example: a dishwasher with a login and
no permission read "Noor, 0750 555 1234, Ankawa, street 20, house 14".

DEBT CUSTOMER READ RULE (closed decision, 2026-11-22): staff read the business's customer list (business_customer:
names, phones, debts) only with take_payment (closing a bill on a debt, taking debt payments), manage_customers or
corrections (forgiving a debt, correcting a payment); the owner always can (0055). Others read none of it.
Why: it lists who owes the business money and how to call them. Example: a stock helper with a login only for
deliveries read "Ahmed Karim, 0770 987 6543, owes 350,000".

LOOK-ALIKE NAME RULE (closed decision, 2026-11-22): within one business, an active supplier's email is unique ignoring
capital letters: create_supplier and update_supplier refuse "Sales@Noor.com" when "sales@noor.com" exists (EMAIL_TAKEN);
the email is saved as typed (0057). Staff usernames were already safe: add_staff and update_staff save them in lowercase,
and since 0057 they also compare ignoring capitals, so a row with capitals (from an old copy) can never get a twin. Two
businesses may use the same values. The table itself refuses
look-alikes too (0067): the unique index supplier_email_lower_key (DATABASE IS THE GATE RULE); the functions check first
only so staff get the friendly EMAIL_TAKEN.
Why: Example: Al-Noor is entered once as sales@noor.com and again as Sales@Noor.com; its invoices and debt are split over
two suppliers, so what the business owes it looks smaller than it is.

STAFF STILL ACTIVE RULE (closed decision): on EVERY call, the permission check also reads the
caller's own Staff row (the business and the staff member from the login, never from an input),
FOR SHARE (LOCK BEFORE READ: a removal saved at the same second waits for this action, or this
action waits for it), and refuses with DETAIL code STAFF_INACTIVE, saving nothing, unless:
  - the Staff row has is_active = true and is_deleted = false, and
  - the access_permission row for that section has is_active = true.
The app then logs the staff member out. The same "still active" condition is part of every
SELECT policy for staff and owner logins (a login with id_staff in its JWT), so a removed staff
member can no longer read the business's data either.
  Why every call and not only at login: the login pass stays on the phone after the owner removes
  someone (in cloud mode Supabase renews it by itself, so it never runs out). Checked only at
  login, a removed staff member keeps every permission. Example: the owner removes Karim, a
  cashier, at 18:00; at 23:00, from home, Karim cancels three cash payments and writes off a big
  bill, and the database accepts it all because his permissions are still in the list. With this
  rule his next tap is refused, however long his pass lasts, so no session has to be ended.

STAFF TOKEN RULE (closed decision, 2026-11-23): a POS token (a staff or owner token signed by a login server after
check_staff_password; it carries no email) must carry its issue time (iat) and expiry (exp), and last 12 hours at most
(one shift). The login servers sign it that way (TOKEN SIGNING RULE); the database refuses any other.
  1. update_staff sets staff.login_valid_from = fn_login_time() when a password or username changes (set_owner_pos_login
     included), or the member is suspended or removed. Saving without such a change leaves it alone. fn_login_time is now(),
     except on the shop PC: there the time its program gives (app.login_now), its clock corrected by the cloud's (LOCAL CLOCK
     RULE), the clock its logins carry. Why: dated with a wrong clock, a logout missed the old logins or ended the new ones.
     Example: the PC's clock a day ahead, Omar's new password was refused until the next day; a day behind, the phone with
     his old password kept working. The cloud never takes a time a connection set (0221).
  2. A POS token issued before login_valid_from (compared to the second, since iat is whole seconds; a login_valid_from
     later than fn_login_time counts as that time, 0227), without iat or exp, or lasting more than 12 hours, is refused by fn_staff_login with LOGIN_AGAIN and reads nothing through the
     RLS helpers (fn_staff_token_stale, one function for all three). The app sends that device to the login screen.
     Why the later one counts as now: a shop PC with no internet trusts its own clock; fast, it dated a password change in its
     future, and once the clock was right every new login was older than it. Example: the clock 3 hours fast, Riva changed
     Omar's password at 20:00 (the PC said 23:00), and his new login was refused until 23:00.
     The other way round (0228; owner, 2026-12-05): a POS token issued more than a minute after fn_login_time (signed while the
     clock was fast; never more than an hour ahead) is refused when login_valid_from falls in the hour before its iat, since it
     may predate that change; it only logs in again. Why: it carried a later time than a change made once the clock was right,
     so it outlived it. Example: the clock 40 minutes fast, Omar logged in at 14:00 (the PC said 14:40); the clock was set right
     at 14:10, Riva changed his password at 14:15 because he quit, and his tablet still worked until 14:40.
  3. A reactivated member logs in again: a token from before the suspension stays refused.
  4. The owner's email login (Supabase Auth, it carries the email) is never refused by this rule: changing the owner's
     POS password logs out the POS devices, not the owner's phone.
  5. login_valid_from is synced with the rest of Staff, so a change on the local server also stops the old tokens on
     the cloud copy (view only).
  6. EVERY REQUEST, on the cloud and on the shop PC, checks the person and the business as they are now, never only the
     login's signature (owner, 2026-12-03): active, not removed, the login not out of date, the business not closed. Every
     read and function in the database does (RLS helpers, fn_staff_login, fn_server_login); what the shop PC answers by
     itself (printers, photo links, its version and status, live updates) asks the same helpers first
     (shop-pc/server/src/tablets/staff-now.ts). Example: a waiter switched off at 6 pm could still make the kitchen printer print
     at midnight, because that door looked only at the signature.
  Why: STAFF STILL ACTIVE stops a suspended member, but nothing stopped a login made with a password that was then
  changed, and no lifetime was set. Example: a waiter sees Riva type her POS password and logs in with it on his
  phone; Riva changes it, and before this rule his phone kept working as the owner until his token ran out, which
  could be days. Now his next tap answers "log in again". Side effect: after the owner changes a waiter's password,
  every device that waiter is logged in on logs in again.

Three rules to write at the top of the schema

    MONEY IS A NUMBER RULE (owner, 2026-12-06; 0242, 0243, 0244): every money field is
    numeric(19,3) and holds the amount as people say it: 1.5 USD is 1.5, 15,000 IQD is 15000,
    6,666.667 IQD is 6666.667. A currency has no "decimal places" setting: the owner and staff
    never choose how many digits a currency has, they just type the amount.
      - An amount has at most 3 decimals; a function refuses more with AMOUNT_DECIMALS, before
        anything is saved (fn_check_amount, called first by every function that takes money:
        the table column would otherwise round a 4th decimal quietly). The apps' number pad
        never lets a 4th one in.
      - Arithmetic stays in exact decimals (numeric) and is rounded to 3 decimals, half away from
        zero, only where a value is divided or converted (fn_to_base, fn_from_base, a batch's
        cost of one unit, a percent discount, a returned dish's share of a discount).
      - The subscription fee (subscription_plan.fee, business_subscription.fee) stays bigint in
        cents: Stripe charges in cents, and no person types it.
      Why: each currency carried its decimal places, and every amount was saved in its smallest
      unit; one wrong setting broke every amount of that currency, and the screens, the printer
      and the push texts each had to divide again. Example: IQD saved with 2 decimal places
      showed a 15,000 burger as 150.00, and the owner had to know what "decimal places" means to
      sign up. Now 1.5 = 1,965 at a rate of 1,310 is all anyone types.
      (Replaced 2026-12-06, owner: "Every money field is bigint in the smallest unit of its
      currency (IQD = 0 decimals, USD = 2, …)", with currency.decimal_places 0–4.)

    UNIT COST RULE (owner, 2026-12-15; 0349), the one exception: the cost of ONE unit of stock keeps 6
    decimals (product_finish.cost and cost_base, and reservation_order.price_buy, copied from it), because
    it is never paid, typed or owed: it is only multiplied by a quantity, and that result is rounded to 3
    like every amount. Nobody types it (BATCH TOTAL RULE) and no total is kept in it.
      Why: a product kept in pieces, or a cheap kilo or litre, costs less than 0.001 in a strong currency.
      Example: 10,000 napkins for $5 is $0.0005 a piece; at 3 decimals it was $0.001, so the stock counted
      as $10, and 2,000 tea bags for $1 counted as $2. A batch saved before 0349 keeps its old cost of one
      until its quantity or total is corrected.

    exchange_rate = base units per 1 unit of the other currency.
    Example: USD→IQD at 1310 → exchange_rate = 1310.

    Conversion — an amount in another currency → the base currency:
      amount_in_base_currency = ROUND( amount × exchange_rate , 3 )
      Always computed by fn_to_base (MONEY MATH RULE below), never written out by hand.

    MONEY MATH RULE (closed decision): money is never calculated in floating point.
      Every conversion between currencies uses one of these two functions, the ONLY place
      the conversion math is written:
        fn_to_base(p_amount numeric, p_rate numeric) RETURNS numeric
          = ROUND( p_amount * p_rate, 3 )
          -- an amount in another currency → base currency (rate = base per 1 of that currency)
        fn_from_base(p_amount_base numeric, p_rate numeric) RETURNS numeric
          = ROUND( p_amount_base / p_rate, 3 )
          -- a base amount → another currency, at that currency's rate
      Both work in exact decimals (numeric) and end with ROUND on numeric, which rounds half
      away from zero (ROUNDING RULE). The apps do the same in whole thousandths where they show a
      converted amount before it is saved (shared/services/bills.ts toBase), never in floats.
      Why: a $0.15 payment at 1,310.0333 is exactly 196.504995 IQD; floating point can land on
      either side of a half. And if the triggers rounded one way and the daily reconciliation
      another, the nightly job would "correct" correct totals and raise false alerts.

    ROUNDING RULE: a converted or divided amount is rounded to 3 decimals with
    Postgres ROUND (half away from zero: 65,513.1234 → 65,513.123, 0.0005 → 0.001,
    -0.0005 → -0.001). For reservation_transaction, invoice_transaction, Expenditure and
    add_take_money, a BEFORE INSERT trigger calculates amount_in_base_currency
    itself; the app never sends it. A new non-zero entry whose converted base amount
    (or invoice-currency settlement on invoice_transaction) rounds to 0.000 is refused
    with INVALID_VALUE (0421), and the tables' base_sign_check constraints are symmetric
    so any legacy zero-base row can still be reversed cleanly.

    CENT STEP RULE (owner, 2026-12-06; 0244, 0417, 0430, 0433, 0436): where the database must find the smallest payment
    that covers a share (keep the change as a tip: fn_take_payment; a cap on what a payment in
    another currency may settle), it steps by 0.01 of the paying currency, never by 0.001. In the
    base currency or any 1:1 non-base currency (rate = 1) the cap never applies and keep-the-change,
    fn_refund_money and refund_overpayment keep the exact 3-decimal target (0417, 0430); in another currency the cap applies only when something is left on the bill/debt/invoice itself (> 0, 0417, 0436) and the payment/refund is
    at least 0.01 (0417), so sub-0.01 payments or already-settled/overpaid bills never subtract below 0 into zero or negative credit.
      Why: no one hands over a tenth of a cent. Example: 1,572.5 IQD is left on a 15,000 bill, 1 USD
      = 1,310 IQD, and $5 is handed over with "keep the change": $1.20 is 1,572 (0.5 short), so the
      payment is $1.21 and $3.79 is the tip; the bill is paid exactly 15,000.
      Found in one step (0273, 0418, 0420): fn_take_payment and fn_refund_money compute
      ceil(round(target / rate, 8) * 100) / 100 directly (absorbing 15-decimal rate rounding like 1/3
      without subtracting 0.0005 in base units, which shifted weak-currency amounts on strong-base
      businesses), verify fn_to_base(amount, rate) >= target, and step down by 0.01 when
      fn_to_base(amount, rate) > target and fn_to_base(amount - 0.01, rate) >= target (0420: matches
      fill_base's 3-decimal rounding cap for currencies like CAD or AED without touching weak
      currencies where fn_to_base already equals target).
      Why: walking one cent at a time took 50,000 rounds for a weak currency, subtracting 0.0005
      base units underpaid weak-currency refunds and over-tipped staff (e.g. $10 USD at 1,310 IQD gave
      13,099.35 IQD instead of 13,100 IQD), and unrounded ceiling alone picked 1.64 CAD ($1.197) for
      $1.19 USD at 1.37 CAD when 1.63 CAD already rounded to $1.190, skipping the rounding cap.

WAITING ORDER TIMEOUT RULE (closed decision, 2026-11-22): an app order that staff have not
answered (approved or rejected) 30 minutes after the customer sent it expires: the cloud job
expire_waiting_orders, every minute, sets status 'expired' (0045). The customer's app shows
"The place didn't answer", and the order leaves the staff's waiting list.
  - An order the customer sends again (ORDER SENT AGAIN RULE) counts as sent at that moment: its 30 minutes start again.
  - Only normal app orders (is_gift_wish = false). A gift wish waits until its bill closes or
    the wisher leaves (GIFT WISH RULE).
  - It is a compare-and-set (WHERE status = 'pending'): an approval that locked the row first
    wins and the expiry skips it.
  - Hybrid: the cloud answers before the bill (Approval order, step 2): an order the cloud expired first is never put on a
    bill, and one already approved never expires.
  Why: nobody else ever ends an order staff do not see. Example: Riva's shop loses its
  internet at lunch; customers keep ordering from the app and see "Waiting" for two hours, or
  an order sent at 1:00 at night is approved and cooked the next morning.

ORDER FLOOD RULE (owner, 2026-12-22, 0395): one customer has at most 3 takeaway and delivery orders waiting at one business, and
sends it at most 10 in 30 minutes, whatever became of them; one more is refused with TOO_MANY_ORDERS and nothing is saved.
  - Whole orders count (order_group), never dishes. Orders at a table never count: the customer sits at an open bill, and a
    family may send round after round before the waiter answers. Gift wishes never count.
  - The table holds it (fn_reservation_order_pending_limit), so an order the customer sends again (restore_cancelled_order)
    counts as a new one does. Orders waiting when the rule came stay as they are.
  - Why two limits: a cancelled order no longer waits, so without the second a loop of sending and cancelling still rang every
    phone. 30 minutes is how long an unanswered order waits (WAITING ORDER TIMEOUT RULE), so waiting it out always helps.
  Why: anyone can sign up and order. Example: a script sends takeaway orders in a loop at 8 pm; Riva's Online orders screen fills
  up, every staff phone rings for each, and Sara's real order is lost among them. No money or stock moves, but the evening does.
  Limit, told to the owner: someone with many accounts gets 3 waiting orders with each (30 new Face ID accounts an hour per
  address, PASSKEY SIGN-UP RULE), so it slows a determined person down and does not stop them.

DNS CALL LIMIT RULE (review, 2026-12-22, 0398, 0399): one business's shop PC asks the cloud for its DNS records at most 60 times
within an hour; one more is refused with DNS_LIMIT and nothing is written. The hour begins with the first call and a new one
with the first call after it.
  - server_dns_name counts it (business_sync.dns_calls, dns_calls_since), under the business lock, before the shop-pc-dns cloud
    function writes anything; the table holds the number too (business_sync_dns_calls_check). The PC's two logins (server,
    sync) share the count; a new PC approved for the business inherits it.
  - Why 60: a PC asks at its start, when its address changes (again every 5 minutes while that fails) and twice for each
    certificate try (at most every 15 minutes): about 20 an hour at worst.
  Why: every shop's records are written with one DNS key, which the provider limits (Cloudflare: 1,200 requests in 5 minutes),
  and each call makes two to four requests. Example: one approved PC asks in a loop; the key is refused for everybody, and
  Riva's PC, whose address changed after a power cut, cannot point its name to the new address, so no tablet finds it.
  Limit: someone with many businesses, each with an approved PC, gets 60 an hour with each.

CHECKOUT RULE (closed decision): a customer places an order ONLY through the cloud function
checkout_order(p_id_business, p_lines, p_order_type, p_id_contact, p_id_customer_location),
called through the cloud API (WHO LOGS A FAILED ACTION). p_lines = each product, quantity and
note; p_id_contact and p_id_customer_location only for a delivery. ONE call inserts every line
of the checkout, in ONE transaction, and returns the order_group.
  The function finds itself, never from the app:
    - the customer: auth.uid() (CUSTOMER FROM LOGIN RULE);
    - the bill, for 'on_site': the caller's own open join at this business (join_table,
      is_discharged = false, on a bill that is still open); none → NOT_SEATED, nothing saved.
      For 'takeaway' and 'delivery' the bill stays empty (approval creates it);
    - order_group: gen_random_uuid(), one per call, the same on every line;
    - delivery_phone and delivery_address: copied from the chosen customer_contact and
      customer_location. The address is copied as "country, province, city (its Arabic name), street,
      unit" from the city list (CITY LIST RULE, 0118); an address saved before 0118 as it was typed.
  It refuses, and saves nothing:
    - a closed business (BUSINESS_CLOSED, CLOSED BUSINESS RULE);
    - a phone or address that is not the caller's own (id_customer = auth.uid()): NOT_FOUND,
      the same answer as a number that does not exist (BUSINESS ISOLATION RULE, point 4);
    - a product that is not an active product of this business (is_deleted = false,
      is_active = true) in a menu section that is not removed: PRODUCT_UNAVAILABLE. This is exactly what get_menu
      shows, and the table holds it too (trg_reservation_order_pending_available, 0085), also for gift wishes. Why: a
      phone with an old menu open could order a dish whose section the owner removed a minute ago; the kitchen would
      get an order for a dish no longer served;
    - a dish made here with no kitchen cost (fn_sale_reasons): COST_MISSING. get_menu leaves it out, and the table
      holds it too (trg_reservation_order_pending_available, 0306). Why: approval refuses it, so the customer waited
      for nothing. Example: Lana orders Ayran from an old menu and is told at once;
    - a delivery without a phone and an address (the table's CHECK is the backstop).
  Which order types a business type offers is decided in the app (business-types/<type>.ts);
  the database does not check it.
  Why: every value the phone sends can be faked, and these decide whose bill pays and whose
  data is copied. Example 1: Sara's bill yesterday was 1234; tonight she sends an on-site
  order for bill 1235, table 7's open bill. Taking the bill from the app would put her 3
  shishas on table 7's bill, which the join_token exists to stop (Reservation.join_token).
  Example 2: saved addresses are numbered 1, 2, 3...; a delivery order with address 57,
  which is not Sara's, would copy a stranger's home address into Sara's own order, where she
  can read it. Why order_group is made here: when the phone made it, a changed app could reuse
  another order's group, or one checkout's lines could disagree on type and address, while
  approval puts the whole group on ONE bill with ONE customer and address.
  (Replaced: the notes only named "the cloud checkout function", without its inputs or checks,
  and said the customer app creates order_group.)

SHOWN PRICE RULE (closed decision, 2026-11-23): an app order is billed only at the price its payer was shown.
  1. Every waiting line (reservation_order_pending) keeps price_shown: the product's price when the customer ordered,
     or, for a gift wish, when someone gifted it (the gifter pays). Only the table's own trigger
     trg_reservation_order_pending_price fills it, from product_price, read FOR SHARE; no function and no app sends it,
     and it never changes otherwise. A product with no price cannot be ordered (PRICE_MISSING).
  2. Approval still bills each line at the price at that moment (LINE PRICE RULE). Right after placing a line,
     approve_online_order compares the saved line's price with price_shown; if they differ, the whole order is refused
     with PRICE_CHANGED and nothing is saved. Staff then reject the order (with a reason such as "price changed") and
     the customer orders again at the new price. Nothing changes for staff when the price did not change.
  3. Both modes: approve_online_order_cloud passes each row's price_shown; in hybrid the local server passes it with the
     other values it read from the cloud ("Approval order", step 0), and the local price, the source of truth, is what
     it is compared with. A line sent without price_shown is refused (INVALID_VALUE).
  Why: before, the price was taken only at approval, and nothing showed what the customer had agreed to. Example: at
  19:00 Sara sees shawarma at 5,000 and orders two; at 19:10 the owner raises it to 6,000; at 19:12 the waiter approves
  and her bill says 12,000. She complains at the table and nobody can check. Now the approval is refused at 19:12, and
  Sara orders again at 6,000 or not at all.



On approve: real rows are INSERTED into reservation_order by approve_online_order.

Approval order (Mode A):
  0. FETCH: the waiter's tablet sends only "approve order G, reject lines Y with this
     reason" to the local server. The local server reads every row of order_group G
     from the cloud, keeps those still status = 'pending' of this business (for a
     gift wish also with a gifter, and it passes the
     gifter's bill and the wisher's bill as GIFT WISH RULE step 4 says),
     and passes their values (product, quantity, note, price_shown (SHOWN PRICE RULE), order_type,
     id_customer, id_reservation, delivery_phone, delivery_address and each line's
     pending id) to approve_online_order as inputs. If no line is pending any more
     (the customer cancelled it, or another waiter already handled it), or a line
     refused is not, nothing is added and the waiter sees why.
     A line still waiting is answered on its own, whatever happened to the rest of its
     order (0223); a takeaway or delivery one then joins the bill its order's accepted
     lines are on (passed as id_reservation), never a second order in the customer's app,
     but only while that bill is open (0225): once paid and closed it takes no line, so
     the dish gets a bill of its own. Example: Sara paid for her grill and the bill
     closed; her salad, still waiting, failed "bill closed" on every Accept and then expired.
     And only while that order is still 'preparing' (0226, held by approve_online_order on
     both servers): 'done' or 'shipping', the food is at the counter or on the road and its
     step never goes back, so the dish gets a bill of its own, a second order in the app.
     Example: Sara's burger left with the driver, the bill open until he brings the cash;
     her fries, accepted late, were billed on it, she paid for them and they never came.
     Why: one line answered must never trap the rest. Example: the shop PC put Sara's
     grill on the bill and told the cloud, then restarted before it told the salad;
     before 0223 no tablet could accept or refuse the salad, and it expired 30 minutes later.
     Why: the pending rows exist only on the cloud, and approve_online_order runs in
     the local database, which cannot read the cloud. The server is connected to
     both, so it reads from the cloud and hands the values over. The tablet never
     sends the values itself, so nobody can change the customer, dish or address
     on the tablet. Why the database does not connect to the cloud itself: it would
     wait on the internet while holding the business lock (every other cashier
     would wait too), and it would need the cloud password inside the local
     database (SYNC CREDENTIAL RULE).
     In Mode B, approve_online_order_cloud does steps 0, 1 and 2 in one transaction on the
     cloud (approve_online_order, WHO MAY CALL IT), so step 2 can never be lost there.
  The cloud is the source of truth for an app order, so it answers before the bill (owner, 2026-12-07): a dish goes on a bill
  here only once the cloud said it is approved, and an approved order never changes on the cloud. So the shop PC never takes a
  dish off a bill because of the cloud.
  Why: with the bill first, the bill and the cloud could disagree, and the bill was made to follow the cloud. Example: at 20:05
  Riva accepted Sara's burger at table 4 as the internet dropped; it printed, was cooked and served; the cloud never heard it
  and expired the order at 20:30; at 20:40 the internet came back and the shop PC took the burger off the bill as wasted:
  7,000 IQD lost, and Sara's phone said "The place didn't answer". (Replaced 2026-12-07: "LOCAL first, CLOUD second", with
  "Cloud first would be worse: if the local step then failed, the customer would see 'approved' but nothing would reach the
  bill". Step 1 below answers that: every check of the bill runs before the cloud is asked.)
  1. TRY here: approve_online_order runs on the shop PC's database with the values of step 0 and is undone at once. Every
     check of the bill answers (not enough stock, the price shown changed, the table's bill closed, a dish no longer sold)
     before the customer is told anything, and nothing is saved, printed or synced. Refused: the waiter sees why, and the
     cloud is not touched.
     While steps 1–3 run on the shop PC, an in-process per-product lock (orders.ts `withProducts`, acquired in ascending
     product-id order so multi-item calls cannot deadlock) serializes those product ids with local table sales (`send_order`),
     price/menu edits (`set_product_price`, `update_product`), and concurrent online approvals on the same product(s), so
     another tablet cannot grab the last unit or change the price during step 2's cloud call; unrelated products never wait.
     Why: otherwise a dish the shop cannot sell would show "approved" on the customer's phone, then nothing would come.
  2. CLOUD: set the ticked rows to status='approved' and the unticked rows to 'rejected' with the reason, each ONLY IF it is
     still waiting:
       UPDATE ... SET status = 'approved', ... WHERE id = X AND status = 'pending';
     No answer (the internet is gone): nothing goes on a bill and nothing prints; the waiter sees CLOUD_UNREACHABLE and the
     order keeps waiting on the cloud (and expires after 30 minutes if the internet stays away, WAITING ORDER TIMEOUT RULE:
     then "The place didn't answer" is true). A row the customer cancelled (or that expired) between step 0 and now stays as
     it is and never reaches the bill; the waiter sees CUSTOMER_CANCELLED, also when only part of the order was cancelled
     (the rest goes on the bill), or ORDER_EXPIRED when it ran out of time instead (each cause its own words, CLEAR ERRORS).
     Why: without the condition, a dish the customer cancelled a second earlier would be cooked and billed.
     The local server does this step with set_pending_order_status, which refuses a business that
     is not hybrid (SYNC_NOT_HYBRID, 0078) and refuses 'approved' items while a mode switch is in progress
     (business_sync.switch_requested_to IS NOT NULL → SYNC_LOCKDOWN, 0443; rejecting and expiring stay allowed because
     they never write to the shop PC's database). Why: in Mode B approve_online_order_cloud sets the status
     in the same transaction as the bill lines; without the refusal, the printer PC's login of a
     cloud-mode business could mark an order approved that is on no bill, and during a move back to the cloud a waiter
     approving an order right as the shop PC locks could leave it approved on the cloud with no bill or kitchen ticket.
     Example: Sara's 2 burgers show "approved", no ticket prints, nobody is charged, and staff can no longer approve them.
  3. BILL here: approve_online_order puts only the dishes the cloud approved on one bill, each with
     id_reservation_order_pending = its pending row's id; their ticket prints. A retry adds nothing twice (ONE LINE PER APP
     DISH; approve_online_order step 1).
  BETWEEN 2 AND 3 the cloud's reply can be lost, or the power cut: the cloud says approved and the bill has nothing. Nothing
  about it is remembered outside the two databases (owner, 2026-12-09; replaced: a file, app-order-accepting.json, kept across
  a restart): the check below finds it by comparing them.
  4. CHECK AFTER RECONNECT (APPROVAL CHECK): right after every reconnect to the cloud, every 5 minutes, and first thing when
     a waiter taps Accept on that order, the shop PC reads from the cloud this business's dishes 'approved' in the last 12
     hours (approved_at) and from its own database their lines (list_app_order_lines, cancelled ones too, 0266):
       - a dish with no line here at all → step 3 now, as the staff member who approved it (id_staff_approved); the ticket
         prints then. Example: Sara's burger is accepted, the power goes off before it is on the bill; when the PC is back
         and reaches the cloud, the burger goes on table 4's bill and prints;
       - a dish with a line, even one staff cancelled → nothing (ONE LINE PER APP DISH);
       - the bill refuses them (the table paid and closed in the second between, the last one was sold after a lost reply):
         the Online orders page shows "Approved in the app, but it could not go on the bill" for each dish
         (GET /orders/v1/conflicts, staff with online_orders), with Open bill for a table's bill; staff add it by hand or call
         the customer. Once permanently refused (closed bill, sold out, price changed — never temporary SYNC_LOCKDOWN or
         transient Postgres timeouts/deadlocks), it stays shown for 12 hours and is NOT retried while stuck, so returning stock
         never silently resurrects an already-handled order onto a ghost bill (replaced: "tried again at each check").
     Before the move back to the cloud locks the shop (SYNC BARRIER), the check runs and the lock waits while a dish the
     cloud approved may still go on a bill here, the cloud could not be read, or a newly-seen approved dish hits
     SYNC_LOCKDOWN on a locked PC (sync.ts, appOrdersWaiting; 0443: SYNC_LOCKDOWN is never treated as a permanent dish
     conflict, while dishes already permanently refused while unlocked stay in stuck and do not hold the move). Why: locked,
     the bill could no longer take it.
     Example: a reply lost at 21:00, the owner moves back to the cloud at 21:01: Sara's phone says approved and no kitchen
     ever gets it.
  The cloud's own repairs for "a line on a bill whose order still waits" (BILL CLOSED, ORDERS WAITING's "already on the
  bill", the LEAVING RULE's exception, switch_step's last APPROVAL CHECK at the move back) find nothing since 2026-12-07; they
  are kept as harmless defensive guards (remove_app_line_after_cancel and list_removed_app_order_lines were dropped in 0441).
ORDER SENT AGAIN RULE (0218, 0219): a cancelled line is on no bill now: wherever the cloud asks "is it on a bill" (a bill
  closing, a customer leaving, an account deleted, the move back to the cloud) a cancelled line does not count. The customer's
  app shows the newest line of an order. A customer may send their own cancelled order back to waiting (restore_cancelled_order).
ONE LINE PER APP DISH (0265, owner 2026-12-09): an app dish goes on a bill once. A line made for it, even one staff cancelled
  since, means it was placed: approving it again (the APPROVAL CHECK, a retry) adds nothing (fn_place_order_line,
  approve_online_order). Why: the APPROVAL CHECK puts a dish the cloud approved on the bill when it finds no line for it; a
  cancelled line counted as none, so a dish staff took off came back. Example: staff take Sara's burger off table 4's bill; at
  the next check it was on the bill again, printed, and the kitchen cooked it. It holds since 2026-12-07: a dish goes on a bill
  only once the cloud approved it, and an approved dish can no longer be cancelled by the customer nor sent again, so a waiting
  order is on no bill and gets its first line when staff accept it. (Replaced: 0218 put an order whose line was taken off on a
  bill again when staff accepted it again; that only happened with lines made before 2026-12-07.) The table's own rule
  (reservation_order_pending_key) still counts only lines not cancelled, because lines made before 2026-12-07 may hold a
  cancelled line and a live one for the same dish; the functions hold this rule.
  SENT AGAIN IS SENT NOW (0245): sending it again sets the order's created_at to that moment, in the table's guard
  (fn_reservation_order_pending_guard, whatever the writer gave), so it waits a fresh 30 minutes (WAITING ORDER TIMEOUT RULE)
  and the staff app counts its minutes from then. Why: the expiry counts from created_at. Example: Sara orders at 20:00,
  cancels at 20:25 and sends it again at 20:35; with the first time kept, it expired at 20:36 before any waiter saw it.
  A dish STAFF took off the bill before the cloud heard of its approval also waits again; staff refuse it there. (Since
  2026-12-07 the cloud hears of an approval before the bill, so both cases come only from lines made before: Approval order.)
On reject: the unticked rows are set 'rejected' on the cloud in step 2, with the ticked ones, each only if still waiting;
  nothing is inserted into reservation_order, and the pending row stays as history with status 'rejected'. No internet: the
  refusal waits too (CLOUD_UNREACHABLE), so a refused dish never stays "waiting" on the customer's phone while the shop thinks
  it answered. (Replaced 2026-12-07: a refused dish already on a bill here was refused with ALREADY_ON_BILL, and refusals
  waited in app-order-refusals.json; with the cloud first, a waiting dish is never on a bill.)
How the shop PC does it (built 2026-11-30, shop-pc/server/src/cloud/orders.ts). The tablet calls exactly what it calls in
  Mode B, approve_online_order_cloud(p_order_group, p_rejected), so the staff app has one code path; the shop PC answers
  it itself and never passes it to the cloud:
  - Step 0 reads the rows from the cloud with the PC's device token (reservation_order_pending_server_read); the
    tablet's login must hold online_orders on the local database (fn_rls_staff_business_with, as the cloud's staff
    policy), and its business must be the device token's. A body with any other input is refused.
  - Which dishes are already on a bill here (the APPROVAL CHECK, the bill an order's accepted dishes are on) comes from
    list_app_order_lines (0158, 0266), the PC program's own function, which returns cancelled lines too (marked
    `is_deleted`) so a cancelled dish is never added a second time (ONE LINE PER APP DISH, 0265).
  - BILL_CLOSED from step 1 for an order whose own bill (the table's, or a wish's wisher's) is closed here: the PC sets it
    'expired' at once (GIFT WISH RULE step 4). A closed gifter's bill is left to the cloud, which reopens the wish when
    that bill arrives by sync (GIFT WISH RULE step 5).
  - One answer per order at a time on the PC (two tablets, a "Try again", the APPROVAL CHECK).
  - The Online orders page's reads (the waiting rows, the customers' nicknames) are passed on to the cloud for the PC's
    business only, with the staff policies' own limits: no online_orders → no rows; a wish nobody gifted stays hidden;
    only the dish, the bill and its table may be joined.

GIFT WISH RULE (closed decision, restaurant business type only):
  Idea: a customer seated in the restaurant wishes for one menu item. Every customer in the
  same restaurant sees the wish. If someone at another table gifts it, the item is added to
  the gifter's bill and served to the wisher for free. It gives strangers a reason to talk.
  A wish is a reservation_order_pending row with is_gift_wish = true, so it uses the same
  approval path as every online order (no separate table: it would copy this one).

  Who counts as "in the restaurant": a customer with an open join (join_table.is_discharged
  = false) on an open bill of this business.

  1. MAKE A WISH — cloud function create_gift_wish(p_id_business, p_id_product), called
     through the cloud API (customer writes always go through it). It refuses unless:
       - the business type is 'restaurant';
       - the caller (auth.uid()) has a Customer.nickname;
       - the caller has an open join here (that bill becomes id_reservation);
       - the product is an active product of this business;
       - the caller has no other open wish here (UNIQUE above);
       - the caller has NOT received a gift here this calendar month: no row with
         is_gift_wish = true, id_customer = caller, this id_business, status = 'approved'
         and approved_at in the current month of the business's time zone (Business.timezone).
         Only gifted wishes count; a wish that expired or was rejected does not.
     It inserts: is_gift_wish = true, order_type 'on_site', quantity 1, id_customer =
     auth.uid(), id_reservation = the caller's joined bill, status 'pending', and a new
     order_group (gen_random_uuid(); a wish is a checkout of its own).
     A wish does not expire with time; it stays open until the wisher's bill closes.
     The wisher can cancel it (cancel_pending_order) only while nobody has gifted it yet.

  2. SEE WISHES — cloud function list_gift_wishes(p_id_business). Only for a caller with an
     open join here. Returns ONLY: wish id, the wisher's nickname, the product, the wisher's
     table, for open wishes (status 'pending', no gifter yet), not the caller's own
     table. Customers never read reservation_order_pending rows of others directly.
     Why: the row holds other customers' ids; only the nickname, item and table are shown,
     so customers stay anonymous.

  3. GIFT IT — cloud function gift_wish(p_id_business, p_id_wish), through the cloud API.
     The caller must have an open join here on a different bill than the wish. In ONE
     statement:
       UPDATE reservation_order_pending
          SET id_reservation_gifter = <caller's joined bill>, id_customer_gifter = auth.uid()
        WHERE id_business = p_id_business AND id = p_id_wish
          AND is_gift_wish = true AND status = 'pending' AND id_customer_gifter IS NULL;
     0 rows changed → 'someone was faster, or this wish is no longer open'.
     Why one conditional UPDATE: if two customers tap at the same moment, only one can win.

  4. STAFF APPROVE — staff see a wish ONLY once it has a gifter (is_gift_wish = false OR
     id_customer_gifter IS NOT NULL). Approval is the normal Approval order (fetch, then
     approve_online_order, a one-line order), with: the line billed to id_reservation_gifter, id_customer = the
     gifter, and reservation_order.id_reservation_gift_receiver = id_reservation (the
     wisher's bill). The kitchen ticket prints where to deliver it (SPLIT-PRINTING RULE).
     The wisher sees "<gifter's table> gifted you <item>" in the app ("Someone" when the giver's bill has no table).
     From the moment it is gifted, before approval, the wisher sees it is gifted and from which table, and is no longer
     offered Cancel (list_my_orders: gifted, gifter_table, 0152; cancel_pending_order refuses it, WISH_ALREADY_GIFTED).
       Why: the wisher still saw "You wish for…" with Cancel, which was then refused. Example: Yahoo's Cola can, gifted
       by Julian, showed nothing for Yahoo until staff approved it.
     Reject → status 'rejected'; it does not count toward the month.
     If the wisher's bill is already closed, approval is refused (fn_place_order_line,
     BILL_CLOSED) and the server sets the wish to 'expired' at once. The same for a normal
     app order on a table's bill that is already closed (BILL CLOSED, ORDERS WAITING).
     Why: in hybrid mode the bill closes on the local server and the cloud learns it through
     sync, seconds later or much later when the internet is slow, so the wish can still look
     open there. Example: Sara (table 5) wishes for a cake, Omar (table 9) gifts it, Sara pays
     and leaves; a waiter approves a minute later, the cake goes on Omar's bill and is served
     to an empty table. The local server already knows table 5 is closed, so it refuses.

  5. WHEN THE WISHER LEAVES: fn_discharge_join_row (LEAVING RULE) expires the wisher's open
     wish (no gifter yet) as soon as they leave, even if their table stays.
     Why: a dessert wished for by someone who has gone must not be gifted and served.
     WHEN THE GIFTER LEAVES (0103): their gifts not approved yet go back to open (gifter
     cleared), as when the gifter's bill closes below, so the table they left does not pay.
     WHEN THE GIFTER DELETES THEIR ACCOUNT (0108): the same. A gift already on a bill (approved
     on the shop PC, the cloud not told yet) keeps its gifter in both cases.
     Why: cleared, the wish looks open again while the gifter's table already pays for it.
     Example: Omar's gift is on table 6's bill; before sync, Omar deletes his account; Ali
     gifts the same dessert, approval adds nothing, and the cloud says Ali gave it.
     WHEN A BILL CLOSES (in the same cloud step that discharges its join_table rows,
     fn_discharge_join_tables, in both modes, JOIN TABLE OWNERSHIP RULE):
       - open wishes on that bill (id_reservation = the closed bill, status 'pending', no
         gifter) → status 'expired';
       - wishes this bill had gifted but staff had not approved yet (id_reservation_gifter =
         the closed bill, status 'pending') → back to open: id_reservation_gifter and
         id_customer_gifter set to NULL, so someone else can gift it.
         Why: approving it would fail (the gifter's bill is closed), and the wish would be
         stuck forever.
         Except one already on this bill (approved on the shop PC, the cloud not told yet): it
         keeps its gifter, and the "already on the bill" step below marks it 'approved' (0110).
       - a wish with a gifter whose WISHER's bill closed first → status 'expired' and the
         gifter fields cleared: there is nobody left to serve it to.
         Except one already on the gifter's bill: it stays 'pending' with its gifter, and is
         marked 'approved' when the gifter's bill closes (0110).
         Why: the gifter's table pays for it either way. Example: Omar at table 6 gifts Sara's
         dessert and a waiter approves it on the shop PC. If table 6 closes first, the gift
         showed 'approved' with nobody as its gifter; if Sara's table closes first, it showed
         'expired' while table 6 still paid 15,000 for it.
         (Replaced, 0110: both steps cleared the gifter even of a gift already on a bill.)
       BILL CLOSED, ORDERS WAITING (closed decision), in the same step, for normal app orders
       (is_gift_wish = false) with id_reservation = the closed bill and status 'pending':
       - already on the bill (a reservation_order row of this business, not cancelled (0219), has
         id_reservation_order_pending = it): the local server approved it but step 2 of the
         approval never reached the cloud → status 'approved', id_staff_approved = that
         line's id_staff (the staff member who approved it, fn_place_order_line), approved_at = that line's created_at (the same result as the
         APPROVAL CHECK, which only looks at open bills; since 2026-12-07 a dish is on a bill only once the cloud approved
         it, so this finds nothing: Approval order);
       - not on the bill → status 'expired'. The customer's app shows "Not served: the
         table's bill was closed first", and it leaves the staff's waiting list.
       And the other way round, for every app order whose line is on the closed bill
       (reservation_order of this bill, not cancelled, with id_reservation_order_pending set; a delivery or
       takeaway order's pending row has no id_reservation, because its bill is created at
       approval): still 'pending' → status 'approved', the same way as "already on the bill"
       above.
       Why: otherwise a delivery approved while the internet dropped, then delivered and
       closed before it came back, was missed by both repairs (the APPROVAL CHECK skips closed
       bills, and the step above looks only at rows that point to the bill). Example: Sara's
       pizza is approved at 20:00 as the internet drops, delivered and closed at 20:40
       offline; at 21:00 her app still said "Waiting" and the order stayed in the staff's
       waiting list until a waiter tapped Approve again.
       Each is the conditional UPDATE ... WHERE id = X AND status = 'pending', so a waiter
       acting at the same second never sees it change twice.
       Why: nothing else ever moves these rows. Example: at 22:10 Ali at table 5 orders a tea
       from the app (status 'pending', id_reservation = table 5's bill); at 22:11 the cashier
       closes the bill. The tea stayed 'pending' for good: approving it fails (BILL_CLOSED),
       it sat in the staff's list, and Ali's app said "Waiting" after he went home. Why the
       "already on the bill" case: in hybrid mode the approval's line reaches the cloud
       through sync before the closed bill does (sync order), so the cloud can tell an order
       that was served from one that never was; expiring a served one would make the
       customer's app say "Not served" for a tea they drank.



JOIN TABLE OWNERSHIP RULE (closed decision, do not re-open as an issue): join_table rows are CREATED ONLY BY THE CLOUD (customers join a table through cloud functions). The local server may READ the join_table rows of its own business from the cloud, read only and never copied (its sync account has a SELECT policy on them); for a debt it reads the bill's debt requests through read_bill_debts (DEBT CONFIRMED FIRST RULE). The local server NEVER creates, inserts or pushes join_table rows, and join_table NEVER enters sync_queue. The table exists only on the cloud (CLOUD ONLY, WHERE EACH TABLE EXISTS). The only change made on join_table because of the local server is DISCHARGING: when a reservation is closed, its join_table rows are set is_discharged = true. Ids of join_table rows are allocated by the cloud only.
BILL CLOSED CLEANUP RULE (closed decision): staff close a bill with close_bill, the same function on both servers; there is no second close function. The cleanup of the bill's cloud-only rows is the cloud's own trigger:
  trg_reservation_discharge_joins (AFTER INSERT OR UPDATE ON Reservation, FOR EACH ROW; CLOUD ONLY, because it writes CLOUD ONLY tables)
    IF NEW.is_discharged = true AND (TG_OP = 'INSERT' OR OLD.is_discharged = false) THEN
      PERFORM fn_discharge_join_tables(NEW.id_business, NEW.id);
    END IF;
  fn_discharge_join_tables(id_business, id_reservation) (cloud only, internal, never granted to any login) calls fn_discharge_join_row for each open join_table row of that bill (LEAVING RULE: ends the join, deletes that customer's chats, expires their open wish), reopens the wishes this bill had gifted but staff had not approved, and settles the app orders still waiting on it (GIFT WISH RULE step 5, BILL CLOSED, ORDERS WAITING). It is repeatable without harm.
  The trigger fires in both modes, inside the same transaction that saves the closed bill on the cloud:
    - Mode B: close_bill closes the bill on the cloud, so the trigger runs at once.
    - Mode A: the closed bill reaches the cloud through apply_sync_batch. Sync pushes run with triggers off, so this one trigger is created ENABLE ALWAYS (it also runs during a push), and under the app.sync_push fallback it is one of the triggers that never skip (SYNC PUSH SESSION RULE). INSERT is covered because a bill opened and closed while the internet was down first reaches the cloud already closed.
  Why: the tables it cleans exist only on the cloud, so close_bill cannot clean them on either server. Before, Mode B had a second function, close_bill_cloud (close_bill plus the cleanup), and plain close_bill skipped the cleanup when the app called it: Sara's gift wish stayed open forever, so she could never make another wish at that restaurant, her waiting tea showed "Waiting", and her chats were never deleted. In Mode A the sync worker called the cleanup after the push, and a crash between the two lost it. With the trigger the closed bill and its cleanup are saved together, or not at all.
  (Replaced: close_bill_cloud in Mode B, and the sync worker's own call of fn_discharge_join_tables in Mode A.)

JOIN CODE RULE (closed decision, 2026-11-22, do not re-open as an issue): a bill's join code (Reservation.join_token)
stays the same for the bill's whole life, and anyone who has it may join while the bill is open, even if they are not at
the table. This is a feature: guests invite their friends by sharing the code, without asking the waiter. Keeping the code
safe is the guests' own responsibility; there is no "new code" button and none is needed. What protects the bill: the code
is random and cannot be guessed; a closed bill's code never works again (join_reservation needs an open bill); a new bill
gets a new code; and an app order on the table's bill still waits for staff approval.
Example: Sara at table 7 sends the code to her brother, who is on his way; he joins from the car and orders his drink
before he arrives.

LEAVING RULE (closed decision): ONLY the customer ends their own join. Staff can never remove a
customer from a table.
  fn_discharge_join_row(p_id_business, p_id_join_table) — cloud, the ONE place that ends a join.
  In one transaction it:
    1. sets is_discharged = true, discharged_at = now();
    2. deletes every chat this customer is in at this business (p_id_business), for both
       people (CUSTOMER CHAT RULE step 6): first the chats' messages, then the chats. Why
       the messages first: during a sync push the foreign key's ON DELETE CASCADE does not
       run (triggers are off), so deleting only the chat would leave its messages behind. Why only here: a customer only has chats where
       they are seated, and a request for one business never touches another one's rows
       (BUSINESS ISOLATION RULE);
    3. expires this customer's open gift wish on that bill if nobody has gifted it yet
       (GIFT WISH RULE step 5);
    4. expires this customer's app orders still waiting on that bill (0098), except one already
       on the bill (approved on the shop PC, the cloud not told yet): that one stays pending, so
       closing the bill still marks it approved (BILL CLOSED, ORDERS WAITING), or the APPROVAL
       CHECK finds it. Why: someone who left does not order for the table. Example: Sara ordered
       3 dishes (45,000) at table 5, tapped Leave table and went home; a waiter approved them and
       her friends at table 5 paid for food nobody there ordered;
    5. gives back the wishes this customer gifted from that bill that staff have not approved yet
       (0103): gifter cleared, open again for someone else, exactly as when the gifter's bill
       closes (GIFT WISH RULE step 5); one already on the bill is left as it is. Why: the table
       the gifter left must not pay for it. Example: Omar at table 6 gifted Sara's dessert
       (15,000), tapped Leave table and went home; a waiter approved it and Omar's friends paid.
  Why one function: every way of leaving must do exactly the same cleanup; separate copies
  would drift apart.
  A join ends only in these ways, all through fn_discharge_join_row:
    - the customer taps "Leave table": cloud function leave_table(p_id_business), for the
      caller's own open join only (id_customer = auth.uid());
    - the customer joins another bill, here or in another restaurant (join_reservation step 3);
    - the bill closes: fn_discharge_join_tables (both modes, JOIN TABLE OWNERSHIP RULE) calls it for
      every open join of that bill.
  Why only the customer: it is their presence and their chats; the owner decided staff do
  not remove customers. A customer who walks out without tapping "Leave table" stays joined
  until the bill closes, or until they tap it later from anywhere, or join another table.

ONE PLACE RULE (closed decision, owner, 2026-11-24, 0105): a customer has at most one open join anywhere, at any
business. join_reservation takes the business lock, then the customer's own row FOR UPDATE, then the bill, so two
scans by one account at the same moment run one after the other and the second ends the first's join (LEAVING RULE).
The table holds it too: UNIQUE (id_customer) WHERE NOT is_discharged on join_table (DATABASE IS THE GATE RULE).
Why: the old rule was per business, and join_reservation only ended the joins it could already see. Example: Sara
scans Riva's table 5 on her phone and Adam's table 2 on her tablet in the same second; both joins stayed open and she
could order at both.
  Hybrid: join_table is cloud only, so "Leave table" needs internet on the customer's phone,
  like joining does.

PUSH RULE (closed decision, owner, 2026-11-25; built 2026-11-28, 0150): every push of CLAUDE.md section 8 is sent from the
cloud, in both modes, through one queue.
  1. push_outbox (cloud only): one row per notification waiting to be sent (who gets it, which event, which row).
  2. Cloud triggers fill it, one per event of section 8 (a new online order, an order done or cancelled, a debt asked
     before it exists (debt_request, DEBT CONFIRMED FIRST RULE, 0236), a debt question, a debt denied), and the nightly job
     adds the subscription reminders. A debt question saved already confirmed (made from a confirmed request) sends none. The order_status trigger also runs for sync
     pushes, like the debt question trigger (DEBT CONFIRMATION RULE): it writes only push_outbox, a cloud-only table, so
     the pushed rows are still saved exactly as sent and sync never stops.
  3. Each event makes one row at most (UNIQUE on the event and its row), so a retried sync push or a second nightly run
     never sends twice.
  4. A status change that reaches the cloud more than 30 minutes after it happened makes no push. The customer still
     sees it in the app. For a step that came by sync, "after it happened" is measured on the shop PC's own clock: each batch
     carries that clock (sent_at), and the trigger moves the step's time by how far it is from the cloud's (0335,
     app.sync_clock_skew, for that batch only). Why: a PC 40 minutes behind made every "Done" look late, so nobody was told.
  5. One cloud Edge Function (cloud/functions/push-sender) sends the waiting rows. push_batch takes up to 100 (the
     sender asks for 5 at a time) and marks them claimed in the same statement (FOR UPDATE SKIP LOCKED), so two runs never take the same one (a run that died is
     taken over after 2 minutes); push_done marks each one sent with a compare-and-set (UPDATE … WHERE sent_at IS NULL)
     and forgets the devices the push service answered "gone" for. A device the push service answered "try later" for
     (busy, or no answer in 10 seconds) is tried again, however the row's other devices answered (0402): the row is not
     marked sent, push_later notes on it the devices that need no second try (push_outbox.sent_to: they have it, or were
     refused or are gone), and push_batch brings the row again 2 minutes later with the other devices only, so no device
     gets the same notification twice. Why: the row waited only when every device answered "later"; with one device sent
     it was marked sent. Example: Sara has the app on her phone and her tablet; "Your order is ready" reaches the tablet
     at home, the push service is busy for the phone in her pocket, and the phone never rang.
     A device that gave no answer in 10 seconds may have the notification already, so it is tried once more only (0404):
     push_batch says whether the row was taken before (again), and a device with no answer on such a row counts as
     done, with PUSH_NO_ANSWER in system_error_log (never its address). A push service that says "busy", or that could not be
     reached at all, surely delivered nothing, so that device is tried again as before. Both tries carry the same tag, so the
     second takes the first one's place on the screen with no new sound (both apps' public/sw.js). Why: Sara's phone got
     "Your order is ready", its push service answered after 12 seconds, and it rang for the same order every 2 minutes for a day.
     The sender takes 5 notifications at a time (2026-12-23): worked one after another, up to 10 seconds each, they are done in
     50 seconds, well before their claims end. Why: it took 50; with a slow push service the claims of the last ones ended
     first, a second run took them too, and those phones rang twice.
     A notification never tried is taken before one waiting for another try (0403). Why: the waiting ones come again
     every 2 minutes and a device that does not answer costs 10 seconds; taken oldest first, they went ahead of every
     new notification of every business. Example: Firefox's push service is down for an hour; Riva's 30 waiting orders
     were tried again and again, and Adam Grill's new order rang minutes late. push_later takes as many devices as the
     row has (0403; 0402 refused more than 500, so nothing was noted and all of them rang again every 2 minutes), and a
     row the sender cannot settle never stops the others.
     A device the push service refused (400, 401, 403,
     413: a wrong key, a bad request) is not tried again but never counted as sent: the sender writes PUSH_REFUSED to
     system_error_log (the HTTP codes and the event, never the device address), and keeps the device. Why: a refusal
     counted as sent was lost with no trace; example: a phone that turned push on with an old VAPID key got nothing,
     and nobody could tell. A row older than a day is not sent any more. Rows
     sent more than 7 days ago are hard-deleted by the hourly job (SOFT-DELETE RULE). None of the three functions is granted
     to any login; the sender uses the cloud's own database connection.
  6. Who gets it: the customer's own devices; or the owner's; or, for staff events, the owner's and the active staff's
     devices of those who handle the event: online_orders for a new online order and an order done; take_payment,
     manage_customers or corrections for a denied debt (DEBT CONFIRMATION RULE point 5). Each device gets the text in
     its own language. The reminders before the paid time ends go to the owner only.
  7. Waking the sender: pg_cron runs wake_push_sender every 10 seconds; when a row waits it calls the sender through
     pg_net, with the sender's address and key read from the project's Vault ('push_sender_url', 'push_sender_key', set
     once per Supabase project in its dashboard, never in the repo). Without them nothing is sent and nothing fails.
     Why the scheduler and not a trigger: no order, status or sync push ever waits on the internet, and a failed run is
     simply tried again.
  8. A hybrid shop's tablets (0184, built 2026-12-01): a tablet on the shop PC's address is logged in with the PC's own
     login, which the cloud does not know. Its "Notifications on this device" asks the PC exactly what it asks the cloud
     (save_push_subscription / remove_push_subscription); the PC checks the login on its own database (an active staff
     member of its business, a login not out of date) and passes it on for that staff member with its device token
     (save_push_subscription_server / remove_push_subscription_server: the business's active shop PC only, a hybrid
     business only, a real and active staff member of it). The cloud then sends that tablet the business's notifications
     like any staff device. No internet at the shop: the switch says the cloud cannot be reached, and works again later.
     Example: Riva's kitchen tablet turns notifications on; at 21:00 an app order arrives while its screen is off, and
     it rings.
  9. Where a notification may go (2026-12-22, 0394): only to an address of a real push service, over https: Google, Mozilla,
     Apple or Windows (fn_push_address_ok, the one list). The three functions that save a device refuse any other
     (PUSH_UNSUPPORTED: "This browser cannot get notifications"), and so do the three tables (<table>_address_check). A
     customer or staff member keeps at most 10 devices; one more takes the place of their oldest (fn_push_keep_ten_devices).
     The sender gives each address 10 seconds to answer, then tries it later. Why: the cloud sends to the address itself, and
     any address was accepted, in any number. Example: Omar saves 5,000 addresses of a site he wants to harm, then orders a
     takeaway; the cloud knocks on that site 5,000 times at once and waits, and Riva's "new order" of the same moment waits
     behind it. A browser with a push service not on the list gets no push, only the live screen; it is added in that one
     function.
  10. Fasolya's Android app (owner, 2026-12-22) gets no push: it stays connected to the shop PC and rings by itself for the two staff events of
     point 6 about app orders, read as the person signed in (reservation_order_pending through RLS, list_app_orders); it saves no
     device here. A denied debt is not heard there (docs/staff-android/README.md, Alerts).
  Why: in hybrid mode the kitchen's "Done" is saved on the shop PC and reaches the cloud through sync, where the cloud's
  triggers skip (SYNC PUSH SESSION RULE), so a normal trigger would send nothing. Example: Riva's (hybrid) kitchen taps
  "Done" on Sara's takeaway; without this Sara gets no "Your order is ready" and waits at home. And after a 3-hour
  internet outage, lunch's "Done" rows all sync at 4 pm: without point 4, Sara would get "ready" for her 1 pm lunch.

REALTIME RULE (closed decision, 2026-11-22): on the cloud, these tables are in Supabase's
publication supabase_realtime, so their changes are sent live (0037):
  reservation, reservation_order, reservation_transaction, place, booking (staff screens: floor,
  kitchen, cashier, bookings; in cloud mode the local server relays them, one subscription per
  business); customer_order_tracking, order_status (the order's steps, staff and customer);
  reservation_order_pending (online orders, gift wishes and gifts: staff, the local server in
  hybrid mode, the customer); join_table (who is seated); customer_chat, customer_chat_message,
  customer_block (the two customers in a chat); debt_confirmation (a debt question and its answer: the
  customer, and staff who handle debts, DEBT CONFIRMATION RULE); business_sync (the shop PC alone, two columns: the owner
  asked to switch to it, SWITCH FROM CLOUD TO HYBRID step 1; 0204).
  Who receives a change is decided by the table's own RLS read policies: Supabase checks them
  for each subscriber, so a change reaches only logins that could read the row anyway. A
  deleted row (a chat message) sends only its key.
  On the local server, live changes come from LISTEN/NOTIFY instead; it has no publication. The database's wake-up
  (fn_sync_enqueue, 0156) names the business, the table and the change, never the row; the shop PC tells each tablet
  only that a table of its own business changed, and the screen reads again through RLS (shop-pc/server/src/tablets/live.ts).
  Why no row: any session may LISTEN to any channel, and the screens re-read anyway.
  A table added to this list is added in a new migration and here, in the same change.
  Why: without it no change is ever sent. Example: a customer orders from the app and the
  online-orders screen stays empty until someone reloads it.

CUSTOMER PHOTO RULE (owner's decision, 2026-11-27; 0148): the customer's picture on their Account, the phone's Account
tab and the large screens' top bar. Three choices (customer.photo_choice):
  - 'default': Fasolya's own illustration, the same picture for everyone (an app file, never stored per customer). Every
    new account starts with it, and a reopened account gets it again (register_customer).
  - 'own': their own photo. The app makes it a small WebP (at most 1 MB), uploads it to their own folder in the private
    bucket 'customer-photos' ('<their login id>/<random id>.webp'), then names it with set_my_photo, which refuses a
    path outside their folder (INVALID_VALUE) or a file that has not arrived (PHOTO_NOT_UPLOADED). The bucket's
    policies let each customer read, write and delete only their own folder: no business and no other customer can
    open it. The app removes the old file after the new choice is saved.
  - 'none': no picture; their initials show instead.
  The table holds it (customer_photo_choice_check, customer_photo_path_check: a path only with 'own', in their own
  folder, a WebP). Deleting the account erases the choice and path (customer_erased_photo_check), and the cloud API
  removes the files in their folder right after (CUSTOMER ACCOUNT DELETION RULE).
  Why: the app is theirs, and their own face says at a glance whose account is open. Example: Lana uploads her photo
  and sees it on her Account tab on any device she signs in on; her photo's file opens for nobody else.

CUSTOMER CHAT RULE (closed decision, restaurant business type only):
  Customers in the same restaurant can chat one to one. There is no group chat.
  "In the restaurant" = an open join (join_table.is_discharged = false) on an open bill of
  this business, same as the GIFT WISH RULE.
  RESTAURANTS ONLY: a customer can chat only while their bill is at a business of type
  'restaurant'. list_people_here, request_chat, answer_chat, send_chat_message and
  block_customer each check it first and refuse any other type with CHAT_UNAVAILABLE (0036).
  Why: at a clinic or a hotel the people list would show strangers' nicknames and room
  numbers. Example: a patient who scans a clinic room's code would see the other patients.

  WHERE IT LIVES: the three tables below exist only on the cloud (CLOUD ONLY, WHERE EACH TABLE
  EXISTS); the local server has no such tables. No business can read them: no RLS policy for staff, owners or sync accounts, and the local
  server never reads them. Only the two customers in a chat can read it.
  Why: these are private conversations between customers; the business has no reason to see
  them. (The developer's admin access to the cloud database can technically reach any table;
  the app never shows chats to anyone else.)

  0. CHAT ON OR OFF (owner, 2026-11-28; 0153) — customer.enable_chat, on for every account, changed only by the customer
     with set_enable_chat (Account → Chats, or the table page's Chat tab). Off: they are left out of every people list (point 1), nobody can ask them
     (request_chat answers CHAT_UNAVAILABLE, the same words as a block, so the asker cannot tell which), they cannot ask
     anyone (CHAT_OFF), and every request still waiting for their answer is declined at once, as if they had tapped
     Decline (so that person cannot ask again this visit, point 2). Chats already accepted stay: they can still talk or
     block. On again: they are listed again. Their nickname and gift wishes are not touched. A reopened account starts
     on (register_customer). set_enable_chat locks the customer's row, the same row request_chat locks first, so a
     request and the switch at the same second never pass each other.
       Why: a customer who wants a quiet evening must not be bothered, and must not have to drop their nickname for it,
       which gift wishes need. Example: Lana turns chat off on Friday; at table 4 nobody sees her in the list, and Omar's
       request sent a second before is declined.
  1. WHO CAN BE ASKED — list_people_here(p_id_business): for a caller with an open join here,
     returns the nickname, the table and the join number (join_table.id of their open
     join) of the other customers here who have a nickname and chat on (point 0). Never their customer id, name,
     phone or email. A customer without a nickname is not listed.
     Customers blocked by the caller, or who blocked the caller, are not listed.
     A table is always given to customers by its full name, its letters and its number ("A5"), here, in their chats, wishes
     and gifts as on their own seat (0216). Why: A5 and B5 are two tables (PLACE NUMBER RULE); both read "table 5".
     PERSON PICK RULE (closed decision): a customer is picked by their join number, never by
     their customer id. request_chat and block_customer take it and find the real person from
     it, only if that join is open, at this business, on an open bill, and the caller also has
     an open join here; otherwise NOT_FOUND. They apply the list's own filters again (a
     nickname, no block either way).
       Why: a nickname is not unique and a table holds several people, so the request needs a
       handle; the customer id would let every customer collect the account ids of everyone
       around them, which the list exists to hide. A join number only reaches someone sitting
       here right now and stops working when they leave. Example: two "Sam"s sit at tables 4
       and 7; Sara taps the Sam at table 7, and only that Sam is asked.
     The one accepted exception (owner's decision 2026-11-22, not a bug, do not re-open as an
     issue): a gift wish's wisher and gifter both read that one shared row of
     reservation_order_pending, which holds both account ids and both bills. They chose to
     exchange a gift, and the row stays readable to them, live, like their own orders.
  2. REQUEST — request_chat(p_id_business, p_id_join_table): the person picked from the list,
     by their join number (PERSON PICK RULE). Creates a
     customer_chat row with status 'requested'. Refused when: the caller has no nickname
     (NICKNAME_REQUIRED, 0151); either one has blocked the
     other (the caller sees only "this person isn't available for chat"); a chat between the
     two already exists here; or the other person already declined the caller during this
     visit. No message can be sent yet.
       Why the caller's nickname (0151): the other person's lists show only people with a
       nickname, so a request from someone without one was saved but never seen, and the
       one-chat-per-pair rule stopped them asking again. Example: Sara, with no nickname, asked
       Lana; Sara's screen said "Request sent" for the whole evening and Lana saw nothing.
     LOCK BEFORE READ: first lock both Customer rows (FOR UPDATE, the smaller id first),
     then check blocks and existing chats, then insert. block_customer takes the same two
     locks, so a request and a block between the same two people never pass at the same
     moment (otherwise the request reads "not blocked" and creates a chat right after the
     block was saved).
     The two seats are read only AFTER those locks (0109). Every way a seat ends holds the
     person's Customer row (leave_table, join_reservation, delete_customer_account) or the
     business lock (a bill close), so a person who leaves at the same second is seen as gone
     (NOT_FOUND). Why: a chat with someone who has left is never deleted until the other one
     leaves too. Example: Sara taps "Chat" on Omar as Omar taps "Leave table"; Sara's request
     saw Omar seated, Omar's leave deleted his chats (none yet), then Sara's chat was saved.
     (Replaced, 0109: the seats were read first and the rows locked after.)
  3. ANSWER — the receiver accepts (status 'accepted') or declines (status 'declined').
     Only after 'accepted' can either of them send a message.
  4. MESSAGES — send_chat_message(p_id_business, p_id_customer_chat, p_body, p_ciphertext, p_iv):
     only a participant, only on an accepted chat, only while both still have an open join here.
     End-to-end encrypted on the phone (CHAT ENCRYPTION RULE, 0298): `p_ciphertext` (base64,
     24–5,600 characters = up to 1,000 characters of text) and `p_iv` (16 base64 characters, 12
     bytes); plaintext `p_body` is refused (`CHAT_NOT_ENCRYPTED`). New messages reach the other
     person live (Supabase Realtime, protected by the same RLS).
  5. BLOCK — block_customer(p_id_business, p_id_join_table or p_id_customer_chat): the blocker
     picks someone from the list (their join number, PERSON PICK RULE) or from an open chat
     they are in.
     Saved in customer_block, after locking both Customer rows (FOR UPDATE, smaller id
     first, same as request_chat). Any chat between the two is deleted at once, and neither can
     request a chat with the other again, in any restaurant, until the blocker unblocks them.
     The blocked person is not told. The blocker's settings list blocked people by nickname
     so they can unblock.
     Why it lasts beyond the visit: blocking is for someone you do not want to hear from;
     if it ended with the bill, the same person could ask again on the next visit.
  6. DELETED WHEN EITHER CUSTOMER LEAVES — when a customer's join is discharged, every chat
     they are in at that business, with all its messages, is DELETED for good. The chat is deleted for BOTH
     people: it is one shared row, so neither of them can see it again.
     fn_discharge_join_row does this, and every way a join ends goes through it (LEAVING
     RULE, next to join_table):
       - the bill closes: fn_discharge_join_tables (both modes, JOIN TABLE OWNERSHIP RULE);
       - the customer taps "Leave table" while the table's bill stays open (leave_table);
       - the customer joins another bill (join_reservation).
     Why both cases: if only the bill closing deleted chats, a friend who left early would
     keep their chats until the whole table paid, hours later.
     customer_block rows are kept (removed only by unblocking, or when either person deletes
     their account, CUSTOMER ACCOUNT DELETION RULE).
     These rows are hard-deleted (they are on the SOFT-DELETE RULE's "may be hard-deleted"
     list), because the point is that the conversation does not survive the evening.
  All customer actions go through the cloud API with id_customer = auth.uid() (CUSTOMER FROM
  LOGIN RULE). Chat message text is never written to system_error_log: a failed
  send_chat_message logs the error without p_body (WHO LOGS A FAILED ACTION).

CHAT ENCRYPTION RULE (owner, 2026-12-13; 0298): a customer chat is locked on the two phones; nobody else can read it, not the
restaurant, not Fasolya, not anyone with the database.
  1. Each phone makes its own key pair (ECDH P-256, the browser's Web Crypto) once per account. The secret half never leaves
     the phone and cannot be read back out even by the app (IndexedDB, extractable: false; shared/services/chat-lock.ts).
  2. The public half goes on the chat (customer_chat.requester_key, receiver_key) through set_chat_key: after asking, after
     accepting, and when the person opens the chat on a phone whose key is not the saved one.
  3. A message is locked with AES-GCM under a key both phones work out alone; the chat's id is bound into it. The database
     keeps only the locked text, its iv and the two public keys it was locked for, which send_chat_message copies from the
     chat, never from the request. Plain text is refused by the function (CHAT_NOT_ENCRYPTED) and by the table
     (customer_chat_message_locked_check). The messages saved before 0298 were deleted by it.
  4. One phone only (owner, 2026-12-13): another device of the same account, or a cleared browser, sees the older messages
     as "can't be read on this device" and continues with its own key; the other person's new messages are then for it.
  5. Six pictures at the top of the chat, made from both public keys (safetyCode): both phones show the same six only if no
     key was swapped on the way. The two people check each other's screen by eye; no scanning (owner, 2026-12-13).
  Why: the owner promises that only the sender and the receiver can read a chat. Example: before 0298, anyone with access to
  the database could read what Lana wrote to Sara at table 4.
  Limits: who reports harassment shows the messages from their own phone, since no readable copy exists anywhere else; and
  the pictures only prove the keys if the two people really compare them.

CUSTOMER ID RULE (closed decision): Customer, customer_contact and customer_location live only
on the cloud and are never copied to a local server. So the fields that hold their ids on tables
written by the local server have NO FOREIGN KEY, otherwise every local insert that fills them
would fail. They are plain uuid fields (Customer.id is the customer's Supabase login id, see
Customer below):
  reservation_order.id_customer, business_customer.id_customer, booking.id_customer,
  Log.id_customer, customer_order_tracking.id_customer.
Every other id_customer in this document is uuid too (join_table, reservation_order_pending,
customer_contact, customer_location, debt_confirmation).

CUSTOMER NAME READ RULE (closed decision, 2026-11-22): no login reads a customer's name or email from the customer
table: logins get SELECT only on id, nickname, color_mode, is_deleted, deleted_at and created_at (0054; theme_id removed, 0197). Staff
see app customers by nickname only; in hybrid the business's active shop PC reads the same rows with its device token for
the Online orders page (customer_server_read, 0157). The customer reads their own name and email through get_my_profile(). Functions
still read them where the rules need them (a debt customer linked from a join keeps the account's name at the business,
CUSTOMER ACCOUNT DELETION RULE point 4). A column added to customer later is added to that SELECT list in the same
migration, like the PASSWORD HASH RULE.
Why: customers show each other only a nickname, and staff do not need more. Example: Sara used the app once at Riva's,
as "SunnyS", two years ago; a new waiter read "Sara Ahmed, sara.ahmed@gmail.com" and could write to her privately.

EMAIL CODE LOGIN RULE (closed decision, owner, 2026-11-26): owners and customers sign up and log in only with their
email and a 6-digit code sent to it (Supabase email OTP), in both apps; customers may instead use Face ID or a fingerprint
(a passkey), with no email at all (PASSKEY SIGN-UP RULE, owner 2026-12-12). There is no password for them anywhere: no
password field, no "forgot password", no password sign-up. (Staff and the owner's POS login keep a username and
password, because the shop's own server checks them without internet: LOCAL LOGIN RULE, STAFF PASSWORD RULE.)
  1. In the staff app, logging in IS signing up (owner, 2026-11-26): an email with no account gets its code and an
     account at once; after the code, an email with no business is asked for the business on the same page ("Create
     your business": name, link name, base currency, time zone; BUSINESS REGISTRATION RULE), and an owner who closed
     the browser in between lands on that step again. The customer app's sign-up is the same with an email, or a
     passkey with no email (PASSKEY SIGN-UP RULE); either way a new account then gives its name and nickname, both
     required (0291, PASSKEY SIGN-UP RULE point 3).
     (Replaced: "logging in never makes an account; only the sign-up page of each app does.")
  2. The code email is Fasolya's own design (cloud/email-templates/), in the person's own language only (owner, 2026-12-13:
     the language kept on their login, else the one on screen when they first asked, else Arabic; cloud/email-templates/README.md): the 6-digit code to type on
     any device, and a button that logs in on the device where the email is opened (owner, 2026-11-26: the email is
     often read on the phone while the owner logs in on the PC). Both expire after 10 minutes; one email a minute.
  3. Every Supabase project has these in its Magic Link and Confirm signup templates ({{ .Token }},
     {{ .ConfirmationURL }} and {{ .Data }} for the language), and allows the app's addresses as redirect URLs (the button returns to the login page).
  4. A login made with a password gets nothing (0186, 0187): Supabase's own public sign-up address still accepts an email
     with a password, so the database refuses such a login itself: custom_access_token_hook gives it no business claims,
     fn_owner_reauth never counts it, and fn_customer_uid refuses it (NO_PERMISSION). Why: that address never proves the
     person holds the mailbox. Example: someone signs up there as "sara@…" with a password and tries to order as Sara;
     every customer function answers NO_PERMISSION.
  Why: owners and customers forget passwords, reuse them, and type them on shared devices; a code proves they hold the
  mailbox right now, and there is nothing to steal or reset. Example: Sara orders from her phone at the table; she
  types her email, the code arrives, she is in, and no waiter ever sees a password.
  (Replaced: "both ways of logging in are allowed, password or email code", owner's decision 2026-11-24.)

PASSKEY SIGN-UP RULE (owner, 2026-12-12): in the customer app, Face ID or a fingerprint (a passkey, Supabase Auth) is the
first way in, shown above the email; no email is needed to make an account, and one can be added later on Account.
  1. One button, "Use Face ID or fingerprint", one tap, the finger, in (owner, 2026-12-12): no email is asked; a new
     account then gives its name and nickname (point 3). When this browser made or used a passkey of ours (it remembers that much), or in the installed app
     (an iPhone keeps its storage apart from Safari's), the phone signs in; a passkey the cloud no longer knows
     (PASSKEY_NOT_FOUND) is forgotten, and the next tap makes a new account. The phone's window closed (it showed none, or
     the person closed it), the same tap goes on to a new account, whose own window asks the finger; closing that one too
     keeps nothing, and a browser that remembered a passkey forgets it, so the next tap goes straight to a new account
     (owner, 2026-12-12). Why: a passkey deleted in the phone's password manager left the browser remembering it, and every
     tap showed an empty window and "closed", for ever. Otherwise the same tap makes a new account:
     the customer-signup cloud function makes the Supabase login, because Supabase gives a passkey only to a login with a
     confirmed email. The login gets a stand-in address only Fasolya owns, <random id>@passkey.fasolya.com (no mail
     server, so no inbox ever receives a code), marked confirmed; the phone gets a session, saves its passkey (its window
     says "Fasolya", never the stand-in) and goes to the name step, where register_customer makes the account (point 3). Why the memory: a phone
     never says whether it keeps a passkey without showing its window, and that window with nothing in it ("Scan QR
     code") confused people.
  2. Nothing is kept without the finger (owner, 2026-12-12): when the passkey is not saved (the window closed, the phone
     refused), the phone asks customer-signup to remove that login at once ({"cancel": true} with its session): only its
     own, only a stand-in with no passkey and no account. A login whose cancel never came (the phone went off) is removed
     after a day. Only the count of sign-ups from that network stays (point 5), for an hour.
  3. Every account has a name and a nickname, with Face ID as with email (owner, 2026-12-12, 0291; replaced the same day:
     "the name is asked only when a debt needs it, nothing at sign-up"). After the finger or the code, the name step asks
     both; register_customer refuses a blank name (NAME_REQUIRED) or nickname (NICKNAME_REQUIRED), update_my_profile never
     takes either away, and the table holds it (customer_complete_check, NOT VALID). Email stays optional: the step says it
     can be added later on Account (point 6). It cannot be skipped: a signed-in person without both (the page closed at the
     step, or an account made before 0291 with none) is sent back to it by every page that needs an account
     (profileComplete), and their account is completed, its other choices kept. The name is private: staff see it only for
     a debt the customer confirmed (DEBT CONFIRMED FIRST RULE); the nickname is what other customers see, on gift wishes and
     in chat. The step says both. Why: a debt needs the name and gift wishes and chat the nickname; asked once at the start,
     they never stop the customer later at the table. Example: Sara taps Face ID, writes "Sara Haddad" and "Sara", and
     orders; when the waiter asks her to confirm a 40,000 debt, she confirms at once.
  4. The stand-in is never the customer's email: fn_customer_email reads it as none, register_customer saves none, the
     app shows none, and the customer table refuses it (customer_email_real_check, 0288). It is never a business's email
     either: register_business and request_email_change refuse it, and so does the business table (0392, 0393). Why: a
     business or a debt reminder must never write to an address nobody reads.
  5. Each sign-up is counted by the address it came from first (note_passkey_signup, passkey_signup): 30 an hour per
     address, then SIGNUP_LIMIT for the rest of that hour; rows older than 24 hours are deleted on the way. Why 30: a
     restaurant's Wi-Fi or one mobile network puts many real customers behind one address on a busy night, while a
     script making thousands of accounts (each one billed by Supabase as an active user) is stopped.
  6. "Add email" on Account: Supabase sends a 6-digit code to the new address (the "Change email address" template, with
     "Secure email change" off, since the stand-in receives nothing); once the code is typed, the login's email is the
     real one and set_my_customer_email saves it on the row, taking no input (MINIMUM INPUT RULE). An email another
     account has is refused (EMAIL_TAKEN). From then on the email code opens the account too.
  7. More than one passkey: "Add this phone" on Account adds one for each phone (an iPhone with Face ID, an Android with a
     fingerprint), kept by Supabase (auth.webauthn_credentials), never in our tables. The app never removes the last way
     in: one passkey and no email cannot be removed (LAST_SIGN_IN).
  8. A browser that cannot make passkeys (an app's built-in browser, an old phone) shows only the email way, with its
     reason (PASSKEY_UNSUPPORTED); a project with passkeys off answers PASSKEY_UNAVAILABLE and the email way stays.
  9. A passkey login is a customer login like an email code: fn_customer_uid refuses only a password login (0186), never
     one made with a passkey. Until the account has an email, Account reminds the customer to add one, and Delete my
     account asks them to type the Delete button's own word instead of their email (delete-confirm.ts). Why: a Face ID
     account with no email is lost with its last phone, and it has no email to type, perhaps no name either.
  Known limits, told to the owner (2026-12-12): a browser that forgot its memory (Safari's data cleared, a new phone) makes
  a second account on the next tap, unless the person signs in with their email; a passkey the cloud no longer knows stays
  in the phone's list until the person removes it there; an iPhone older than iOS 17.4 may refuse to save in the same tap,
  which reads as closed (PASSKEY_CANCELLED, nothing kept; the next tap asks it again with the person's own tap); a person who
  closes both windows by mistake makes a new account on the next tap instead of seeing their passkey, unless they use the
  email.
  Why: typing an email and waiting for a code loses customers at the table; Face ID is one tap, and the phone keeps it.
  Example: Sara scans the QR code at table 4, taps "Use Face ID or fingerprint", looks at her phone, writes her name and
  nickname, and orders. A month later she adds her email on Account, so her new phone can sign in with a code.

ONE LOGIN TWO APPS RULE (closed decision, owner, 2026-11-23): one email login (an email code, EMAIL CODE LOGIN RULE) opens both apps. What the person can
do depends on the app they signed in with, never on what the login also owns: the business app looks up business (by
business.email), the customer app looks up customer (by the login's id). Not found means the app offers to create it
(register_business, register_customer).
  1. Every customer function accepts any Supabase login, also an owner's email login (fn_customer_login, 0079). Only the
     shop's own logins are never a customer: a POS staff login (signed by a login server: id_staff and no email) and the
     shop PC (login_kind).
  2. Where one function serves both apps (turning push on and off), the app says which one it is (p_app 'staff' |
     'customer', 0080); the database never guesses it from the login.
  3. Deleting the customer account never deletes a login that also owns a business: delete_customer_account answers
     delete_login: false, and the cloud API then keeps the Supabase login (0080, CUSTOMER ACCOUNT DELETION RULE).
  4. That kept login can open a new customer account: register_customer opens the deleted row again, empty, with
     created_at = now() (0082; the row stays the same because bills point to its id). The customer then reads only rows
     made since their account started: the read policies of join_table, reservation_order_pending,
     customer_order_tracking and order_status (a delivery counts from its bill's time) and debt_confirmation, and
     list_my_orders, list_my_debts and answer_debt (helpers fn_rls_customer_since, fn_rls_customer_order_current).
     Example: Omar deletes his customer account in March and keeps his bakery; in April he opens the customer app,
     gets a new, empty account and orders at Riva's café; his March orders, deliveries and debts are not shown. The
     businesses keep their own records of him (business_customer, bills), as after any deletion.
     Every other customer function still refuses a deleted account (fn_customer_login); register_customer alone uses
     fn_customer_uid, the one login check (0081).
  Why: an owner is also somebody's customer. Before, a login whose email owned a business was refused by every customer
  function. Example: Omar owns a bakery and opens the customer app with the same email to order at Riva's café: "not a
  customer login"; a customer who later signed up a business could no longer answer a debt or delete the customer
  account. With the role guessed from the login, his phone would also get the bakery's order alerts in the customer app,
  and deleting his customer account would delete his login and lock him out of his bakery.
  One email still owns at most one business (UNIQUE (email) on business): register_business refuses a login that is
  already an owner.

CUSTOMER FROM LOGIN RULE (closed decision): every cloud function a customer calls (placing an
order into reservation_order_pending, joining a table in join_table, adding a phone or an
address) sets id_customer = auth.uid() itself. It never takes a customer id from the app; if
the app sends one, it is ignored.
  Why: the app runs on the customer's phone and can be changed. If the function trusted a
  customer id sent by the app, anyone could send another customer's id and order in their
  name, join a table as them, or add an address to their account. The RLS rule "staff see
  only customers who joined or ordered at their business" also relies on these rows being
  created by the real customer.
These fields are on tables that exist on both servers with the same schema, so the cloud has no
foreign key on them either. The ids
are always valid because they always come from the cloud (a pending order, a table join, a
scanned customer QR code); nobody types them by hand.

CUSTOMER ACCOUNT DELETION RULE (closed decision): a customer who taps "Delete my account" has
their personal data erased everywhere; the money history stays correct.
  0. Not while an order is active: if the customer has a delivery / takeaway order that is not
     finished, the app says "You have an order in progress. You can delete your account once it
     is finished." FINISHED ORDER: customer_order_tracking.status is 'delivered', 'picked_up' or
     'cancelled' AND its bill is closed (0101, 0102). The same meaning is used by
     list_deleted_customers, the cloud's hourly job and erase_customer_delivery_data (steps below).
     Why: the driver still needs the address, and the business needs a way to reach whoever has
     not paid yet. Example: staff mark Noor's 30,000 delivery delivered before the cashier closes
     the bill (the driver forgot the cash); Noor deleted her account at once, and that night her
     phone and address became "[erased]" while the bill still waited for 30,000.
  1. Cloud function delete_customer_account(), through the cloud API, for the caller only
     (auth.uid()), in ONE transaction. LOCKS: the caller's Customer row FOR UPDATE (the same lock
     request_chat and block_customer take).
       - Customer row: name, email, nickname set to NULL; is_deleted = true,
         deleted_at = now(). The row stays: bills and order lines point to its id.
       - customer_contact, customer_location and customer_favourite_business rows of the customer:
         hard-deleted.
       - Every open join of the customer: ended with fn_discharge_join_row (LEAVING RULE), so
         their chats are deleted and their open gift wish expires.
       - Their waiting orders (reservation_order_pending, status 'pending'): set 'cancelled'.
       - Their gift wishes that someone already gifted but staff have not approved yet: set
         'expired' and the gifter fields cleared, so nothing is served to the deleted account
         and the gifter is not charged (0044, owner's decision 2026-11-22).
         Why: a deleted account receives nothing. Example: Sara wishes for a dessert, Omar gifts
         it, then Sara deletes her account; without this, staff could still approve it, charge
         Omar, and bring the dessert to Sara's empty seat. (When the wisher only leaves the
         table, a gifted wish is kept: GIFT WISH RULE step 5.)
       - The gifts they made that staff have not approved yet: back to open (gifter fields
         cleared), so someone else can gift them. One already on a bill keeps its gifter
         (GIFT WISH RULE step 5, 0108).
       - On ALL their reservation_order_pending rows: delivery_phone and delivery_address
         replaced with the text '[erased]'.
       - customer_block rows where they are the blocker or the blocked: hard-deleted.
       - Their debt requests still open (waiting or confirmed): 'closed', and the name and phone they shared erased (DEBT
         CONFIRMED FIRST RULE, 0236). Why: a phone shared for a debt never made must not stay with the business.
       - Their Supabase login (auth user) is deleted, so they cannot log in again and the
         email is free for a new account. Except when the login's email owns a business: the answer then says
         delete_login: false and the cloud API keeps the login, because it also opens the business app (ONE LOGIN
         TWO APPS RULE, 0080). Example: Omar deletes his customer account; he still runs his bakery with the same login,
         and may later open a new, empty customer account with it (ONE LOGIN TWO APPS RULE point 4, 0082).
         (Replaced, 0080: the login was always deleted.)
     Why '[erased]' and not NULL: a delivery row must have a phone and an address (its CHECK);
     a fixed text keeps the rule true and shows nobody the real values.
  2. Delivery records (customer_order_tracking) are the business's own records, so the
     customer's own request never changes them (BUSINESS ISOLATION RULE, point 5). Each
     business erases them itself, at least once an hour, one business at a time:
       - HYBRID: the rows live on the local server (the cloud copy is read-only, SYNC LOCK
         GUARD). Every hour (shop-pc/server/src/database/hourly.ts; after an outage, at the next hour
         with internet), the local server calls the cloud function
         list_deleted_customers(p_id_business), where p_id_business must be the server's own
         business: the ids of deleted customers who still have a finished (FINISHED ORDER, step 0) delivery record at
         this business whose phone or address is not '[erased]' (read from the synced cloud
         copy). For each id it runs erase_customer_delivery_data(p_id_business, p_id_customer)
         on its own database; the change syncs to the cloud like any other write.
       - CLOUD: the cloud's hourly job does the same for each cloud-mode business, one run per
         business: the same list, then erase_customer_delivery_data on the cloud.
     Why this way: one path for both modes, and no new table or field; the list empties itself
     once every row is erased, so an offline PC catches up when it reconnects, and an order
     that was still active is erased on a later check, once finished.
     (Replaced: delete_customer_account erased cloud-mode businesses' delivery records itself,
     at once. That was a customer request changing a business's records.)
  3. erase_customer_delivery_data(p_id_business, p_id_customer) — on BOTH servers, the same
     file (WHERE EACH TABLE EXISTS), internal (never granted to logins): replaces
     delivery_phone and delivery_address with '[erased]' on this customer's FINISHED
     customer_order_tracking rows of p_id_business. LOCKS: each tracking row FOR UPDATE.
     System change: Log row with id_staff and id_customer NULL.
  4. Kept on purpose: bills, order lines, payments (only the customer's id, no personal data),
     and a business's own business_customer rows: a name and phone the staff typed themselves, or,
     for an app customer, the name and phone they shared when confirming a debt request
     (DEBT CONFIRMED FIRST RULE, 0235, created by `fn_close_debt`). That is the business's record of who owes
     it money, not the customer's account, so deleting the account never erases it (owner's
     decision 2026-11-22). Why: a customer may delete the account before paying a debt. Example:
     Sara Ahmed leaves 20,000 on her tab at Riva's and deletes her account the next day; the
     customer list still says "Sara Ahmed owes 20,000", so Riva knows who to ask.
  5. Never copied anywhere that cannot be erased: a customer's phone or address is never written
     into Log details or into system_error_log error_details (Log cannot be edited, so it could
     never be erased there).
  Why: a deleted account must not leave the person's name, phone or home address readable by
  restaurants or kept forever. Example: Sara deletes her account; before this rule, Riva's staff
  could still open her profile with her phone and home address, and she could even log in again.

IMAGE SYNC RULE (closed decision): image files are not rows and never go through sync_queue. Only the product_img row does.
  - The row syncs normally, with is_uploaded = false. The cloud shows a placeholder image for any row where is_uploaded = false.
  - A separate image upload worker on the local server looks for rows where local_path IS NOT NULL AND is_uploaded = false. It uploads the file to cloud_path in the storage bucket, then sets is_uploaded = true. That UPDATE is a normal local write, so the updated row syncs to the cloud through sync_queue.
  - Retries use the same backoff as sync_queue. A failed upload never blocks sync_queue, and sync_queue never blocks uploads.
  - Before saving, the app resizes the image to at most 1280 px on the long side and converts it to WebP (target under 300 KB).
    The cloud bucket 'products' itself accepts only image/webp files of at most 1 MB (0065), so a file the app did not
    convert is refused by storage, and the photo screen shows that the photo could not be saved. Why: without the
    limit any manage_menu login could upload any file of any size; ten 50 MB videos as "burger photos" would be
    downloaded by every customer on mobile data, and an .html or .svg file with a script would be served from the
    photo address.
  - Storage policy: a sync account, and a staff login in cloud mode, may write only to paths whose first folder equals the id_business in its JWT.
    A staff login must also hold manage_menu (or be the owner): the same staff who may add products may add, replace and delete their photos (0041).
    Why: owner's decision, 2026-11-22. Example: before, Ali, a waiter with no menu rights, could replace the burger photo.
    The bucket 'products' itself is created by a migration (0041), not by hand (SQL FIRST RULE). The bucket is public to read (owner, 2026-12-05; 0224): every photo has a plain address that never ends (`<project>/storage/v1/object/public/products/<cloud_path>`), and the apps show it with no signed link; only writing is limited, as above. Why: dish photos are made to be seen, and a signed link ends after an hour and must be asked for first. Example: the shop PC's own links died with every restart of its program; after the owner's Update now at 8 pm, the dishes a waiter scrolled to showed no photo until the page was opened again. Accepted: anyone who guesses an address (all numbers) sees that photo, also of a dish removed or not on the menu yet. (Replaced 2026-12-05: a private bucket; authenticated reads kept `products_read`, while `fn_menu_photo` and `products_read_menu` were dropped in 0440.)
  - PHOTO PATH RULE (closed decision): add_product_image(id_product) saves the row and builds its cloud_path itself; the app never sends a path, and never sends is_uploaded.
      - Hybrid: the local server stores the file at local_path; the upload worker sets is_uploaded = true after its upload succeeds (above).
      - Cloud mode: add_product_image saves the row with is_uploaded = false and returns its cloud_path; the app uploads the file there; then mark_product_image_uploaded(id) sets is_uploaded = true only after checking that the file really exists at that path in the storage bucket (otherwise NOT_FOUND, and the placeholder stays).
      - Deleting a photo in cloud mode deletes the row and the file at its cloud_path, which the database built, so it is always this business's own file.
    Why: when the app chose the path and the flag, nothing checked them. Example: Omar, a waiter at Adam's café, saves a photo row whose path points into Riva's folder; Adam's menu shows Riva's photo, and deleting that row deletes Riva's burger photo. And an upload that failed but was saved as uploaded shows a broken image instead of the placeholder. (Replaced: the app built cloud_path and sent is_uploaded = true in cloud mode; the app also could not know the row's id before saving it.)
  - Switching modes: hybrid to cloud waits until every image is uploaded (SYNC BARRIER step 2). A new or reinstalled local server downloads the files (LOCAL START RULE step 4).
  - local_path is a local-only detail (the cloud copy may keep an old value or NULL); it is never compared between the two servers.
  - Deleting a product_img row also deletes the file: the local file at once (the app asks the shop PC right after delete_product_image, and the photo worker removes any file left with no row after 10 minutes), and the cloud object by the shop PC once the delete reached the cloud: once an hour it asks list_orphan_product_images (files in its business's folder that no row points to, older than an hour) and removes them with its own login. The delete of the row itself syncs through sync_queue like any other delete.
    Why the cloud lists them, not a note on the PC: a removal cut off by a restart or a lost connection is found again the next hour, so no file is left for good. (Replaced: the worker removed the cloud object from the queued delete payload right after the push; a crash in between left the file forever.)
  - BUILT (2026-12-01; shop-pc/server/src/cloud/photos.ts, 0180, 0181): the hybrid shop PC.
    - The tablet sends the file to the shop PC exactly as it sends it to Supabase Storage; the PC keeps it only for a login that may add photos, at the path the database built, while the photo waits (check_photo_upload), and only a real WebP of 1 MB at most. It answers mark_product_image_uploaded itself: the file arrived on the PC.
    - The tablet's "remove this file" after delete_product_image is answered by the PC too: only for the owner or staff with manage_menu (the same rule as the cloud's bucket, 0041), and only for a file whose row is gone. Why the login first: a login switched off or out of date sees no rows at all, so to it every photo would look removed. Example: a waiter switched off at 6 pm, whose login lasts until 5 am, could otherwise delete every menu photo.
    - The tablets see the PC's own copy at the same public address as on the cloud (`/storage/v1/object/public/products/<cloud_path>` on the PC), so a photo shows at once on every tablet, even without internet. A photo the PC has not fetched yet (a new PC still copying them) is sent to the cloud's public address, so it shows while the internet works. The customers see it once the cloud has it. (Replaced 2026-12-05: links signed by the PC for an hour, whose key was new at every start of its program, so every link a tablet held stopped at each restart.)
    - The photo worker (every 30 seconds): sends a photo's file only after its row reached the cloud (no unsent sync_queue row for it: list_product_images), so the cloud never holds a file without its row; then mark_product_image_sent. A file missing for 10 minutes is lost (mark_product_image_lost: local_path NULL, IMAGE_LOST); the Menu page shows "Photo lost" with Remove, so it never holds one of the 3 places unseen.
    - The photo worker also fetches every uploaded photo this PC does not have (LOCAL START RULE step 4): 4 side by side, and while some are still to fetch the next round starts at once (not after 30 seconds), so 300 photos take a minute or two, not several.
    - An emptied PC (TRYING HYBRID AGAIN) empties its photo folder too.
  - THE TABLES FIRST, THEN THE PHOTOS (owner, 2026-12-01; 0182, 0183): a PC's first copy is only the tables; once the last row is in, the business works, and only then does the photo worker start. The photos have their own bar, with the percentage and the time left: on the shop PC's setup page (Ready), and on the owner's Shop PC card on the cloud (report_local_server's photo counts every 5 seconds while photos move, and once more when all are done; get_local_server_status: "photos"). One bar adds up both ways (fetched from the cloud, sent to it). A photo the cloud has no file for is still tried now and then, but leaves the bar, so the bar always finishes.
    Why: no business waits for pictures to take its first order. Example: Riva switches to her shop PC with 300 dish photos; orders start the moment the tables are in, and her card shows "Photos 46%, 138 of 300 photos copied, about 2 min left".
    The move back to the cloud still waits until every photo is sent (SYNC BARRIER step 2), but the business keeps working during that wait: only the move finishes later.

INVOICE NUMBER RULE (closed decision): ONE writer, the trigger fn_invoice_assign_number.
  trg_invoice_assign_number BEFORE INSERT ON Invoice FOR EACH ROW → fn_invoice_assign_number:
    INSERT INTO business_invoice_counter (id, id_business, counter)
    VALUES (NEW.id_business, NEW.id_business, 1)
    ON CONFLICT (id_business) DO UPDATE SET counter = business_invoice_counter.counter + 1
    RETURNING counter INTO NEW.inv_num;
  - One statement: it locks the counter row while adding 1 (LOCK BEFORE READ, one-statement
    form), so two invoices at the same second get 42 and 43, never both 42. If the counter
    row were ever missing (manual restore), it is created at 1.
  - If the invoice insert fails, the whole transaction is undone, the +1 included, so no
    number is wasted.
  - It always overwrites NEW.inv_num: the app never sends a number, and anything sent is ignored.
  - create_invoice and every other function never touch the counter.
  - Sync pushes and the LOCAL START download run with triggers off, so the cloud keeps the
    local server's numbers and never adds 1 again.
  Why a trigger: every invoice, whatever inserts it, gets a number; nothing can bypass it.
  Why one writer: if create_invoice also added 1, every invoice would add 2 and the numbers
  would come out 2, 4, 6, 8, which looks like deleted invoices to an accountant.



INVOICE SETTLEMENT RULE (closed decision): a supplier invoice is a debt in its own currency.
  - A payment in the invoice's currency settles exactly its amount: $1,000 paid settles
    $1,000, whatever the rate is that day.
  - A payment in another currency settles what it is worth in the invoice's currency on the
    day it is paid, at that day's rates (fn_current_rate of both currencies).
  - trg_invoice_transaction_fill_base saves that value once, in
    invoice_transaction.amount_in_invoice_currency (applying the cent-step rounding cap for
    payments, write-offs (0433) and refunds (0436) in another currency with a different rate). Nothing is
    recalculated later; a cancellation copies it × -1.
  - The invoice is counted in its own currency: amount_paid, is_paid, the overpay check and
    the supplier's total_due all use amount_in_invoice_currency.
  - If a supplier agrees to a fixed amount in the base currency, the invoice is entered in
    the base currency.
  - The invoice screen shows what is left in the invoice's currency and its value in the
    base currency at today's rate (the current exchange_rate row), computed when the screen
    is shown, never saved.
  - Currency gain or loss of an invoice (more or fewer base units paid than the purchase was
    booked at) = SUM of its payments' amount_in_base_currency − amount_paid_base, for
    reports; nothing extra is saved.
  Why: the invoice's base value is fixed at the rate of the day it was entered, and each
  payment's base value uses the rate of the day it is paid. Compared in the base currency,
  the two never match once the rate moves. Example: invoice #12 is $1,000 entered at 1,310
  (1,310,000 IQD). At 1,320, paying $1,000 (1,320,000 IQD) was refused as overpay and the
  invoice could never show paid; at 1,300 it showed 10,000 IQD unpaid forever although
  nothing was owed. Counted in dollars: 524,000 IQD paid on day 1 at 1,310 is saved as $400;
  on day 10 the last $600 is paid as $600, or as 792,000 IQD at 1,320; the invoice is paid.
  Why not recalculate the invoice at each payment's rate instead: earlier payments in another
  currency would have to be recalculated too, which changes what they settled (524,000 IQD
  would become $396.97 instead of the $400 the supplier credited); and the invoice's base
  value is also the cost of its goods, which sets the profit of dishes already sold.
  Bills are not affected: they are counted in the base currency, so a payment in another
  currency is already converted at that day's rate.


------------------------------------------------------------------------------------
D. Foreign Key Integrity & Multi-Tenant Partitioning (id_business)

    Recommendation: Because nearly every table includes id_business, make sure your indexing strategy heavily favors composite indexes:

        Example: INDEX (id_business, id_reservation) on child tables.

        This guarantees fast query performance per tenant and makes data isolation trivial if you ever scale to database sharding.

```

## Rules that were written after the tables

Moved word for word from the design notes on 2026-11-22 (errors, soft delete, RLS, the nightly
jobs, FEFO, error logging, the sync and mode-switch rules, the bill and ledger triggers, naming,
discounts, order tracking, customers and debt, place status, batches, split printing). The table
list WHERE EACH TABLE EXISTS is in [INDEX.md](INDEX.md).

```text
#############################################################################
        Database Error Handling & Response Format
#############################################################################
ERROR LAYERS RULE (closed decision):
- Inside the database: ALWAYS RAISE. Functions and triggers never return an error object.
  The one exception is check_staff_password (LOGIN TRY LIMIT RULE): it RETURNS
  {"ok": false, "code": WRONG_LOGIN | LOGIN_BLOCKED | LOGIN_SLOWED | BUSINESS_CLOSED | STAFF_INACTIVE}, because a
  raise would undo the saved wrong try, and the try limit would never count anything.
  When something is wrong they RAISE EXCEPTION with a clear message, so Postgres undoes the
  whole action (WRITE-FLOW RULE). On success a function may return its result (e.g. the new
  bill id).
- Every guard's RAISE carries a small JSON in DETAIL: a short fixed code, the table the
  error is about, and that row's id, e.g.
    RAISE EXCEPTION 'overpay: bill=%, paid=%, attempted=%', ...
      USING ERRCODE = 'check_violation',
            DETAIL  = json_build_object('code','OVERPAY','table','reservation','id',NEW.id_reservation)::text;
  The server reads it once: "code" chooses the translated message, "table" and "id" go into
  system_error_log.table_name / record_id. The ids also stay in the message text for people.
  Why: a fixed key is needed to translate, and the row is needed to debug; reading them from
  the English message text would break whenever a message is reworded.
  Codes in use: OVERPAY (a supplier invoice that already has goods paid more than its total,
  PAYING A SUPPLIER IN ADVANCE; its total lowered below what is paid, INVOICE PAID ABOVE TOTAL RULE; a bill may be paid more
  while it is open, OPEN BILL RULE), DEBT_OVERPAY (a debt payment or forgiveness more than is still owed on its bill, BILL
  DEBT RULE), INSUFFICIENT_STOCK, BILL_CLOSED (no new items on a
  closed bill, and it must stay balanced: CLOSED BILL BALANCE RULE), BILL_UNPAID (close_bill on
  a bill that is not fully paid), PAID_TOO_MUCH (close_bill on a bill paid more than its total: type the change or keep
  it as a tip, 0256), BILL_ALREADY_PAID (close_bill with money typed, or record_payment with a foreign-currency payment
  when nothing is left to pay: another tablet paid meanwhile; refused, never dropped, 0257, 0431, 0436), BILL_CHANGED (a payment's share is more than is left now: a payment was saved
  meanwhile, TIP RULE; money back off a person's tab more than they still owe: SEVERAL ON THE TAB RULE),
  REFUND_MORE_THAN_PAID (money back as money more than came in on the bill, MONEY BACK step 4), CASH_BACK_TOO_BIG (close_bill would give back in cash more than the cash paid on the
  bill, CASH BACK RULE), CHANGE_NEEDS_CASH (change given back for a card or transfer payment, CHANGE GIVEN BACK
  RULE), REFUND_TOO_BIG (a bill's or invoice's paid, or an invoice's net money paid excluding write-offs (0436), would go below
  0), CHANGE_LINKED (cancel_transaction on a change row alone; it is cancelled only with its
  payment, CHANGE GIVEN BACK RULE), MAX_IMAGES,
  REFUND_FIRST (cancel_online_order on a bill that is still paid: net paid > 0),
  STATUS_ALREADY_CHANGED (someone else moved the order to another status first; also a chat request that was already
  answered, DATABASE IS THE GATE RULE),
  ADMIN_LOCKED (is_admin set or changed, or the owner's row suspended or removed, OWNER ROW
  RULE), SYNC_NOT_HYBRID (apply_sync_batch or set_pending_order_status for a business that is not hybrid), SYNC_RESTORE_TOO_OLD
  (requeue_after_cloud_restore: the cloud is back before rows the cleanup already deleted, SYNC POSITION RULE), SYNC_NOT_LOCKED
  (sync_barrier_end: a move-to-cloud step while the business is not locked for
  it, SYNC BARRIER), SYNC_BARRIER_TIMEOUT (system_error_log: the move to the cloud made no progress for 5 minutes and was
  unlocked, SYNC BARRIER step 5), SYNC_RESENT
  (system_error_log: rows sent again after a cloud restore, SYNC POSITION RULE), SYNC_ROW_FAILED
  (apply_sync_batch: the failing queue row's id, FAILING ROW), CACHE_CORRECTED and CLOSED_BILL_UNBALANCED (system_error_log codes of the nightly recount), MIGRATION_FAILED (system_error_log: an update's migration failed on a local server, which kept its old version, SCHEMA DEPLOYMENT RULE), CERTIFICATE_NOT_RENEWED (system_error_log: a shop PC cannot renew its certificate, or has none, SYSTEM ERROR LOG SYNC RULE), PORT_BUSY (system_error_log: another program on a shop PC holds its setup page's port, shop-pc/server/src/network/port.ts), PROGRAM_ERROR (system_error_log: a failure nobody foresaw on a shop PC; it refused that one caller and the program went on, shop-pc/server/src/tablets/guard.ts), DATABASE_AWAY (the shop PC's answer while its own database does not answer, "wait a few seconds and try again"; also in system_error_log, written once it answers again, shop-pc/server/src/database/db.ts), DATABASE_BUSY (the shop PC's answer while its own database answers but every connection is at work longer than a request waits, 5 seconds, or a quick check ran out of its time: "busy right now, try again in a moment"; also in system_error_log, as DATABASE_AWAY, shop-pc/server/src/database/db.ts), DATABASE_RESTARTED (system_error_log: a Windows shop PC's database had stopped and the program started it again, shop-pc/server/src/database/database-watch.ts), PUSH_REFUSED (system_error_log: the push service refused a notification for good, PUSH RULE point 5), PUSH_NO_ANSWER (system_error_log: a device's push service gave no answer to two tries of a notification, which is then given up, PUSH RULE point 5),
  SLUG_TAKEN (register_business: the link name is used), NICKNAME_REQUIRED (a gift wish
  and a chat request need a nickname), WISH_EXISTS (one open wish at a time), WISH_MONTH_USED (a gift already received here
  this month), WISH_TAKEN (someone else gifted it first, or it is no longer open), WISH_ALREADY_GIFTED
  (cancelling a wish someone gifted), CHAT_UNAVAILABLE (a block either way, or the other person turned chat off), CHAT_OFF (the asker turned chat
  off, 0153), CHAT_EXISTS (already asked this
  visit), ORDER_ACTIVE (delete_customer_account with an unfinished order), HYBRID_READ_ONLY (a write on the cloud copy of a hybrid business, SYNC LOCK GUARD),
  ORDER_TYPE_NOT_ALLOWED (open_bill: staff open on-site or takeaway bills; delivery bills
  come only from approved app orders), INVALID_VALUE (an input out of range or a choice that does not
  exist, e.g. a percent above 100), NOTE_REQUIRED (a write-off or correction without its reason),
  ALREADY_CANCELLED (cancel_transaction, cancel_movement, cancel_invoice_transaction, cancel_expenditure,
  cancel_add_take_money on a row already cancelled; cancel_online_order on an order already cancelled, 0251), USERNAME_TAKEN (a staff username already used in
  the business), EMAIL_TAKEN (a supplier email already used; a customer email another account has, 0288),
  SIGNUP_LIMIT (the 31st Face ID account from one address in an hour, PASSKEY SIGN-UP RULE), DNS_LIMIT (server_dns_name: the
  61st call of one shop PC for its DNS records within an hour, DNS CALL LIMIT RULE, 0399), APPEND_ONLY (an UPDATE or DELETE
  on an append-only table, fn_raise_immutable),
  HARD_DELETE_BLOCKED (a DELETE on a bill, an order line or a business customer, SOFT-DELETE RULE),
  BATCH_HAS_MOVEMENTS (deleting a batch stock already moved from), CURRENCY_IN_USE (deleting a
  currency whose totals are not 0), CURRENCY_HAS_MONEY (turning off a currency whose drawer cash, tips or supplier
  debt is not 0, CURRENCY OFF RULE), CURRENCY_INACTIVE (correct_transaction on a row whose currency is turned off,
  0260, CURRENCY OFF RULE), ALREADY_A_REVERSAL (cancelling a cancellation row),
  MOVEMENT_LINKED (reversing a sale on its own; cancel the line), SPLIT_CHILD
  (cancelling a split child line on its own, SPLIT-PRINTING RULE), INSUFFICIENT_FUNDS (the drawer
  would go below 0, trg_business_summary_no_negative_balance), SYNC_LOCKDOWN (local server: the business is locked for a switch to cloud, or has
  switched, fn_block_on_lockdown; cloud: set_pending_order_status refusing 'approved' while a mode switch is in progress, 0443), REQUEST_KEY_MISSING and REQUEST_KEY_REUSED (a function that adds
  rows got no request key, or a key already used with other values, REQUEST KEY RULE),
  PERMISSION_NOT_HELD (set_staff_permission on a permission the caller does not hold
  themselves, GRANT LIMIT RULE), BUSINESS_TYPE_LOCKED (a business's type cannot change,
  trg_business_lock_type),
  STATUS_NOT_ALLOWED (set_order_status asked for 'preparing' or 'cancelled', which only the
  approval and cancel_online_order set), LOCATION_TOO_FAR (a business's map point more than 50 km from the city it chose,
  BUSINESS DIRECTORY RULE),
  BUSINESS_CLOSED (the business was closed, CLOSED BUSINESS RULE), SUBSCRIPTION_EXPIRED (on the cloud, a new bill, booking,
  supplier, invoice, product, online order, customer request or sync push of a business with no paid time left),
  SUBSCRIPTION_LOCKED (business.subscribed_until changed without a month row) and PAYMENT_MISMATCH (a payment whose amount or
  currency is not the plan's price), all SUBSCRIPTION RULE, BOOKING_NOT_PENDING and BOOKING_BILL_OPEN (a booking
  that is no longer pending changed, or cancelled with its deposit bill open), PLACE_NUMBER_TAKEN (create_place, update_place: another place in use has the same
  number and label, PLACE NUMBER RULE in sql/tables/place.sql), PLACE_TAKEN and PLACE_UNAVAILABLE (a place
  with an open bill closed, or a bill on a place that is not available), CUSTOMER_HAS_DEBT (removing a customer who
  owes), ORDER_NOT_PENDING (an app order that is no longer waiting), PRODUCT_IS_PREPARED (stock for a dish cooked to
  order); each also raised by its table's guard trigger (DATABASE IS THE GATE RULE), DEBT_ALREADY_ANSWERED (answer_debt
  with the other answer after the customer already answered, DEBT CONFIRMATION RULE), DEBT_NEEDS_CONFIRMATION (a debt on
  an app customer without a request they confirmed), DEBT_NOT_CONFIRMED, DEBT_DENIED, DEBT_AMOUNT_CHANGED, DEBT_ALREADY_ASKED,
  CUSTOMER_LEFT, DEBT_ALREADY_USED, DEBT_REQUEST_ENDED and DEBT_NEEDS_INTERNET (hybrid: the customer's answer cannot be read
  from the cloud right now), all DEBT CONFIRMED FIRST RULE (DEBT_NEEDS_JOIN, DEBT FROM JOIN RULE, is no longer raised), EMAIL_NOT_VERIFIED
  (register_business: the login's email is not confirmed yet, BUSINESS REGISTRATION RULE),
  LOGIN_AGAIN (an owner's login whose email is no longer business.email; also a POS token from before the last
  password or username change, suspension or removal, or without a 12-hour lifetime, STAFF TOKEN RULE), CHANGE_NOT_PENDING (confirm_email_change on
  a request that expired or was replaced), both OWNER EMAIL CHANGE RULE, SERVER_NOT_PENDING (approve_local_server or
  reject_local_server with no PC waiting, or for a PC a newer request replaced, SERVER APPROVAL RULE), SERVER_ELSEWHERE
  (approve_local_server for a PC that is already another business's server, SHOP PC SECRET RULE), SWITCH_BUSY
  (switch_step('finish_to_cloud') or go_back_to_cloud while another business held a synced table: try again, 0142),
  TOO_MANY_ITEMS (checkout_order: more than 1,000 different items in one checkout, INPUT SIZE RULE, 0143), TOO_MANY_ORDERS
  (checkout_order, restore_cancelled_order: 3 takeaway or delivery orders of this customer already wait at this business, or 10
  were sent in 30 minutes, ORDER FLOOD RULE, 0395), PUSH_UNSUPPORTED (a device's address is not one of a known push service,
  PUSH RULE point 9, 0394),
  QUANTITY_WHOLE (a fractional quantity of a piece product: UNIT RULE, 0366), QUANTITY_DECIMALS,
  AMOUNT_DECIMALS and NUMBER_TOO_BIG (a quantity with more than 3 decimals or too big, an amount with
  more than 3 decimals (0244) or above 10^15: NUMBER LIMIT RULE, MONEY IS A NUMBER RULE, 0144, 0145), EMAIL_LOGIN_NEEDED (closing the business, pairing a
  server, switching modes, a new shop PC password, changing the email or a payment account from a login without an email
  code, such as the owner's POS login, OWNER REAUTH RULE; replaced: REAUTH_NEEDED, a login older than 10 minutes, 0313), WEAK_PASSWORD (a new staff or owner POS password that is too weak,
  STAFF PASSWORD RULE),
  NO_PERMISSION (the staff
  member does not hold the permission the action needs, e.g. 'corrections' for a write-off, WRITE-OFF
  PERMISSION RULE), NEGATIVE_VALUE (a price or
  cost below 0: set_product_price, receive_stock), STAFF_INACTIVE (a suspended
  or removed staff member, or a switched-off permission, STAFF STILL ACTIVE RULE), NOT_SEATED (checkout_order:
  an on-site order from a customer with no open join at this business, CHECKOUT RULE),
  BASE_CURRENCY_LOCKED (the base row always stays the base, and only the first currency is the
  base, BASE CURRENCY CHANGE RULE), BASE_CURRENCY_DELETE (the base currency can
  never be deleted, trg_currency_guard_delete), RATE_MISSING (no
  exchange rate is set for the payment's currency, EXCHANGE RATE RULE), SERVER_REPLACED
  (a local server that is no longer the business's active one, ONE ACTIVE SERVER RULE),
  SYNC_WRONG_BUSINESS (a sync push row whose id_business is missing or is not the sync
  account's business, SYNC PUSH CHECK),
  TIPS_EXCEEDED (handing out more tips than were collected, TIP RULE),
  PRODUCT_UNAVAILABLE (a removed or inactive product), PRODUCT_IS_PREPARED (stock received for
  a product made in the kitchen, which has no stock: receive_stock), PRICE_MISSING (no price set),
  PRICE_CHANGED (approve_online_order: a line's price is not the one the customer was shown, SHOWN PRICE RULE),
  COST_MISSING (a prepared product with no cost row; all three from fn_place_order_line),
  BOOKING_NOT_PENDING (the booking already arrived, was cancelled or was a no-show),
  BOOKING_BILL_OPEN (cancel_booking while its deposit bill is still open), BOOKING_OVERLAP (create_booking or update_booking:
  the place is already booked for an overlapping time, BOOKING OVERLAP RULE), PLACE_TAKEN
  (mark_booking_arrived: the chosen table or room still has another open bill), PLACE_UNAVAILABLE
  (open_bill or mark_booking_arrived: the table or room is removed or not available),
  BATCH_TOO_SMALL (correct_batch: the new quantity is smaller than what already left the
  batch), BATCH_BUSY (correct_batch: a sale used the batch at the same second; try again),
  BATCH_LOCKED and INVOICE_LOCKED (a saved batch's or invoice's fixed fields), CURRENCY_LOCKED
  and PRODUCT_LOCKED (a used currency's code, a used product's unit or
  prepared flag), PRODUCT_HAS_STOCK, PRODUCT_ON_OPEN_BILL and PRODUCT_REMOVED (removing a product with stock left or on an open bill; stock going back on a
  removed one: REMOVED PRODUCT RULE), LINE_LOCKED (a saved order line's bill, product, quantity, prices or batch),
  ORDER_NOT_READY (close_bill on a takeaway or delivery order still 'preparing'),
  LINE_ALREADY_CANCELLED (cancel_order_line on a line that is already
  cancelled, REQUEST VALIDATION RULE), CUSTOMER_INACTIVE (a debt on an inactive or removed
  customer), CUSTOMER_HAS_DEBT (removing a customer who still owes), DEBT_ALREADY_PAID (cancel_transaction /
  correct_transaction: cancelling or moving a debt part of which was already paid; cancel that payment first; 0130, and
  on each bill by trg_reservation_transaction_overpay_debt, 0140: BILL DEBT RULE, PAID DEBT STAYS),
  CUSTOMER_REMOVED (the same two: a change to a removed customer's debt, 0130; and refund_bill / return_items through
  fn_money_back, giving back what was forgiven of a removed customer's debt, 0252), ORDER_NOT_PENDING
  (approve_online_order_cloud: no line of the order is still waiting, a line refused is not (0223), or a gift
  wish has no gifter), NOT_FOUND (an
  id the caller sent is not in the caller's business, BUSINESS ISOLATION RULE). A new
  guard adds its code here in the same change. Every table guard in `sql/` carries its own
  DETAIL code (e.g. INSUFFICIENT_FUNDS, INSUFFICIENT_STOCK, APPEND_ONLY); any unexpected
  error without one falls back to a generic translated "this action is not allowed" message.
- The JSON format { status, message, data } is the SERVER's reply, not the database's. The
  local server (POST /rpc/:fn) and the cloud API wrap every call:
    - success      → { status: 'success', message, data: <function result> }
    - raised error → { status: 'error', message: <translated text chosen by the DETAIL code,
                       in the user's language>, data: null }, and the error is logged
                       (WHO LOGS A FAILED ACTION).
    - status: 'success' or 'error'
    - message: Human-readable description (ready for frontend toast/UI display)
    - data: Result payload or null on failure
  Why: a trigger cannot return JSON at all, and a function that RETURNS an error instead of
  raising keeps everything it already saved, because to Postgres a normal return is success.
  Example: record_payment saves a 50,000 IQD payment row, then finds a problem and returns
  {status:'error'}. The cashier sees "error", but the payment is saved; the cashier tries
  again and the customer has paid twice in the system. A returned error is also invisible
  to the server's error logging. The DETAIL code exists because the database's message is
  English and technical; the server needs a fixed key to show the right translated text.

-----------------------------------------------------------------------------
        Indexing & Sharding Strategy
-----------------------------------------------------------------------------
- Composite Indexing: Heavily favor composite indexes on child tables incorporating tenant isolation:
    - Example: INDEX (id_business, id_reservation)
    - Example: INDEX (id_business, created_at)
- Horizontal Sharding: Because every table includes id_business as a tenant key, future sharding must partition data cleanly across nodes using id_business as the sharding key.

-----------------------------------------------------------------------------
        Data Integrity & Concurrency Controls
-----------------------------------------------------------------------------
- SOFT-DELETE RULE (closed decision): a row is never hard-deleted (DELETE) unless its table is
  in the "may be hard-deleted" list below, and then only in the case written there.
    - Everything else is soft-deleted: is_deleted = true plus deleted_at, or its own status
      (booking 'cancelled', access_permission.is_active = false, Staff.is_active = false).
      Unique constraints on soft-deleted tables are partial, so a name, phone or email can be
      used again after deletion:
        - Example: CREATE UNIQUE INDEX ... WHERE is_deleted = false;
    Why: bills, payments, stock and reports point to these rows. Example: if the product
    "Burger" were deleted, last month's bills would have lines pointing to nothing and the
    monthly report could no longer say what was sold.
    - NEVER hard-deleted (they hold money or history): Reservation, reservation_order,
      reservation_transaction, invoice_transaction, expenditure, add_take_money,
      product_finish_movement, Log, product_price_history, exchange_rate_history, Invoice,
      Customer, business_customer, Product, Supplier, Staff, expenditure_type, Menu,
      place, Business and monthly_business_summary_snapshot (a business is closed,
      never deleted: CLOSED BUSINESS RULE). (Several also have a BEFORE DELETE trigger that
      raises.)
    - MAY be hard-deleted, only in the case given (this is the complete list):
        reservation_discount   only while the bill is open (on a closed bill, removing it
                               raises the total, which the CLOSED BILL BALANCE RULE
                               refuses). Why safe: the bill total is
                               recomputed at once. Example: a cashier removes a 10%
                               discount given by mistake.
        invoice_discount       any time (owner's decision 2026-11-22). Why safe: the invoice's
                               final_total and what is owed are recomputed at once. Example: a
                               10% supplier discount entered by mistake is removed.
        product_img            any time; the file is deleted with it (IMAGE SYNC RULE).
                               Why safe: a photo holds no money or history.
        currency               only when it is not the base currency, all its summary totals
                               are 0 and no money row uses it (trg_currency_guard_delete, and
                               the ledgers' NOT NULL foreign keys). Its business_summary and
                               business_supplier_summary rows go with it (ON DELETE CASCADE).
                               Why safe: nothing points to it any more.
        product_finish         only a batch with no stock movement
                               (trg_product_finish_block_delete). Why safe: it was a typing
                               mistake that never changed stock.
        shortcut_order         any time. Why safe: a quick note text ("no onion"); nothing
                               points to it.
        menu_printer           any time. Why safe: only says which printer prints a section;
                               nothing points to it.
        printer                any time, its menu_printer rows with it ("Forget it", PRINTER
                               RULE). Why safe: a setting; no bill or ticket points to it, and
                               the shop PC finds the printer again.
        customer_chat, customer_chat_message
                               when either person's join ends (CUSTOMER CHAT RULE step 6) or
                               one blocks the other. Why: the chat must not outlive the evening.
        customer_block         when the blocker unblocks, or when either person deletes their
                               account. Why safe: it is the customer's own setting.
        login_attempt          wrong tries older than 24 hours and, on a shop PC, right logins
                               older than 7 days (the nightly cleanup), and one
                               address's rows for one link name + username after a correct
                               login from there (LOGIN TRY LIMIT RULE). Why safe: they are
                               only a counter of wrong tries, and an IP address is personal
                               data, so it is kept no longer than a block needs.
        passkey_signup         rows older than 24 hours, deleted by the next Face ID sign-up
                               (note_passkey_signup, PASSKEY SIGN-UP RULE). Why safe: only a
                               counter of new accounts per address, which is personal data.
        customer_favourite_business
                               when the customer unpins a business, or deletes their account
                               (BUSINESS DIRECTORY RULE). Why safe: it is the customer's own
                               setting; nothing points to it.
        customer_contact, customer_location
                               when the customer removes a saved phone / address, or deletes
                               their account (CUSTOMER ACCOUNT DELETION RULE). Why safe: orders
                               keep their own text copy; nothing else needs the saved row.
        sync_queue             only 'completed' rows older than 30 days (SYNC HEALTH RULE,
                               cleanup). Why safe: they already reached the cloud.
        request_key            rows older than 2 days (REQUEST KEY RULE). Why safe: nobody
                               taps "Try again" two days later.
        staff_push_subscription, customer_push_subscription, admin_push_subscription
                               when the person turns push off, or the push service says the
                               address no longer exists; an admin's, also when the admin is
                               switched off or deleted (admin_disable_admin, admin_delete_admin); a customer's
                               or staff member's oldest, when they turn on an eleventh device (PUSH RULE
                               point 9). Why safe: it only says where to
                               send a notification.
        push_outbox            rows sent (or never sendable) more than 7 days ago, by the hourly
                               job (PUSH RULE). Why safe: a sent notification is history nobody
                               reads, and the queue stays short.
    - Enforced by privileges, not only by triggers: logins have no DELETE privilege on any
      table (RPC ONLY RULE); every delete happens inside a function. The role that owns the
      functions has the DELETE privilege only on the tables in the MAY list, so a DELETE on
      any other table fails with "permission denied", even where a function has a bug or a
      guard trigger was forgotten. (Replaced: an older line gave the apps' own database role
      the DELETE privilege on the MAY tables, which assumed the apps write tables directly.)
    - Sync: a hard delete on a synced table is queued like any other change (op 'delete') and
      repeated on the cloud (CONFLICT HANDLING, "Deleted rows"). Tables that are never synced
      (customer chat tables, customer_block, sync_queue) are deleted only where they live.
    - A table that needs hard deletes is added to the MAY list, with its case and its why, in
      the same change.
- Row-Level Locking: Order placement and stock deduction functions on product_finish must enforce explicit row-level locking (SELECT ... FOR UPDATE) to eliminate race conditions during concurrent high-speed ordering.
- PARTITIONING RULE (closed decision, 2026-11-22): NO table is split into partitions, Log
  included. Every table, the money and stock ledgers and Log included, stays one normal table
  with an INDEX (id_business, created_at) for date ranges. Log's key is (id_business, id), like
  every other business table.
  Why: Postgres requires every primary key and UNIQUE rule of a partitioned table to include
  the column it is split by. The ledgers have "only once" rules, e.g.
  UNIQUE (id_business, id_reversed_transaction) = "a payment can be cancelled only once"; with
  created_at added it would mean "only once per moment": a cashier who taps Cancel twice, one
  second apart, would save two cancellations, and the drawer would be off by that amount. Log
  would need the key (id_business, id, created_at), unlike every other table, a DEFAULT
  partition for a PC with a wrong clock, and a job that creates next month's partition in time.
  One table with a date index is simpler and stays fast: a busy business writes about 2,000 Log
  rows a day, about 730,000 a year.
  (Replaced: ONLY Log was split into monthly partitions, with the key (id_business, id,
  created_at) and a DEFAULT partition. Earlier still: reservation_transaction and
  invoice_transaction were partitioned too.)

#############################################################################
        Row-Level Security (RLS) & Multi-Tenant Isolation
#############################################################################
- RLS Enforcement: Row-Level Security must be enabled on every table containing id_business across the entire database.
- RLS SPEED RULE (closed decision, 2026-11-23): every policy reads the login once per query, never once per row: it writes
  (SELECT auth.uid()), (SELECT auth.jwt()) and (SELECT public.fn_rls_...()), never the bare call. Guard test P12 checks every
  policy (0077). Why: a bare auth.uid() runs again for every row the query looks at. Example: a customer opening "my orders"
  makes Postgres call it once for each of the many thousand waiting-order rows of every business, so the screen gets slower
  as the whole app grows, although she has three orders.
- Global customer tables (Customer, customer_contact, customer_location) do NOT
  have id_business. They need their own RLS policies (see below), otherwise
  any staff member can read every customer's PII across all tenants.

  Policy for Customer (customer_contact and customer_location get only policy 1):
    ENABLE ROW LEVEL SECURITY;

    -- 1. customer sees own row (Customer.id IS the login id, so this works directly)
    CREATE POLICY customer_self ON Customer
      FOR SELECT USING (id = (SELECT auth.uid()));   -- RLS SPEED RULE
    -- customer_contact and customer_location: the customer sees own rows with
    --   USING (id_customer = (SELECT auth.uid())); adding, editing or removing one is a cloud
    --   function call (RPC ONLY RULE).

    -- 2. staff sees only customers who did something with their business
    --    (rows only: no login reads the name or email columns, CUSTOMER NAME READ RULE)
    --    THEMSELVES on the cloud: joined one of its tables, or placed an
    --    order with it. Both rows are created only by the customer through
    --    cloud functions, so staff cannot fake them.
    --    NOT business_customer: staff create those rows, so linking through it would
    --    let anyone with
    --    a business account type any customer id they have seen and read that
    --    customer's name and email across all businesses.
    CREATE POLICY customer_tenant ON Customer
      FOR SELECT USING (
        Customer.is_deleted = false     -- never a deleted customer (CUSTOMER ACCOUNT DELETION RULE)
        AND (
        EXISTS (SELECT 1 FROM join_table jt
                WHERE jt.id_business = (SELECT public.fn_rls_staff_business())
                  AND jt.id_customer = Customer.id)
        OR
        EXISTS (SELECT 1 FROM reservation_order_pending rop
                WHERE rop.id_business = (SELECT public.fn_rls_staff_business())
                  AND rop.id_customer = Customer.id)
        )
      );
    -- customer_contact and customer_location get NO staff policy: only the customer
    -- reads their own saved phones and addresses (policy 1).
    -- Why: staff never need them. A delivery order carries its own copy of the phone and
    -- address, made at checkout (CHECKOUT RULE), and customer_order_tracking keeps it for
    -- the driver. With the staff policy, every saved address of anyone who ever scanned a
    -- table's QR stayed readable to that business's staff forever. Example: Sara eats once at
    -- Riva's and scans the QR to see her bill; a year later any of Riva's waiters could still
    -- read her home address, saved for another restaurant's delivery.
    -- (Replaced: customer_contact and customer_location had the same staff policy as Customer.)
    -- A registered customer who never joined or ordered through the app at
    -- this business is not visible to its staff; staff record that person by
    -- name / phone like any walk-in.

    -- 3. No UPDATE policy: a customer changes their own row (nickname,
    --    color_mode) through a cloud function, like every write (RPC ONLY RULE).
    --    (Replaced: an older version had a customer_self_update policy that let the
    --    customer's login update the row directly.)

    -- INSERT only via registration flow (service role), no app-level policy.
- Authentication & Claims: The application must inject the authenticated user's tenant ID (`id_business`), role and, for staff, `id_staff` into the session/JWT claims upon login (e.g., accessed via `auth.jwt() ->> 'id_business'`). The functions take the business and the staff member from these claims, never from their inputs (RPC ONLY RULE).
- Policy Rules:
    - Tenant Isolation: SELECT policies must strictly enforce that `id_business = (auth.jwt() ->> 'id_business')::bigint`. A policy limits rows, not columns: columns no login may read are left out by column rights (PASSWORD HASH RULE). For staff and owner logins every policy also requires the caller's Staff row to be active and not removed (STAFF STILL ACTIVE RULE).
    - No write policies: logins get no INSERT, UPDATE or DELETE policy on any table, because they cannot write tables at all (RPC ONLY RULE). Who may change what is decided by the staff permission check inside each function, never by a policy.
      (Replaced: an older version gave logins INSERT, UPDATE and DELETE policies, so any staff login could change any row of its own business directly, with no function, no permission check and no Log row.)
- Trigger Bypass: Database triggers and background cron jobs run with privileged access (`SECURITY DEFINER` on helper functions, or database owner on procedures like `run_daily_jobs`) for reconciliations and snapshot calculations. The job runner calls each check once per business (p_id_business), and each run reads and writes only that business (BUSINESS ISOLATION RULE). These jobs are never granted to logins (RPC ONLY RULE). Why: a staff login that could call `fn_reconcile_fix` with another business's id would make it write to that business.


#############################################################################
        Daily Reconciliation Functions & Cron Jobs
#############################################################################
- Purpose: Automated background safety net to reconcile cached caches, item counts, and financial balances against the immutable source-of-truth ledgers in case a trigger function fails or race conditions occur.
- FULL RECOUNT RULE (closed decision): every night the check recalculates EVERYTHING of the business from its source rows: every batch, every product, every bill, every invoice, every customer debt, every supplier summary and every drawer, of the whole history, never only what changed that day. Not one cache value is left unchecked, however small.
  Why: a list of "what changed today" can always miss a kind of change. Example: a bill's 10% discount (created yesterday) is removed today, the trigger fails and final_total stays 90,000 instead of 100,000; the discount row was deleted, not created, so a "rows created today" check never looked at that bill, it closed at 90,000 and 10,000 was never collected. Recounting everything cannot miss it. Cost: even after years (about 200,000 bills and 1,000,000 lines for a busy restaurant) each recount is one grouped query per table, a few seconds to minutes after midnight, with each bill, invoice or batch fixed in its own short transaction, so staff working at that hour are never held up.
  (Replaced: section 4 checked only bills and invoices with a row created that day, and section 1 only batches created or moved that day, "so it stays fast".)
- RECOUNT UNDER LOCK RULE (closed decision): the grouped queries only FIND the rows that may be wrong; they never decide a fix. Each fix (one batch, product, bill, invoice, customer debt, supplier summary or drawer row) is its own short transaction that:
    1. takes the business lock (pg_advisory_xact_lock(id_business), as fn_block_on_lockdown does) and then locks that one row FOR UPDATE (LOCK BEFORE READ);
    2. recounts that one row from its source rows again, inside the lock;
    3. writes, with its Log and system_error_log rows, only if the stored value still differs from this new count, and always resets `app.reconcile` before returning so trigger guards remain active for the rest of the transaction (0434).
  Why: the grouped count can take seconds to minutes, and with the MISSED NIGHT RULE it can run during service. A sale or payment saved between the count and the fix would be overwritten with the older number and reported as a "correction". Example: the mini-PC comes on at 09:00; the count reads table 3's bill at 50,000; at 09:00:20 a 15,000 breakfast tray is added (bill 65,000, correct); at 09:00:40 the fix wrote 50,000 back, the customer paid 50,000 and 15,000 was lost. Under the lock, the fix recounts 65,000, finds no difference and changes nothing. Cost: only the rows the count found are recounted, normally none or a handful, and each fix holds the business for a few milliseconds.
- Execution Frequency: Runs once a night per business, after its local midnight (Business.timezone, fn_business_today). The pg_cron job (cloud) or the shop PC's hourly job (hybrid, shop-pc/server/src/database/hourly.ts, also at every start of the program) runs every hour; it runs a business whose daily_job_run.last_day is before yesterday (MISSED NIGHT RULE). One step runs every hour for each business, whatever its last_day: closed bills' lines are marked printed after 7:00 (PRINT TICKET RULE, PRINTED BY 7 AM).
  Why: one fixed server time would be 3am for one business and the middle of the evening rush for another, and "yesterday" would be a different day for each.
- MISSED NIGHT RULE (closed decision): a night the server was off is made up as soon as it is back; no day and no month is ever skipped.
  - Each hourly run, per business: lock its daily_job_run row FOR UPDATE SKIP LOCKED (another run still busy with this business → skip it this hour), read last_day (LOCK BEFORE READ). A last_day in the future (greater than yesterday, e.g. from a shop PC that booted ahead of real time before its clock was corrected, 0445) is clamped back to yesterday − 1 so recounts and monthly snapshots never stall until real time catches up. On a hybrid shop PC, `hourly.ts` also waits until `clock.trusted()` is true (the cloud securely confirmed the PC's OS clock within 5 minutes of real time) before running `run_daily_jobs` or `cleanup_sync_queue`, so a fast clock at boot never freezes wrong/future monthly snapshots or deletes 30-day sync history early. If last_day is before yesterday: run the full check once (sections 1–4 below, FULL RECOUNT RULE), then set last_day = yesterday. One run covers any number of missed nights, because it recounts everything. A run that fails keeps last_day where it was, is logged (error_source 'cron_job'), and is tried again the next hour.
  - ONE FAILURE STAYS ONE (0127): the job catches each failure itself, per step and per business (a find, a fix, the snapshot): the step is undone, logged as a critical 'cron_job' row for that business (its code, and the row for a fix), and the job goes on with that business's other fixes and then the next business. A business with a failure gets no snapshot (it would freeze a total the failed fix left wrong) and keeps last_day. On the local server a business that is switching to cloud or was replaced is skipped, not failed: its writes are refused (SYNC BARRIER), and the cloud runs it once the switch ends.
    Why: the job runs every business one after another. Before 0127 one error at Riva ended the whole run: Adam's café after her got no recount, no monthly snapshot and no cleanup, every hour, and nothing was logged.
  - Then the monthly snapshots: every finished month since the Business was created that has no monthly_business_summary_snapshot row yet is made (Periodic Data Snapshots). A month that already has its rows is never made again (Locked Periods).
  - No daily_job_run row yet (a new business, a new local server): the row is created with last_day = the day before yesterday, so the first hourly run after midnight runs the check.
  - A late check is as good as an on-time one: it recounts everything as it is now. The snapshot counts only rows created before midnight on the 1st; it is a close estimate, not an exact figure (owner's decision): a late snapshot's supplier debt can include a later change to an old invoice (goods, returns, a discount or a corrected batch on an invoice of that month).
  Why: the job used to run a business only in the hour just after its local midnight. In hybrid mode it runs on the local mini-PC, so a PC that was off in that hour (switched off at closing, a power cut) lost that night for good. Example: Riva's mini-PC is off from 23:30 on 31 October to 08:00 on 1 November. October's snapshot was never made (monthly_business_summary_snapshot had no October row, and the year's figures, the sum of 12 months, missed October), and that night's check never ran. Now the first run after the PC is back (09:00 on 1 November) runs the check and makes October's snapshot.
  Mode switch: the job runs only on the source of truth (Where it runs, below), with that server's own daily_job_run row. A business that switches back to cloud after months in hybrid finds the cloud's old last_day; that only means the next hourly run checks it, which is harmless (the data is complete there, so the check finds nothing to fix).
- Where it runs: only on the source of truth of each business. The local server runs it for its own (hybrid) business. The cloud runs it only for businesses with sync_type = 'cloud' and skips hybrid businesses, whose corrections reach the cloud through normal sync. The same applies to every cron job that writes data (snapshots included).
- Error Handling & Logging: Reconciliation functions must run inside explicit transactions, record every correction in BOTH places (a `Log` row with id_staff and id_customer NULL = the system, as the row's change history; and a `system_error_log` row with error_source 'reconciliation', as the developer's alert, see the alerting section below), return a summary of what they corrected on success, and RAISE on failure (ERROR LAYERS RULE: the { status, message, data } format is added by the server, not by the function).


-----------------------------------------------------------------------------
        1. Product Inventory Reconciliation (`product` & `product_finish`)
-----------------------------------------------------------------------------
- Implemented in: `fn_reconcile_truth` / `fn_reconcile_find` / `fn_reconcile_fix` (kinds `'batch'` and `'product'`, driven by `run_daily_jobs`)
- Logic:
    - First recounts EVERY batch of the business (FULL RECOUNT RULE): true item_left = quantity − COALESCE(SUM(product_finish_movement.quantity), 0)
      of the batch (a batch with no movement holds its whole quantity). A different stored product_finish.item_left is overwritten, with a Log row and a
      system_error_log row. Why first: the product total below adds up the batches' own
      numbers, so a wrong batch would otherwise pass as true. Example: 24 cans came in and
      21 were sold, but the batch shows 5 left; the system would sell 2 cans that do not
      exist, and the product check alone would never notice. The batch's product is counted again in the same transaction
      (0347), never moved by the batch's change. Why: a product already right went below 0 and the fix failed for an hour.
    - Calculates true stock as COALESCE(SUM(`item_left`), 0) across all batches in `product_finish` (0 for a product with no batch, the same as fn_product_apply_item_left keeps it), expired ones too (EXPIRED STOCK RULE), for each product of this business (every query WHERE id_business = p_id_business, BUSINESS ISOLATION RULE).
    - Overwrites `product.item_left` with the calculated true sum.
    - If a discrepancy is detected between `product.item_left` and the ledger sum, writes a `Log` row and a `system_error_log` row detailing the correction.

-----------------------------------------------------------------------------
        2. Business Summary Cache Reconciliation (`business_summary` & `business_customer`)
-----------------------------------------------------------------------------
- Implemented in: `fn_reconcile_truth` / `fn_reconcile_find` / `fn_reconcile_fix` (kinds `'customer'` and `'summary'`, driven by `run_daily_jobs`)
- It sets app.reconcile = 'on' for its own transaction only (set_config(..., true)), so the
  drawer guard (trg_business_summary_no_negative_balance) lets it save the true balance even
  when that is below 0.
- Logic:
    - Rebuilds financial cache values by querying the four source-of-truth money ledgers (`reservation_transaction`, `invoice_transaction`, `add_take_money`, `expenditure`):
        - Recalculates total balance, outstanding business debt, and customer debt totals from immutable ledgers.
        - Updates one business_summary row per (id_business, id_currency)
  Every SUM below is for this business only: WHERE id_business = p_id_business AND ...
  (BUSINESS ISOLATION RULE). C is one of this business's currencies.
  balance =COALESCE(SUM(reservation_transaction.amount), 0) WHERE type IN ('payment','refund','debt_payment','tip','overpayment') AND payment_method = 'cash' AND id_currency = C
          + COALESCE(SUM(add_take_money.amount), 0) WHERE payment_method = 'cash' AND id_currency = C
          - COALESCE(SUM(expenditure.amount), 0) WHERE payment_method = 'cash' AND id_currency = C
          - COALESCE(SUM(invoice_transaction.amount), 0) WHERE type IN ('payment','refund') AND payment_method = 'cash' AND id_currency = C
  debt = COALESCE(SUM(business_supplier_summary.total_due), 0) WHERE id_currency = C
  tips = COALESCE(SUM(reservation_transaction.amount), 0) WHERE type = 'tip' AND id_currency = C
       + COALESCE(SUM(add_take_money.amount), 0) WHERE is_tip_payout = true AND id_currency = C
  customer_debt (base-currency row only; 0 on every other row)
               = COALESCE(SUM(reservation_transaction.amount_in_base_currency), 0) WHERE type = 'debt'
               - COALESCE(SUM(reservation_transaction.amount_in_base_currency), 0) WHERE type IN ('debt_payment','debt_write_off')
                 (all currencies of this business)
  business_customer.debt (each customer of this business, DEBT RULE)
               = their 'debt' rows - their 'debt_payment' and 'debt_write_off' rows
                 (amount_in_base_currency)
  -- must count exactly the rows whose deltas fn_business_summary_recompute adds (same
  -- types, methods and signs). debt_payment is stored positive, so it is SUBTRACTED,
  -- never added.
  -- Why the same rows: if the two differ, the nightly job "corrects" the trigger's right
  -- numbers into wrong ones every night.

-----------------------------------------------------------------------------
        3. Supplier Summary Reconciliation (`business_supplier_summary`)
-----------------------------------------------------------------------------
- Implemented in: `fn_reconcile_truth` / `fn_reconcile_find` / `fn_reconcile_fix` (kind `'supplier_summary'`, driven by `run_daily_jobs`)
- Logic:
    - Recalculates BOTH columns per supplier per currency of this business (every SUM
      WHERE id_business = p_id_business, BUSINESS ISOLATION RULE), using exactly
      the formulas in fn_supplier_summary_recompute:
        total_due      = SUM(Invoice.final_total - Invoice.amount_paid)
        total_due_base = SUM(Invoice.final_total_base - Invoice.amount_paid_base)
                         (INVOICE SETTLEMENT RULE)
    - Updates BOTH business_supplier_summary.total_due AND total_due_base.
    - RUN ORDER (`run_daily_jobs`): `'batch'`, `'product'`, `'bill'`, `'invoice'`,
      `'supplier_summary'`, `'customer'`, THEN `'summary'`.
      business_summary.debt reads total_due, so the supplier
      summaries must be correct before it is rebuilt; total_due reads the invoices, so the
      invoices must be correct before that.

-----------------------------------------------------------------------------
        4. Bill and Invoice Reconciliation (`Reservation` & `Invoice`)
-----------------------------------------------------------------------------
- Implemented in: `fn_reconcile_truth` / `fn_reconcile_find` / `fn_reconcile_fix` (kinds `'bill'` and `'invoice'`, driven by `run_daily_jobs`)
- Logic (EVERY bill and EVERY invoice of the business, open or closed, FULL RECOUNT RULE;
  every query WHERE id_business = p_id_business, BUSINESS ISOLATION RULE):
    - Every bill: recounts total, final_total, profit and final_profit from their
      lines and discount (total = COALESCE(SUM(ROUND(quantity * price_sell)), 0) and
      cost = COALESCE(SUM(ROUND(quantity * price_buy)), 0) over the active lines, each line
      rounded on its own exactly as fn_reservation_apply_line adds it; then
      fn_reservation_recompute_discount's formula), and paid from their payment rows (the
      formula of fn_reservation_recompute_paid), and checks is_paid (= final_total − paid
      <= 0). A wrong is_paid is never written by the check itself: it touches the row
      (UPDATE ... SET paid = paid), so its only writer, fn_reservation_set_is_paid, sets it.
      Why each line rounded on its own and COALESCE: the trigger adds one rounded line at a
      time and a bill with no active line is 0; a recount that rounded the whole sum once, or
      gave an empty value, would "correct" right totals every night and raise false alerts.
    - Every invoice: recounts total, total_base, final_total, final_total_base, amount_paid
      and amount_paid_base, and checks is_paid the same way (touching the row, so
      fn_invoice_set_is_paid sets it) (total = each batch's total_cost minus ROUND(net units returned
      × total_cost ÷ quantity), total_base = each batch and each return rounded on its own with
      cost_base, 0 with none, exactly as fn_invoice_apply_stock adds them; then the formulas of
      fn_invoice_recompute_final_total and fn_invoice_recompute_amount_paid).
    - Any stored value that differs is overwritten, with a Log row and a system_error_log
      row, like the other reconciliations. Each bill is checked in its own transaction, recounted
      again under its lock first (RECOUNT UNDER LOCK RULE): if
      the true numbers would leave a closed bill unbalanced (CLOSED BILL BALANCE RULE),
      nothing is changed for that bill and a critical alert names it, because a person must
      look at it.
    Why: these totals are kept by triggers and were never re-checked, so a trigger bug would
    leave a wrong number forever. Example: a bill's dishes add up to 55,000 IQD but its total
    was saved as 50,000; the customer pays 50,000 and the business silently loses 5,000.



#############################################################################
        Periodic Data Snapshots & Archival Strategy
#############################################################################
- Purpose: keep one pre-calculated summary per month (monthly_business_summary_snapshot) so dashboards load instantly without adding up the whole ledger.
- Only MONTHLY snapshots exist. (Weekly and yearly snapshots were removed by the owner; a year's figures are the sum of its 12 monthly snapshots.)
- Execution: generated for the month that just ended by the first hourly run after midnight on the 1st, in each business's own time zone (Business.timezone), by the same hourly job as the daily reconciliation; a month missed because the server was off is made by the first run after it is back (MISSED NIGHT RULE). Why the time zone: otherwise sales just after local midnight land in the wrong month.
- How it is calculated: from the ledger rows created BEFORE local midnight on the 1st (the month boundary), never by copying the live business_summary when the job happens to run. balance, tips and customer_debt use the `summary` formulas of `fn_reconcile_truth` (via `make_monthly_snapshots`) limited to created_at < boundary; debt (supplier) uses the invoices and supplier payments created before the boundary.
  Why: the job runs some time after midnight, and the live totals already include what happened since. Example: the drawer holds 1,200,000 IQD at 23:59 on 31 October; a table pays 85,000 cash at 00:20; a copy taken at 00:45 would save 1,285,000 as October's closing figure, and the locked month would stay wrong for good.
- Locked Periods: once a month's snapshot is generated, that month's figures are final. Any late correction is recorded in the current month's ledger, never by changing the old month.


#############################################################################
        Inventory Allocation & Batch Splitting Logic (FEFO / FIFO)
-----------------------------------------------------------------------------
- Purpose: Automatically allocate product order quantities across inventory batches (`product_finish`) to minimize waste and maintain precise traceability.

-----------------------------------------------------------------------------
        1. Allocation Strategy (FEFO / FIFO Rule)
-----------------------------------------------------------------------------
- Rule: When an order line item is processed against inventory:
    0. **Every batch counts, expired ones included.** The candidate pool is every
       batch of the product WHERE item_left > 0. A sale is never refused while the
       batches together hold enough (EXPIRED STOCK RULE).
       (Replaced: expired batches were never allocated, so a sale was refused as
       out of stock while the shelf still had units.)

    1. **FEFO (First-Expired, First-Out):** batches with an expiry_date come
       first, the one that expires soonest first; an already expired batch has
       the earliest date, so it goes first. Staff must write off expired goods as
       soon as the screen warns about them (EXPIRED STOCK RULE, STAFF DUTY).
    2. **FIFO (First-In, First-Out):** batches with no expiry_date come after,
       the one bought first first (created_at); batches with the same expiry_date
       also go by created_at.
       In SQL: ORDER BY expiry_date ASC NULLS LAST, created_at ASC, id ASC.

    INSUFFICIENT STOCK — HARD FAIL (decided):
      If the sum of item_left across all the product's batches (expired ones
      included) is less than the requested quantity, fn_place_order_line raises and the
      entire order line rolls back, with every other item of the same send (SEND ORDER RULE). The sum is COALESCE(SUM(item_left), 0): a product
      with no batch holding stock adds up to 0, so it is refused like any other.
      Why COALESCE: a SUM of no rows is empty, not 0, and "empty < 2" gives no answer, so
      the refusal would be skipped. Example: the last cola has been sold (product_finish.item_left
      0 on every batch, so no batch is counted) and a waiter orders 2 (reservation_order.quantity 2): available is
      0, and the line is refused with "only 0 left".

        RAISE EXCEPTION
          'insufficient stock for product %: requested %, available %',
          NEW.id_product, v_requested, v_available
          USING ERRCODE = 'check_violation', DETAIL = json_build_object('code','INSUFFICIENT_STOCK','table','product','id',NEW.id_product)::text,
                HINT    = 'Reduce the quantity, or add stock via a new
                          product_finish batch, then retry.';

      Example: customer orders 10 burgers. The batches have
      item_left = 3 (batch1) + 2 (batch2) = 5 available. Sum (5) <
      requested (10) → raise 'insufficient stock for product 7:
      requested 10, available 5'. No reservation_order row is inserted,
      no product_finish_movement row is inserted, no item_left is
      decremented. Staff either reduces the quantity to 5 or receives
      a new batch and retries.

      Why hard fail, not partial-fill, not negative stock:
        - A bill the business cannot fulfill is worse than no bill.
          The customer is still seated when the error appears, can
          adjust the order immediately, and is never surprised at
          delivery time by "sorry, we only had 5".
        - Allowing negative item_left hides the real stock level from
          the next cashier. The discrepancy only surfaces during the
          nightly reconciliation (`run_daily_jobs` / `fn_reconcile_find`) — by which point
          multiple customers have been sold phantom stock.
        - Partial-fill silently changes what the customer pays. A
          hard error is unambiguous; a silent partial line is not.

      Why this is enforced in the function, not by a trigger:
        - fn_place_order_line locks the product FOR UPDATE first, then every
          batch that already has stock, in id order. The availability
          check and the allocation happen under those locks — no other
          stock change of that product runs between the read and the insert,
          so a delivery cannot add a batch in the middle of the sale.
        - A trigger on product_finish_movement that re-checked the
          same invariant would need its own FOR UPDATE on the same
          product_finish row — a redundant lock on a lock already held
          by the same transaction. Zero additional safety.
        - Direct INSERT INTO product_finish_movement is already
          refused by the database: logins cannot write any table
          (RPC ONLY RULE). No bypass path to defend against.

      Prepared products (is_prepared = true):
        No stock check applies. product_prep rows are made to order —
        there is no item_left column, no batch to deplete. The finished
        products used to make them (chickpeas, oil) are taken out of stock
        by the end-of-day estimate, record_consumption, not per dish. The
        insufficient-stock check fires only when
        reservation_order.id_product_finish IS NOT NULL.

      Sibling functions (record_damage, record_consumption,
      record_return_to_supplier, record_write_off) work on the batch staff
      choose, never in FEFO order, and are refused when that batch does not
      hold enough (decided). Only sales use the FEFO/FIFO order. fn_product_finish_apply_movement refuses
      EVERY movement that would push a batch below zero, whichever function
      made it, so no function can get around it. Which batch each one takes
      from is defined in the required functions list (WRITE-FLOW RULE).
      (An older line here said "Not yet decided"; it was wrong.)

-----------------------------------------------------------------------------
        2. Automated Batch Splitting Logic
-----------------------------------------------------------------------------
- Scenario: A customer orders a quantity of 10 items (`quantity = 10`), but the primary batch matching the FEFO/FIFO rule only has 7 items left (`item_left = 7`).
- Action:
    - The database trigger or stock-allocation function automatically splits the single order request into **two distinct order records** in `reservation_order`:
        - **Order Part A:** Quantity = 7, linked explicitly to Batch #1 (`id_product_finish` points to Batch 1, `parent_order_id` = NULL — the parent).
        - **Order Part B:** Quantity = 3, linked to the next available batch in line (`id_product_finish` points to Batch 2, `parent_order_id` points at Order Part A's id).
        - For prepared products (is_prepared=true), the split function fills `id_product_prep` on each row instead of `id_product_finish`.
- Purpose: This granular batch tracking ensures that if an order is cancelled or modified (e.g., a customer ordered by mistake), the exact quantities are returned precisely to their respective original inventory batches without data corruption.

























##############################################################################################################################################################################################################
        Centralized System Error Logging & Alerting Framework.         SECURITY
##############################################################################################################################################################################################################
- Purpose: Capture unhandled database exceptions, background cron job failures, reconciliation mismatches, and third-party webhook errors in a dedicated, system-level table strictly isolated from tenant RLS visibility.
- WHO LOGS A FAILED ACTION (closed decision): the caller, AFTER the database has undone the failed action, in a new separate transaction. Never the trigger or function that fails.
    - Triggers and functions only RAISE (WRITE-FLOW RULE). They never write system_error_log in a transaction that is about to fail.
    - The local server (hybrid, every staff call goes through POST /rest/v1/rpc/<fn>; it calls log_system_error as its own role fasolya_local_server, 0155, local only) and the cloud API (cloud mode, and every customer action) catch every database error and call log_system_error with:
        id_business  (from the caller's login or device token; 0 for a customer-account action with no business),
        id_staff or id_customer (from the login, never from the app),
        table_name, record_id (from the guard's DETAIL JSON, ERROR LAYERS RULE),
        error_code (the DETAIL code, else the SQLSTATE), error_message,
        error_details = {"function": ..., "inputs": {...}} (never passwords, hashes or tokens, never customer chat payloads: p_ciphertext, p_iv, and any legacy p_body of send_chat_message are left out, CUSTOMER CHAT RULE, and never a phone, email or address, whatever the input is called (p_phone_number, p_booker_phone, p_delivery_phone, p_email, p_street, …), nor what staff typed in a search, since they find a customer by phone: CUSTOMER ACCOUNT DELETION RULE).
                        Why by meaning, not by a list of names: the shop PC hid only p_delivery_phone, so a booking refused because the table was taken sent the guest's phone to the developer's log. A test reads every text input a login may send and refuses one that is neither hidden nor listed as readable (shop-pc/server/src/cloud/errorlog.test.ts).
    - Customer actions that write (checkout, join_reservation, adding a phone or address) go through the cloud API (a Supabase Edge Function), not straight from the phone to the database. Reading (menu, own orders) can stay direct.
      Why: an error from a direct call goes straight back to the phone and nothing is logged, and the phone cannot be allowed to write the log itself, because anyone could flood it with fake errors.
    - ERROR FLOOD RULE (owner, 2026-12-22, 0396): log_system_error keeps at most 20 errors of one customer in an hour, whatever
      business their calls name, then one CUSTOMER_ERRORS_LIMIT row ('warning'), then none until older ones are an hour old. The
      customer API keeps at most about 2,000 characters of a failed call's inputs and 500 of its message (loggableInputs,
      loggableMessage: cloud/functions/customer-api/api.ts). Staff, jobs, sync and shop PCs are never limited: their id_customer
      is empty. The customer API itself passes on only a person's own login, one Supabase Auth gave out (personLogin, same
      file, 2026-12-22): a staff member's POS login or a shop PC's is refused with NO_PERMISSION before the database is asked.
      Why: such a login gets a new random id at every login, so this limit never counted it. Example: someone signs up a
      business, logs in at the till again and again, and sends 20 broken calls with each login. Which side an error came from is read from its row: id_staff, id_customer, or neither (the system itself).
      Why: any customer can make their own calls fail, a row is kept for good, and an unexpected one is 'critical' and sends an
      alert email. Example: a script sends 10,000 broken orders at night; in the morning the one real error, a restaurant that
      cannot save payments, is on page 500. Told to the owner: a real problem that one customer meets more than 20 times in an
      hour is kept 20 times.
    - Severity: errors raised by the business guards (ERRCODE check_violation, e.g. overpay, insufficient stock, closed bill) are normal mistakes the cashier can fix → 'info' (counted, no alert). Every other error means something unexpected, probably a bug → 'critical' (alerts the admin).
    - Cron jobs: a failed step is caught and logged the same way (error_source 'cron_job'); run_daily_jobs catches its own, per business (MISSED NIGHT RULE, ONE FAILURE STAYS ONE). Reconciliation corrections are not failures: their log row commits together with the correction, so they keep logging inside the job.
  Why: a transaction is all or nothing. A trigger that writes a log row and then raises loses the log row too, because the whole transaction is undone. Example: one exchange rate is missing, a payment trigger fails, the cashier sees an error and tries again, the log row is undone with the payment, and the admin never learns of it, while it fails every day. Logging from inside the database anyway needs an extension that opens a second connection (dblink / pg_background): more moving parts, and the caller already sees every error.
- Retention & Monitoring: Designed for platform administrators to audit background system health, inspect error stacks, and track discrepancy alerts.
- DEVELOPER ONLY (closed decision): system_error_log is for the developer, never for owners, staff or customers.
    - Neither app (staff or customer) has a screen for it, and no app role (staff, owner, customer, sync account except for its own pushes) has an RLS policy that can SELECT it. The developer reads it on the cloud with admin access.
    - Owners and staff see only the change history (Log) in the app: all of it with view_reports, otherwise only their own actions (LOG READ RULE).
    - Anything the owner must act on is shown to them in the app in its own way, never by reading this table: e.g. a lost product photo shows "photo lost, add it again" on that product (its product_img row has local_path NULL and is_uploaded = false), the sync login banner, the clock-drift warning, the stale-sync notification.
  Why: the rows hold technical details (function inputs, SQL errors, row ids of every business on the cloud) that mean nothing to an owner and must not leak between businesses; the owner needs a clear action, not an error log.

-----------------------------------------------------------------------------




-----------------------------------------------------------------------------
        SYSTEM ERROR LOG SYNC RULE (closed decision)
-----------------------------------------------------------------------------
- No second queue table. The rows with is_synced = false and origin = 'local' ARE the queue.
- A separate log worker (its own session, not the sync_queue worker) pushes them in counter order, 200 rows per call, so a stuck business sync never blocks the logs.
- The cloud inserts them, inside a cloud function that only the business's active local server may call (RPC ONLY RULE, ONE ACTIVE SERVER RULE), with ON CONFLICT DO NOTHING, so a repeated push is harmless. After the cloud confirms, the local worker sets is_synced = true. This table has no enqueue trigger, so that UPDATE queues nothing.
- A pushed row keeps its created_at (when it happened on the PC) and gets the cloud's own received_at (when it arrived, the column's default; 0387). The admin alert job reads received_at (ADMIN ALERT RULE point 6). Why: a PC offline for a day sends its rows late. Example: Riva's Friday 21:00 error arrives on Sunday at 10:00 and is still alerted.
- Rows with origin = 'cloud' are never pushed anywhere (the cloud never writes back).
- Gaps are checked per (id_business, origin) using counter.
- Every failure on a shop PC goes into this table, never only into a file on the PC (owner, 2026-12-03; shop-pc/server/src/tablets/guard.ts). Why: nobody opens that file. Example: a screen of Riva's failed all Friday evening, and the only trace was a line on her computer.
- They are sent for an unpaid business too (owner, 2026-12-03): they are the developer's, not a backup of the business's data (SUBSCRIPTION RULE). Example: an update breaks a screen at a shop that no longer pays; the developer fixes it before a paying shop meets it.
- THE NUMBERS CARRY ON (owner, 2026-12-02; 0202, 0203): the first copy does not bring this table, so a new or emptied shop PC (or one that only prints for a cloud business) numbers its errors from 1. When a row's id or counter is already another row's, the cloud saves nothing of that push and answers the highest id and counter it holds ("last"); the PC numbers its unsent rows after them (carry_on_system_errors), every later one too, and sends again. The same row sent twice (same id, counter, code and moment) is still only confirmed.
  Why: the cloud skipped such rows and answered "saved". Example: Riva's old PC had sent 300 errors; the new PC's first 300, its certificate warning among them, were never seen by the developer.
- Built (0166): the shop PC's log worker (shop-pc/server/src/cloud/logs.ts) with next_system_errors and mark_system_errors_synced,
  its own loop beside the sync worker, and on a cloud business's shop PC too (owner, 2026-12-02: its certificate not renewed,
  CERTIFICATE_NOT_RENEWED, must reach the developer there as well). Rows of no business (id_business 0) stay on the PC: the cloud takes only the business's own.

-----------------------------------------------------------------------------
        Logging Helper Function & Trigger Pattern
-----------------------------------------------------------------------------
- Function Name: `log_system_error(p_id_business bigint, p_source public.error_source, p_code text, p_message text, p_details jsonb, p_severity public.error_severity, p_table text DEFAULT NULL, p_record_id bigint DEFAULT NULL, p_id_staff bigint DEFAULT NULL, p_id_customer uuid DEFAULT NULL)`
- Logic:
    - Must never be called inside a transaction that is about to fail: the log row would be undone with it (see WHO LOGS A FAILED ACTION). It is called by the caller after a failure, or inside a job whose transaction commits (e.g. a reconciliation correction).
    - Runs with `SECURITY DEFINER` privileges to bypass RLS so system scripts and cron jobs can insert logs successfully. It is never granted to logins (RPC ONLY RULE): only the servers call it. Why: a login that could call it could flood the developer's log with fake alerts.
    - Automatically captures timestamps, assigns the gapless per-(origin, business) `counter`, and serializes context details into `error_details` (JSONB).
    - Critical rows are picked up on the cloud by `check_admin_alerts` (pg_cron every 5 minutes, 0385), which records them in `admin_alert` and wakes `cloud/functions/admin-alert-sender` to send email and push alerts (ADMIN ALERT RULE).

-----------------------------------------------------------------------------
        Reconciliation Mismatch Alerting Integration
-----------------------------------------------------------------------------
- Rule: Reconciliation jobs run only on the source of truth of each business (see "Where it runs" above). They never write to the cloud copy of a hybrid business: that copy can be hours behind while the local server is offline, so a "correction" there would be wrong, and any row it inserts would take an id the local server will use later. Whenever the daily reconciliation (`run_daily_jobs` → `fn_reconcile_find` / `fn_reconcile_fix`) detects a discrepancy between a cached summary or count and the source-of-truth ledger:
    1. It automatically corrects the discrepancy.
    2. It inserts a record into `system_error_log` with `error_source = 'reconciliation'` and `severity = 'warning'` or 'critical'.
    3. The `error_details` JSON payload stores both the expected ledger sum and the actual corrupted cache value for auditing.
    4. It also inserts a `Log` row for the corrected row (action 'update', details {field: {old_value, new_value}}, id_staff and id_customer NULL = the system).
    Why both: `Log` is the row's change history, which the owner sees in the app ("item_left changed from 18 to 17 by the system"); `system_error_log` is the developer's alert that something went wrong and was fixed. An older version named only one of them in each section.



#############################################################################
        DEPLOYMENT MODES
#############################################################################

THE INVARIANT — ONE SERVER PER BUSINESS

Every business owns exactly ONE server. Not one per tablet, not two
servers. That server holds the business's source of truth. Tablets,
phones, and the PWA are thin clients — they open connections to the
server, they never hold their own copy of the database, and they never
generate ids.

This is why (id_business, id) is safe even though `id` is an integer:
only that one server ever allocates `id`, so cross-terminal collisions
cannot exist. The cloud enforces it (ONE ACTIVE SERVER RULE, next).

ONE ACTIVE SERVER RULE (closed decision): the cloud keeps exactly one active local server per
business and refuses every other one.
  1. Each local server has its own id, the fingerprint of a secret only it can make (SHOP PC
     SECRET RULE, below; replaced 2026-12-03: a random id kept in a file). A staff member asks from it
     and it waits (SERVER APPROVAL RULE); when the owner approves it in pairing (CLAUDE.md
     section 2, Installation and pairing), the cloud stores that id in its
     business_sync.id_local_server, and the LOCAL START download copies it to
     the server's own business_sync. From then on this server is the active one, and any
     server paired before it is not. Pairing comes before the download, so an older server
     can no longer push while the new one downloads.
  2. Every call a local server makes to the cloud (apply_sync_batch and the other local
     server functions of the RPC ONLY RULE) carries its id. The cloud refuses a call whose id
     is not its business_sync.id_local_server with the code SERVER_REPLACED and writes
     nothing.
  3. A server that gets SERVER_REPLACED, or SERVER_NOT_ACTIVE when it renews its login, sets its own
     business_sync.is_replaced = true (mark_server_replaced, again at every look at the cloud until its database
     answers; 2026-12-03), and its sync worker stops. Why also at the renewal: a PC off for two days hears it there
     first; its database was never told and still took orders the cloud never got. fn_block_on_lockdown then rejects every write on it for good (code
     SERVER_REPLACED), and the local screens tell the owner: "This server was switched off
     (a newer server was approved, or the business went back to cloud). N changes on it
     never reached the cloud." with the UNSENT CHANGES screen
     listing exactly what they are (SWITCH FROM CLOUD TO HYBRID). Its database is never
     used again; to use that PC again, start a switch or reinstall it, which empties it
     first, after the UNSENT CHANGES warning (empty database,
     LOCAL START RULE).
  4. When another server is already active, the approve screen first warns: "This switches
     off the old server. Anything it has not sent yet will be lost. If you can, connect it
     to the internet first and let it finish."
     One thing is not lost (0375): a customer's online payment the old server took but never
     sent is given to the new server again (ONLINE PAYMENT GATEWAY RULE point 8, NEW SHOP PC
     TAKES AGAIN). Why: the customer's money is already in the business's provider account.
  In cloud mode (a local server only for printers) the same rule keeps one printer server.
  SERVER APPROVAL RULE (closed decision, owner, 2026-11-24): any active staff member, or the owner, logged in on a
  new shop PC asks for it to become the server (request_local_server). The PC only waits, in the cloud's
  business_sync.pending_local_server with who asked and when (pending_requested_by, pending_requested_at): it is not
  the server, every call it makes is refused (SERVER_REPLACED, point 2), and the current server keeps working. One
  request waits at a time; a new one replaces it. ONLY the owner answers: approve_local_server approves exactly the
  waiting PC the owner was shown (SERVER_NOT_PENDING otherwise: none waits, or a newer request replaced it), with the
  owner's email login (OWNER REAUTH RULE), and clears the request; reject_local_server says no, with any owner
  login, because it switches nothing off; disconnect_local_server (0409, owner 2026-12-25) disconnects the active
  shop PC in cloud mode (with no switch in progress), with the owner's email login, so the old PC loses access
  immediately. The table holds it too (DATABASE IS THE GATE RULE): on the cloud,
  trg_business_sync_server_guard lets id_local_server change only to the waiting PC or to none, and a CHECK keeps the
  three fields together and the waiting PC never the active one.
    Why: approving a PC switches the current one off for good, so only the owner may do it, but the owner should not
    have to be at the new PC. Example: Riva's cashier sets up the new mini-PC on Monday morning; Riva sees "Ali asked
    at 09:10" on her phone and approves it. And if Ali connects his own laptop at home instead, it only waits: the
    restaurant's PC keeps working and Riva rejects it.
    (Replaced: only the owner could start pairing, logged in on the new PC itself.)
  Built 2026-11-30 (0159): the owner sees the waiting PC, who asked and when, in Settings → General → Shop PC
  (get_local_server_status) and approves exactly that one; the approved PC then asks the signing function for its device
  and sync tokens with its secret (check_local_server, TOKEN SIGNING RULE b), every day, and a PC switched
  off gets none (shop-pc/server/src/start/pairing.ts).
  SHOP PC SECRET RULE (closed decision, owner, 2026-12-03; 0212, 0213): a shop PC proves who it is with a secret that never
  stays on the cloud and that no person ever sees.
    1. THE SECRET is made by the PC from its own key (TOKEN SIGNING RULE, the local key) and the moment its database was
       built, whenever it is needed; it is never written to a file. It goes to the cloud over https only, when the PC asks to
       become the server (request_local_server) and when it gets its daily logins (check_local_server, at every start too).
    2. THE CLOUD KEEPS ONLY ITS FINGERPRINT (fn_shop_pc_id: the first 16 bytes of its SHA-256): that is the PC's id, in
       business_sync.id_local_server and pending_local_server, in the Log and on the owner's screen. Nobody gets from the id
       back to the secret, so whoever reads the id can do nothing with it: not act as the PC, not ask for it.
    3. ONLY THE OWNER changes which fingerprint counts (approve_local_server, OWNER REAUTH RULE; the table's own guard,
       trg_business_sync_server_guard). Any other machine, with any staff login, only waits.
    4. ONE PC SERVES ONE BUSINESS (UNIQUE INDEX business_sync_id_local_server_key): the cloud finds the business by the secret
       alone. A PC that is already another business's server is refused when a second owner approves it (SERVER_ELSEWHERE).
    5. THE PC SAVES NO FILE ABOUT ITS BUSINESS. Hybrid: its own database says which business, and whether its copy is whole,
       half, moved back to the cloud or switched off (pairing.ts: ownDatabase). Cloud mode: it asks the cloud at every start.
       Its cloud logins are only in memory. So a cloud-mode PC restarted without internet does not know its business until
       the internet is back; it could do nothing without the cloud anyway.
    6. A NEW PC is what it becomes when its database is built again (TRYING HYBRID AGAIN, a reinstall) or its key file is
       lost: a new secret, and the owner approves it again. A copy of its database on another computer is not that PC
       (the key is not in it): it shows as switched off and takes no orders.
    Why: the id was the password. It stood in the Log, and the business's link name, the only other thing needed, is public.
    Example: Omar, who may read reports, copies the id from the Log, gets the shop PC's logins from his laptop at home, and
    sends made-up bills to the cloud as if they came from the restaurant. Now the id in the Log opens nothing.
    Why no file: one more copy of what the database already says can be damaged. Example: the power goes out while the file is
    being written; in the morning Riva's PC, with every bill in its database, says "Ask to use this PC".
    (Replaced: the PC's random id and its business's link name were enough, both kept in pairing.json.)
  Every approval leaves a record (0048): business_sync.server_approved_at, and in cloud mode a Log row with the old and
  the new server id (a hybrid business's Log on the cloud is read-only, SYNC LOCK GUARD). Mode-switch requests, going
  back to cloud and closing the business are recorded the same way. Why: pairing switches the shop's PC off; if someone
  with the owner's phone pairs their own laptop at 02:00, the morning must show when it happened.
  Why: two servers number new rows from the same point, so they create different rows with
  the same ids. Example: the internet is down and the old PC has bill 501, which the cloud
  does not have; a new PC downloads the cloud (bills up to 500) and also numbers its next
  bill 501. When the old PC reconnects, its bill 501 overwrites the new PC's bill 501 on the
  cloud, and its payments clash with the new PC's, so its sync gets stuck forever.

CLOUD FIRST RULE (closed decision, 2026-11-22): every business starts in cloud mode. The owner
sets everything up on the cloud first (menu, places, staff, currencies), sets the POS usernames and
passwords (the owner's own is required, LOCAL LOGIN RULE), and only then switches to hybrid (SWITCH
FROM CLOUD TO HYBRID) and starts using the local app.
  Why: in hybrid mode the cloud copy is read-only (SYNC LOCK GUARD), but sign-up runs on the
  cloud and creates the owner's staff row, the base currency and the drawer row. Example: Riva
  signs up as hybrid; the cloud refuses to create her owner row and her sign-up fails. Starting in
  cloud also means a new local server always starts from a full cloud copy (LOCAL START RULE).
  (Replaced: "every business chooses one of two modes at registration".)
The mode can be changed at any time by the owner (see SWITCH FROM CLOUD TO HYBRID and SYNC
BARRIER below). Changing modes is a deliberate
operation with an explicit lock, drain, and unlock — not a background
switch.

-----------------------------------------------------------------------------
SYNC QUEUE GUARD — strict, no exceptions (owner, 2026-12-06)
-----------------------------------------------------------------------------

Every table of every database is checked by a test against WHERE EACH TABLE EXISTS (sql/INDEX.md), so a
new table can never be forgotten by the sync queue:
  1. Every table in the database is in exactly one group of that list. A new table in no group fails.
  2. A table in group 1 (both, synced) has the sync queue trigger (a_sync_enqueue) on the shop PC and its
     read-only guard (trg_<table>_mirror_guard) on both servers. One without them fails. The trigger must copy every
     change: on, AFTER INSERT OR UPDATE OR DELETE, FOR EACH ROW, on every column, with no WHEN condition, calling
     fn_sync_enqueue (owner, 2026-12-19). Why: a trigger with the right name that skips changes passed by its name.
     Example: one made AFTER INSERT only; every price change stayed on the shop PC, and the queue still looked empty.
  3. A table outside group 1 has neither, and no table of the other server's group is created here.
  4. A table in groups 2 to 4 says on its line in the list why it is not synced, in brackets; the commit
     check (scripts/check-consistency.py) refuses a line without its reason.
  5. Every new table that both servers hold and the shop PC writes goes in group 1, with its trigger, in the same change
     that creates it (owner, 2026-12-19). The commit check (scripts/check-consistency.py) refuses, on every commit and
     with no database, a group 1 table whose trigger no 'RUNS ON: local' migration creates, or a later one drops.
     Why on every commit: the database test runs only with sql_test/run.sh, and GitHub's run of it can be out of minutes,
     so a commit could add a synced table the queue never copies. Why it matters: the queue is the only thing that copies
     the shop PC to the cloud; an empty queue must mean the cloud has everything.
  The test is in sql_test/70_sync.sql and runs on both servers (sql_test/run.sh hands it the list).
  Why: a table the queue forgets keeps its rows on the shop PC only. The queue looks empty, every sync
  looks done, and the rows are missing on the cloud, found only on the day the business moves back to
  the cloud or a new shop PC is set up. Since 2026-12-19 nothing counts the tables against the cloud (SYNC HEALTH
  RULE, SYNC BARRIER step 4), so this guard is what notices it. Example: the printer table (0208) without its trigger; Riva's new
  shop PC copies the business from the cloud and knows no printer, so the kitchen gets no tickets.
  Why the reason on the line: putting a new table in "not synced" only to make the test pass would leave
  it on one server for good; a written reason makes that a choice someone made.

SYNC RULES — non-negotiable, read before changing anything
-----------------------------------------------------------------------------

These rules are the foundation of the entire sync design. Every section
below assumes them. If a design decision ever contradicts one of them,
stop and ask the owner (CLAUDE.md section 0). They are the foundation, so
normally the design changes, not the rule.

RULE 1 — EXACTLY ONE SOURCE OF TRUTH AT ANY MOMENT.

  Mode A (hybrid) → local PostgreSQL is the source of truth.
  Mode B (cloud)  → cloud PostgreSQL is the source of truth.

  At any given second, exactly one of these is THE writer. There is
  never a moment where both are sources of truth. The owner can switch
  the mode at any time, but the switch itself is an explicit migration
  operation (see SYNC BARRIER): the current source is locked, its
  data is drained to the destination, and only then does the
  destination become the new source. During normal operation, no
  migration is running.

RULE 2 — ONLY THE SOURCE OF TRUTH IS WRITABLE.

  The source-of-truth DB accepts INSERT / UPDATE / DELETE from the app.
  The mirror DB accepts NOTHING from the app. It only receives rows
  pushed by the sync pipeline (local → cloud via sync_queue).

  Nobody — not the app, not a staff member, not an admin console, not
  a background script — writes to the mirror directly. The mirror is
  populated exclusively by sync.

  Consequence: two independent writes to the same logical row on two
  different DBs CANNOT happen. There is no concurrent-write scenario
  to defend against. This is why sync has no merge logic, no conflict
  resolution, no last-writer-wins rule.

SYNC CREDENTIAL RULE (closed decision, do not re-open as an issue): the local server pushes to the cloud as the logged-in business account (a dedicated sync account of that business, not a staff login), and NEVER holds the Supabase service role key, the secret key, the key that signs cloud logins or the database owner password. The account's JWT carries the id_business claim; it is signed at pairing by the cloud's signing function, the only holder of that key (TOKEN SIGNING RULE). Like every login, the sync account cannot write a table directly (RPC ONLY RULE). Because a sync push must save rows with the cloud's triggers skipping (see SYNC PUSH SESSION RULE), which only the owner role of apply_sync_batch() can make happen, pushes go through the cloud function apply_sync_batch(), which runs as SECURITY DEFINER and refuses every login that is not a sync account. RLS does not apply inside that function, so it checks every row itself, once for the whole batch, before it writes anything (SYNC PUSH CHECK, next). (Replaced: an older version also gave sync accounts INSERT and UPDATE policies on every synced table, which let the sync login write tables directly.) A dedicated sync account is used so that changes to staff permissions never break sync. Revoking that account stops sync for that business only. When the cloud rejects the sync account's token (expired or revoked), the shop PC asks the signing function for new tokens by itself with its secret (SHOP PC SECRET RULE) and tries again every minute; its setup page shows CLOUD_LOGIN_REFUSED ("This PC is reconnecting to the cloud") meanwhile, and a PC that was switched off hears SERVER_REPLACED (ONE ACTIVE SERVER RULE). Nobody logs in again. Why the local screen: both syncs (sync_queue and system_error_log) use this same login, so an error log about it can never reach the cloud. (Replaced 2026-12-14: a "Cloud sync needs you to log in again" banner, which was never built once tokens renewed themselves.) Tested on the hosted dev database (2026-11-22): the function cannot set session_replication_role there, so the triggers skip through app.sync_push instead (SYNC PUSH SESSION RULE).

SYNC PUSH CHECK (closed decision): apply_sync_batch trusts nothing written inside the request. The business is read only from the sync account's JWT (its id_business claim). Then, for every row of the batch:
  1. THE TABLE: only a table of group 1, BOTH, SYNCED (WHERE EACH TABLE EXISTS) is accepted. The function knows one by the SYNC LOCK GUARD trigger: a table is in group 1 exactly when it has trg_<table>_mirror_guard on the cloud (read from pg_trigger), so there is no second list to keep up to date. A row for any other table (Business, business_sync, Customer, customer_contact, customer_location, join_table, reservation_order_pending, the customer chat tables, ...) is dropped: nothing is written for it, and the rest of the batch goes on. Each dropped row is noted in system_error_log (error_source 'sync', error_code 'SYNC_TABLE_REFUSED', severity 'critical', with the table name and the record id), inside the same committing transaction. A real local server never queues such a row (its enqueue trigger is only on group 1), so a dropped row always means a forged request or a bug.
  2. THE BUSINESS: the row's id_business must be PRESENT and EQUAL to the JWT's id_business. Missing or different → the whole batch is rejected with DETAIL code SYNC_WRONG_BUSINESS and nothing is written. Every group-1 table has id_business (PRIMARY KEY RULE FOR SYNC, point 2), so every accepted row has one to compare.
  Why: pushes run with triggers off, so this function is the only gate between a local PC and the cloud, and the request is text that anyone holding the sync account's login can write. The older check compared only "the row's id_business = the JWT's", which a row with no id_business column passes, and it never asked which table a row was for. Example: Omar copies the sync login from Riva's mini-PC (business 7) and sends {"table_name":"business","payload":{"id":42,"closed_at":"2026-11-21"}} from his laptop: Adam's café (business 42) would be closed. Or he sends a join_table row "customer Sara sat at Riva's table 1": the Customer RLS policy would then let Riva's staff read Sara's name and email. With this check both rows are dropped and logged, and a row labelled with another business stops the whole batch.
  Why reject the batch for a wrong business but only drop a wrong table: a wrong business label on a group-1 row could be a bug in the local server's own data, so the batch stops and the row shows up as stuck (FAILING ROW, SYNC_STUCK_ROWS) instead of being saved under the wrong business; a row for a table that never syncs has no valid place on the cloud at all, so dropping it loses nothing and keeps the business's real sync moving.

SYNC BATCH RULE (closed decision): the sync worker wakes up when a new row is queued (LISTEN/NOTIFY) and also on a 30 second timer. It sends up to 200 queued rows per call, ordered by queue id. After a batch succeeds, it sends the next batch straight away, without waiting for the timer, until no row is due (the queue is empty, or the oldest row is waiting for its retry time); only then does it go back to sleep. Why: after an internet outage thousands of rows can be waiting. With one batch per 30 seconds, 100,000 rows would take about 4 hours, and during that time the cloud dashboard and customer app show old data and the stale-queue alert fires although nothing is wrong. Back to back, they take minutes. Batches stay at 200 rows so each cloud transaction stays short. The worker waits up to 60 seconds for the answer to a batch (owner, 2026-12-02; the copy's pages and the error rows too), not the 8 seconds a waiting tablet gets. Why: on weak internet that needs 12 seconds for a batch, 8 seconds cut off every try, and nothing ever reached the cloud. Stopping the PC drops a batch under way: it goes again at the next start, and no row counts as failed. Before each batch the worker checks the cloud's position (SYNC POSITION RULE).
  ORDER: the worker always starts from the OLDEST unfinished row of the business ('pending' or 'in_progress'). If that row's next_attempt_at is still in the future, the worker waits; it never skips ahead to a later row. The batch is that row plus the rows right after it. Why: every change to a row is queued as a full copy of that row. If a newer copy were applied first and an older one second, the cloud would go back in time, e.g. a closed bill would become open again.
  FAILING ROW: apply_sync_batch() keeps the sync_queue id of the row it is applying in a variable. Its single error handler (EXCEPTION WHEN OTHERS around the whole batch) re-raises the error with that queue id, the SQLSTATE and the message in the error detail. The worker then:
    1. updates ONLY that row: attempts + 1, last_error, next_attempt_at (RETRY RULE). The other rows are not touched.
    2. if the failing row was not the first of the batch, immediately resends the rows before it as their own batch. They succeed, and the failing row becomes the oldest pending row, so the rows after it wait behind it (ORDER rule).
  Why: the batch is all or nothing, so one bad row (e.g. row 157 of 200) undoes all 200. Without the queue id, the worker cannot tell which row failed: all 200 would get the same error and the SYNC_STUCK_ROWS alert would point at row 1, which is fine, and rows 1–156 would never reach the cloud although nothing is wrong with them. One error handler for the whole batch is used instead of one per row because a per-row handler opens a sub-transaction for every row, which is slower.
  A failure at COMMIT (after every row was applied) cannot be blamed on one row and is still logged as SYNC_COMMIT_LOOP.
  Built 2026-11-30 (shop-pc/server/src/cloud/sync.ts, 0161): the worker reads its batch with next_sync_batch, marks it done with
  finish_sync_rows, and marks the failing row with fail_sync_row (the program's own role; no login may call them).
  SAVED THERE, NOT MARKED HERE (owner, 2026-12-07): only a batch the cloud did not save marks a row with fail_sync_row. When the
  cloud saved the batch but finish_sync_rows fails on this PC (its database slow or restarting), no row is counted as failed:
  the round ends as this PC's own fault (PROGRAM_ERROR), and the rows go again at the next round; the cloud already has them,
  so it skips them (SYNC POSITION RULE point 3, 0263) and nothing changes there. Why: it was taken for the cloud refusing the batch's first row. Example: Riva's PC was busy for a
  moment after table 7's payment reached the cloud; the log said "row 812 refused", and each repeat made that row wait longer.
  TOO HEAVY FOR THE CLOUD'S TIME (owner, 2026-12-10): the cloud stops a call after its time limit (Postgres 57014, statement
  timeout). PL/pgSQL's WHEN OTHERS cannot catch it, so the answer names no row. The same holds when the shop PC's own wait for a
  batch (60 seconds) runs out while the line is open but the answer is not all in: weak internet too slow for 200 rows. A line
  that never opens (no internet: the name not found, the connection refused or never made) is not this, and only waits for its
  retry. Example: 200 changes after an outage on a line of 6 KB a second need 70 seconds; cut off at 60 each time, they never
  arrived. Only on those two answers the worker halves the batch
  (200, 100, 50, ... down to 1 row) and sends it again at once; no row is marked with fail_sync_row, since nothing in them was
  wrong. Once the last row of the batch that was too heavy has reached the cloud, batches are 200 again. One row alone still
  too heavy is marked like a refused row (RETRY RULE), and the SYNC_STUCK_ROWS alert points at it. Any other failure never
  halves a batch. Why: the same 200 rows were sent again and cut off again, forever. Example: after a 3-hour outage, 200 heavy
  changes take 9 seconds and the cloud allows 8; without halving, nothing reaches the cloud again.
  Built (shop-pc/server/src/cloud/sync.ts; cloud.ts marks the answer timedOut and keeps its code CLOUD_UNREACHABLE).
  ONE WORKER: the worker holds pg_try_advisory_lock(1, id_business::integer) (a session lock, two-number name, see LOCK NAMES) for as long as it runs. A worker that cannot get the lock sends nothing and tries again every 2 seconds; it never gives up, and once the lock was held by another connection for a minute the developer is told (PROGRAM_ERROR, once an hour). The lock lives only as long as its connection: when that connection is lost (PostgreSQL restarting for its fixes, a crash), the worker takes the lock again every 2 seconds until the database answers and the lock is free. Why: without it a restart of the database stopped the shop PC program, or left a worker running with no lock, free to meet a second one. Why never give up: the lock may be the worker's own old connection, still closing. Example: the connection drops for a moment, the worker asks again before PostgreSQL has let the old lock go, and ended for good; Riva sold for days and no bill reached the cloud. (Replaced 2026-12-04: a worker that found the lock taken exited.)
  Why a two-number name and not pg_try_advisory_lock(id_business): Postgres treats locks with the same name as one lock, and every staff write takes pg_advisory_xact_lock(id_business) (fn_block_on_lockdown). A worker holding that same name for as long as it runs would make every sale, payment and order wait until the worker stops, so the business would freeze. A two-number name never clashes with a one-number name. Only the worker holding the lock may reset 'in_progress' rows to 'pending'. This stops two workers from pushing the same rows and the slower one writing old copies over newer ones. apply_sync_batch() applies them one row at a time in that same order inside a single transaction (all or nothing). It never groups rows by table or removes repeated versions of the same row, because the exact order must be kept. The table and business checks (SYNC PUSH CHECK) are done once for the whole batch before any row is written. In the same check, the batch is rejected if the cloud's Business.sync_type for this business is not 'hybrid': after a switch to cloud, a late push from the old local server must never overwrite rows the cloud has written since. It is also rejected with SERVER_REPLACED when the batch's server id is not the cloud's business_sync.id_local_server (ONE ACTIVE SERVER RULE).

RULE 3 — THE MIRROR MIRRORS IT NEVER DISAGREES. SYNC PUSH SESSION RULE: every sync push saves its rows with the cloud's triggers skipping, for that push's transaction only (app.sync_push = on, below; 0033/0034).
Triggers stay installed on the cloud and still run for normal cloud writes, such as customer orders or Mode B. Two kinds of cloud triggers also run during a push: the immutability guards, and trg_reservation_discharge_joins (created ENABLE ALWAYS), which cleans up the cloud-only rows of a bill that arrives closed (BILL CLOSED CLEANUP RULE). The cloud saves exactly the row values the local server sent, including calculated columns, because every row changed by a trigger on the local server also gets its own sync_queue entry.
The cloud never recalculates, never adds its own history, log or movement rows, and never assigns its own invoice numbers or timestamps during a sync push. How: apply_sync_batch() sets app.sync_push = on for its own transaction, and every trigger of group 1 except the immutability guards and trg_reservation_discharge_joins (BILL CLOSED CLEANUP RULE) skips while app.sync_push = on AND current_user is fasolya_sync_apply, the owner role of apply_sync_batch(). The check is in each trigger's WHEN clause, because inside the trigger functions (SECURITY DEFINER, owned by fasolya_api) current_user is always fasolya_api. Why the role check: a session can set app.sync_push itself; without it, anyone who sets it would skip every business rule. apply_sync_batch() therefore has an owner role of its own that owns no other function (RPC ONLY RULE, step 5). Why not session_replication_role (the first design): hosted Supabase refuses to let fasolya_sync_apply set it (tested on the dev project, 2026-11-22), so every push failed. Foreign keys stay checked during a push; the queue sends rows in commit order, so a parent always arrives before its child. Table rules (CHECKs) stay checked too, with the sync account's rights: every function a table rule, default or index calls is granted to fasolya_sync_apply (fn_name_valid, fn_description_ok: 0373). Why: without that right the cloud refused every pushed menu and product row (permission denied, SYNC_ROW_FAILED) and the queue stopped behind it. Example: Riva renamed "Cola" on her shop PC, and nothing after it reached the cloud. A test checks every such function (attack Q14). (Replaced: triggers turned off with session_replication_role = replica.)

  The mirror holds whatever the source-of-truth DB pushed. When a row
  arrives at the mirror, it was already validated by every constraint
  and trigger on the source side. The mirror accepts it because the
  mirror has the exact same schema, exact same constraints, exact same triggers installed but not fired during sync pushes, see SYNC PUSH SESSION RULE above — it cannot reject what the source already accepted.

  Therefore, in steady-state operation, a sync push CANNOT fail on (a batch sent again after a lost reply included, since
  the cloud skips the rows it already saved: SYNC POSITION RULE point 3):
    - FK violations     (the parent was already pushed in a smaller id;
                         see sync_queue.id ORDER GUARANTEE, SYNC BATCH RULE, ORDER, and
                         ENQUEUE FIRST RULE)
    - UNIQUE violations (same value accepted locally, same value here)
    - CHECK violations  (same value accepted locally, same value here)
    - NOT NULL          (same)
    - any business-logic trigger RAISE (same)

  These failures would require the mirror to reject a row the source
  already accepted under identical rules. That is not possible unless
  the schema or constraints have diverged — see RULE 4.

  BAD ROWS NEVER ENTER THE QUEUE (closed decision, do not re-open as
  an issue): the enqueue trigger runs in the same transaction as the
  source write. If the local database rejects a row (constraint,
  trigger, check), the write rolls back and nothing is queued. A row
  in sync_queue was therefore already accepted by the local database
  and is valid by definition. Since sync pushes skip triggers (see
  SYNC PUSH SESSION RULE) and the cloud schema is always the same or
  newer than local (see SCHEMA DEPLOYMENT RULE), the only reasons a
  push can fail are infrastructure ones: network, disk, credentials.
  A row that still fails (a real software bug) is retried forever, see
  RETRY RULE below.

RULE 4 — THE CLOUD SCHEMA IS ALWAYS THE SAME AS OR NEWER THAN ANY LOCAL SERVER. NEVER OLDER.

  Schema changes are additive only (new columns, new tables, new
  optional indexes). Every change runs on the CLOUD FIRST; each local
  server runs it later, when it updates (SCHEMA DEPLOYMENT RULE below).
  A local server that is offline or not updated yet can be hours or
  days behind. Once every server has updated, they are identical again.

  Consequence: there is never a "the local DB has a column the cloud DB
  doesn't have" situation, so a push payload is always valid on the
  cloud. The opposite DOES happen: the cloud can have a column the
  local server does not have yet. The push and the retry comparison are
  written for that case (only the payload's columns). (The count of the
  tables, until 2026-12-19, counted only the rows, since 0240.)
  Why reworded: an older version said both sides are "identical at all
  times" and updated "in the same release". That is not how updates
  ship, and a builder who believed it would skip the code that handles
  a newer cloud.

  Adding a new column:
    - A new column on a synced table is ALWAYS nullable or has a DEFAULT.
      Never NOT NULL without a DEFAULT.
      Why: the cloud is updated first and a local server that is offline or
      not updated yet keeps pushing rows WITHOUT the new column for hours or
      days. A required column with no default would reject every one of
      those rows and stop that business's sync until its server updates.
    - Migration to cloud: ADD COLUMN.
    - Migration to local: ADD COLUMN.
    - Both sides identical.
    - The enqueue trigger's to_jsonb(NEW) includes the new column
      automatically.
    - The push writes ONLY the columns present in the pushed payload (its
      keys that are also columns of the table), for the INSERT column list
      and for the ON CONFLICT ... DO UPDATE SET list (mutable tables only;
      append-only tables use DO NOTHING). No hardcoded list to update.
      Why: a payload from an older local server has no key for a new column.
      Building a full row from it would set that column to NULL (not its
      DEFAULT), so a DEFAULT 0 NOT NULL column would still fail on insert,
      and an update would overwrite the new column with NULL on every push.
      With only the payload's columns, a missing column gets its DEFAULT on
      insert and is left untouched on update.
    - Nothing else to change. The row flows.

  Removing or renaming a column is not supported. If it becomes
  necessary, it follows the same dual-deploy discipline, with a
  transition period. Not a sync problem — a deployment discipline.

  SCHEMA DEPLOYMENT RULE (closed decision, do not re-open as an issue):
    - The per-table SQL files are the single source of truth for the
      schema (CLAUDE.md section 4, SQL FIRST RULE): nothing reaches any
      database except by running a migration written in sql/ first.
    - Every migration first runs on the development database and passes
      sql_test/ (DEVELOPMENT DATABASE RULE), never on a real one first.
    - Every schema change is applied to the production CLOUD FIRST.
    - Only after the cloud has the change is the update published.
      Each local server then pulls the update and applies the same
      migrations.
    - Therefore the cloud schema is always the same as or newer than
      any local schema. A local server can never hold a column or
      table that the cloud does not have, so a sync push can never
      meet an unknown column.
    - A new rule on an existing table (CHECK, foreign key, NOT NULL,
      UNIQUE) follows the SAFE CONSTRAINT RULE (CLAUDE.md section 4):
      old rows are repaired in the same migration and the rule is added
      NOT VALID, so no update can fail on old data; on a synced table
      the functions refuse the bad value one update before the table
      rule arrives, so the cloud never refuses a row from a shop that
      is still on the previous version.
      Why: a newer cloud rule is the one schema difference that CAN
      stop a push. Example: the cloud gets "a phone has 11 digits"
      first; Riva's shop, not updated yet, saves a 10-digit phone; the
      cloud refuses that row, and her whole sync waits behind it.
    - Going back to an older app version never undoes a migration: a bug in a
      function is fixed by a new migration. So a release never removes or
      renames a function input the version before it sends, and a new input
      always has a default; the older version then still works on the newer
      database (CLAUDE.md section 2, Releases and updates, Going back).
      Example: 1.9 renames send_order's p_note; a shop back on 1.8 still
      sends p_note, and every "Send" fails.
      The release workflow refuses a release that breaks this
      (scripts/release/inputs-kept.ts, against the last release's
      sql_test/attack/11_input_list.sql; built 2026-12-01).
    - A migration that fails on a local server is rolled back (each
      runs in one transaction); the server starts on the version it
      already had and writes MIGRATION_FAILED to system_error_log
      (severity 'critical'), and tries again at the next start.
      Why: a failed update must never stop the business. Example: the
      update fails on Friday evening; the restaurant keeps working on
      the old version, and we fix the update.
      Built (2026-12-01): the new version stops at start, the launcher
      (shop-pc/installer/run.mjs) starts the version before, and the
      updater tries the failed version again 20 hours later
      (shop-pc/installer/README.md).

RULE 5 — THE ONLY REASONS A SYNC PUSH CAN PERSISTENTLY FAIL.

  Given Rules 1–4, a sync_queue row can only keep failing for reasons
  outside the schema and outside the data. The complete list:

    (a) NETWORK / CLOUD UNREACHABLE. Internet down, Supabase
        paused, Postgres restarting, the cloud connection pool full. The
        data is fine; the pipe is just closed. The row keeps
        retrying with backoff until connectivity returns, then
        succeeds automatically. No intervention.

    (b) CLOUD DISK FULL OR QUOTA HIT. Disk full, row / table size
        limit reached. INSERT rejected until space is freed. The
        row keeps retrying forever. Admin frees space; the next
        scheduled retry succeeds on its own.

    (c) SERVER REPLACED. The owner approved a newer local server, so the
        cloud refuses this one with SERVER_REPLACED (ONE ACTIVE SERVER RULE).
        This is the one failure that is not retried: the worker stops for
        good and the owner is told.

    (d) A RULE THE CLOUD HAS AND THE SHOP DOES NOT HAVE YET. Prevented,
        not handled: the SAFE CONSTRAINT RULE releases a new table rule
        on a synced table one update after the functions refuse the bad
        value, so no shop can still create a row the cloud refuses.
        Why it must be prevented: the queue holds a copy of the row as
        it was, so even repairing the row later does not unstick it.

    (e) THE CLOUD WAS RESTORED TOO FAR BACK. More than the 30 days of sent
        rows the local server keeps: SYNC_RESTORE_TOO_OLD (SYNC POSITION
        RULE). Retried like the others; a person must look.

  That is the entire list. Foreign keys cannot fire (a parent row is
  always queued before its child, ORDER GUARANTEE on sync_queue), unique
  rules and other schema differences cannot fire under Rules 1–4.

  RETRY RULE (closed decision): a failing push is retried automatically,
  forever. There is no 'failed' state, no attempt limit and no manual retry,
  because a manual step can be forgotten.
    - The row stays 'pending'. attempts and last_error are updated and
      next_attempt_at moves forward: 10s, 30s, 1 min, 2 min, then every
      5 minutes.
    - Rows after it wait behind it, so the order is never broken. They go
      out as soon as it succeeds.
    - The error type does not matter. A network error, a full disk or a
      software bug are all retried the same way. The one exception is
      SERVER_REPLACED: the worker stops for good (ONE ACTIVE SERVER RULE).
    - You find out through system_error_log, which syncs on its own path and
      is never blocked by sync_queue (see SYNC HEALTH RULE below).
    - If the cause is a real bug, the row keeps failing until a fixed version
      is installed. The business keeps working locally and nothing is lost;
      only the cloud copy stops updating until then.

  SYNC HEALTH RULE (closed decision):
    - Stale queue alert: if the oldest 'pending' row of a business is older than 30 minutes (counted from its created_at; for a row set back to 'pending' after a cloud restore, from that moment, its updated_at: SYNC POSITION RULE, so rows being sent again do not raise a false alarm), write a system_error_log row (error_source='sync', error_code='SYNC_STUCK_ROWS', severity='warning') with the stuck row's sync_queue id, table_name, record_id, attempts and last_error, so the cause is visible on the cloud without logging into the business's server. If it is older than 1 hour, severity='critical' and the owner is notified.
      Built (0166): check_stale_sync_queue, called by the shop PC's sync worker about every 30 seconds, writes each severity
      once per stuck change (so a change stuck a day writes two rows, not one every 30 seconds) and counts a change sent
      again after a cloud restore (attempts 0) from that moment, a refused one from its creation. The log worker sends the
      rows to the cloud (SYSTEM ERROR LOG SYNC RULE). The owner is notified on the Shop PC card (0164: STUCK after 30
      minutes, OUT_OF_TOUCH when the PC itself is silent), not by push: a push for a sync problem would reach the owner at
      night for something only the shop's internet or the developer can fix.
    - The owner sees it too (0164): the shop PC reports its changes waiting about every 30 seconds (report_local_server),
      and the owner's Shop PC card shows them with a red line when the PC has been silent for 30 minutes (OUT_OF_TOUCH)
      or its changes have waited 30 minutes with none arriving (STUCK), on the database's clock (get_local_server_status).
      Why: the alert above reaches only the developer; the owner is the one who can check the shop's internet.
    - No daily check (owner, 2026-12-19): the shop PC no longer counts its tables against the cloud's. Why: every change
      enters sync_queue in its own transaction; the queue goes in order, stops at the first row the cloud refuses (RETRY
      RULE), marks a row done only once the cloud saved it, and resends what a restored cloud lost
      (requeue_after_cloud_restore); so an empty queue means the cloud has everything, and the alerts above cover a queue
      that does not empty. The one gap a count covered, a table that saves rows without its queue trigger, is refused on
      every commit (SYNC QUEUE GUARD). Example: an update forgets a new table's trigger; the commit check refuses it before
      any shop PC runs it.
      (Replaced 2026-12-19: once a day after the business's midnight, when nothing waited, each synced table's row count
      here against the cloud's, a SYNC_CHECKSUM_MISMATCH row per table that differed (0167-0169, 0220, 0240, 0331, 0336).
      Its unused functions were dropped in 0440–0442.)
    - Cleanup: 'completed' sync_queue rows older than 30 days are deleted every hour by the shop PC (shop-pc/server/src/database/hourly.ts). The queue's id keeps increasing and is never reused. The highest deleted id is kept in business_sync.last_cleaned_queue_id (SYNC POSITION RULE).

  SYNC POSITION RULE (closed decision, 2026-11-23): the cloud remembers how far it got, so a cloud that was restored to an
  earlier time is filled in again by the local server by itself.
    1. The cloud's business_sync.last_applied_queue_id is the highest sync_queue id of the active server that the cloud has
       applied. apply_sync_batch raises it in the same transaction as the rows and never lowers it (a retry re-sends lower
       ids). Because it is saved with the data, a restore of the cloud moves it back together with the data, so it always
       says exactly what the cloud still has. approve_local_server and switch_step('freeze_for_hybrid') set it to NULL
       (nothing applied yet): a new server, or a fresh local database after a switch to hybrid, numbers its queue from 1.
    2. Before every batch, at every round of the sync worker (at least every 30 seconds, so a quiet shop is filled in too), the
       worker reads it with get_sync_position() and calls requeue_after_cloud_restore(the business, that number) on the
       local server. Every 'completed' queue row with a higher id is set back to 'pending', and the worker sends them again
       in queue order (SYNC BATCH RULE, ORDER). Normally the cloud is not behind and nothing changes: it only looks, with no
       lock, and never takes the business lock (owner, 2026-12-14, 0330; it shares only the business_sync row with the
       cleanup). Why: it runs before every batch, and it held the lock every order takes while it read a month of sent rows,
       so after a long outage waiters' orders paused before every batch. Example: 6,000 rows after a 3-hour outage, 30
       batches, 30 pauses.
    3. Sending them again is safe. Every queue row is a full copy of the row at that moment, in commit order: a changed row
       (a bill that was opened, then closed) ends in its latest version, and an append-only row the cloud still has is
       compared and skipped as a retry (CONFLICT HANDLING). A row at or below the cloud's position is never written again
       (0263): apply_sync_batch skips it and says how many it skipped. Why: the cloud already has it and every later version
       of it, and an older copy can clash with the newer rows. Example: table 5's bill closed and a new party was seated
       there; the batch reached the cloud but its reply was lost, and every re-send failed on "table 5 already has an open
       bill" (reservation_open_place_idx), so sync stopped for good.
    4. Completed rows are kept 30 days (SYNC HEALTH RULE, cleanup), and cleanup_sync_queue keeps the highest id it deleted in
       the local business_sync.last_cleaned_queue_id. If the cloud is back before that, the rows it needs are gone:
       requeue_after_cloud_restore refuses with SYNC_RESTORE_TOO_OLD and nothing is sent, so no later row lands on the
       cloud over a hole. The worker retries it like any failing push (RETRY RULE): the business keeps working locally, the
       stale-queue alert (SYNC_STUCK_ROWS) tells the developer, and a person must look.
    5. Each time rows are sent again, a SYNC_RESENT warning goes to system_error_log with the cloud's number and how many
       rows, so a restore that lost rows is always visible.
  Why: before this rule a row marked 'completed' was never sent again. After the cloud is restored to an earlier time, the rows it lost
  stayed missing forever, and only the nightly comparison noticed. Example: on Friday at 21:00 the cloud is restored to
  18:00. Riva's PC had already sent her 18:00-21:00 sales (queue rows 3,201 to 5,000). Before, the cloud showed her
  evening empty for good; table 5's bill, opened at 17:00 and paid at 20:00, stayed "open, unpaid" on the cloud. Now the
  cloud says 3,200, her PC sends 3,201 to 5,000 again before its next batch, and table 5 shows paid again.
  Checking only the last row of each table was not enough: table 5's bill row was still there, only in its 17:00 version.









-----------------------------------------------------------------------------


-----------------------------------------------------------------------------
SYNC LOCK GUARD — the cloud copy of a hybrid business is read-only
-----------------------------------------------------------------------------
Every table in group 1, BOTH, SYNCED (WHERE EACH TABLE EXISTS) gets this trigger, on both servers:

  trg_<table>_mirror_guard (BEFORE INSERT OR UPDATE OR DELETE, FOR EACH ROW)
    IF current_setting('app.origin', true) IS DISTINCT FROM 'local'
       AND EXISTS (SELECT 1 FROM Business
                   WHERE id = COALESCE((to_jsonb(NEW)->>'id_business')::bigint,
                                       (to_jsonb(OLD)->>'id_business')::bigint)
                     AND sync_type = 'hybrid')
    THEN
      RAISE EXCEPTION 'business % is hybrid: its cloud copy is read-only, write to the local server',
        COALESCE((to_jsonb(NEW)->>'id_business')::bigint, (to_jsonb(OLD)->>'id_business')::bigint)
        USING ERRCODE = 'check_violation';
    END IF;
    RETURN COALESCE(NEW, OLD);
  ONE EXCEPTION (owner, 2026-11-27, 0125): a customer's "ask for the bill" (ask_for_bill, cloud) may change
  reservation.bill_requested_at alone on the cloud copy of a hybrid business. Only ask_for_bill sets app.bill_request for
  its own transaction, and the trigger lets the write through only when nothing but that field changes. The shop's own
  copy wins on the next sync (owner: "local will overwrite cloud on the reservation table"). Why: the customer's phone
  talks only to the cloud. So the ask is also kept on the customer's seat (join_table.bill_requested_at, cloud only, never
  synced over, 0184): the shop PC takes the asks it has not taken (list_bill_requests, on a seat change through Realtime,
  after each reconnection and every minute), lights the bill on its own database (apply_bill_request, 0185: the first
  ask's time kept; never a closed bill, nor an ask the waiter already answered after it, read from the waiter's
  set_bill_request Log row), and marks them taken (mark_bill_requests_sent, compare-and-set on the time, so an ask made a
  moment later still waits). The lit bill then syncs to the cloud like any change. Example: Sara at Riva's table 3 taps
  "Ask for the bill"; table 3 lights "Wants bill" on every tablet a few seconds later. (Replaced: a gap, the shop's
  tablets never saw it.)

  What it does NOT block:
    - sync pushes: they run with triggers off, so this trigger never fires for them
    - the local server: its app.origin is 'local'
    - cloud-mode businesses: they are not hybrid
  Why "not local" and not "= 'cloud'": hosted Supabase refuses ALTER DATABASE ... SET app.origin, so
  there it is empty. With "= 'cloud'" the guard never fired on the real cloud, and a waiter on the
  cloud address could write to a hybrid business's copy, which the next sync then overwrites. Every
  other app.origin check already treats empty as cloud (found on the dev project, 2026-11-22; 0031).
    - every table outside group 1 (e.g. join_table, reservation_order_pending, the customer
      chat tables, system_error_log): the cloud must write them, and they do not get
      this trigger

SYNC BARRIER (state machine for a mode switch from hybrid to cloud, the only time lockdown is used):
fn_block_on_lockdown (BEFORE INSERT/UPDATE/DELETE on every table in group 1, BOTH, SYNCED of WHERE EACH TABLE EXISTS, and called at the top of every write function; on both servers) raises BUSINESS_CLOSED when Business.closed_at is set (CLOSED BUSINESS RULE), on both servers. On the local server it also raises when business_sync.is_lockdown_mode = true OR the local Business.sync_type = 'cloud' OR business_sync.is_replaced = true; the second condition keeps the local server read-only forever once a switch has finished, the third once a newer server replaced it (code SERVER_REPLACED, ONE ACTIVE SERVER RULE). On the cloud (app.origin = 'cloud') it skips those three checks, but still takes the business lock (LOCK BEFORE READ RULE: it stops deadlocks between two writes of one business).
Its FIRST line, before the checks, takes the business lock, on both servers:
  PERFORM pg_advisory_xact_lock(<id_business>);
Because fn_block_on_lockdown is the first thing every write runs, every transaction takes the business lock before any row lock. The enqueue trigger asks for the same lock later and already holds it. Without this, one transaction could hold a row (e.g. a Reservation) and wait for the business lock while another holds the business lock and waits for that row: a deadlock, and Postgres cancels one cashier's action. On the local server, writes of one business already run one at a time (the enqueue lock is held until commit), so this costs no speed; on the cloud, an action waits at most a few milliseconds for another action of the same business, and different businesses never wait for each other. It also serializes stock recomputes such as fn_product_apply_item_left, so two sales of one product cannot overwrite each other's total.

LOCK NAMES (closed decision): every advisory lock has its own name. Two locks with the same name are one lock in Postgres, so a lock reused for a second purpose blocks the first.
  - (id_business)              one number. THE business lock. Taken by fn_block_on_lockdown and the enqueue trigger, held until the transaction ends (milliseconds). Makes the writes of one business run one at a time.
  - (1, id_business::integer)  two numbers. The sync worker lock. Held by the sync worker for as long as it runs. Makes sure only one sync worker runs per business.
  - (2, id_business::integer)  two numbers. The error log counter lock. Held by log_system_error until its transaction ends, so two errors of one business at the same moment never get the same counter (system_error_log.counter). carry_on_system_errors takes it too, for the business and then for 0 (THE NUMBERS CARRY ON), so no row gets a number while they change.
  - (hashtext('login_attempt'), hashtext(address)), then (hashtext('login_attempt_name'), hashtext(link name/username))  two numbers. The login check (LOGIN TRY LIMIT RULE), taken by check_staff_password only, always in this order; the second only on a shop PC (0397).
  - (4, hashtext(id_customer))  two numbers. One customer's errors in the log (ERROR FLOOD RULE, 0396). Taken by log_system_error before lock 2, only for a customer's error, so errors at the same moment count each other. (3 is the admin lock's: ADMIN LOGIN RULE.)
  A new advisory lock gets the next free first number (2, 3, ...) and is added to this list in the same change.
  Why: the sync worker once used (id_business) too, which would have made every staff write wait for the worker and frozen the business.
  Limit: the two-number form takes 32-bit numbers, so business ids must stay below 2,147,483,647.
1. The owner requests the switch. The request is stored in business_sync.switch_requested_to = 'cloud'. Nothing is locked, sync_type does not change yet, and the business keeps operating while the worker drains sync_queue.
2. When the number of 'pending' rows is 100 or fewer AND the oldest of them was never refused by the cloud (its sync_queue.attempts = 0, 0284) AND no image is waiting to upload (no product_img row with local_path IS NOT NULL AND is_uploaded = false) AND business_sync.is_log_download_done = true, the worker sets business_sync.is_lockdown_mode = true (and lockdown_started_at, lockdown_pending_at_start). It does NOT change sync_type yet, so a timeout at step 5 can fully unlock. Every write is rejected (fn_block_on_lockdown) and staff see a blocking screen. This stops new rows from entering the queue during the final drain.
   Why the refused condition: nothing behind a refused row can go (they are sent in order), so a lock would only stop the restaurant until step 5 unlocks it, and again every hour. Example: Riva's paid time ended on 1 December (business.subscribed_until) with 40 changes waiting; the cloud refused every batch (SUBSCRIPTION_EXPIRED), and every hour no waiter could send an order for 5 minutes. Now the move waits, the restaurant works, and it locks as soon as that row goes (she pays, or a fix reaches the row). A row refused during the lock still ends it by step 5, once; the next lock waits for that row.
   Why the Log condition: while old Log rows were still downloading after a local start, Log differed from the cloud on purpose, so the comparison in step 4 would refuse the switch. Since 2026-12-19 nothing is compared (step 4), so it only makes the lock wait for the Log copy; it stays in sync_barrier_lock until a migration takes it out.
   The image check and the lock are done in ONE transaction that first takes the business lock (pg_advisory_xact_lock(id_business)), the same lock every write takes first (fn_block_on_lockdown). So a photo added at that moment is either already counted (and the lock waits) or is blocked by the lock.
   Why wait for images: an image file is not a row; it is uploaded separately and the upload worker then sets is_uploaded = true. After the switch the local server is read-only forever, so that update could never happen again and a file still waiting on the local disk would never reach the cloud. The cloud would show a placeholder for that dish forever.
   The PC also locks only once no customer's online payment is on its way to a bill (get_sync_position's online_payments_waiting is 0: none still on the provider's page under 15 minutes (1 minute before it gave its page, 0317), none paid that it has not taken yet), and no new one starts after the request (ONLINE PAYMENT GATEWAY RULE point 11, 0307). Why: locked, it could no longer put a paid payment on its bill. Example: Sara pays 18,000 IQD for table 4 a second after the lock; it would reach no bill. One that appears after the lock (a try the provider confirms paid after its 15 minutes, which the payment sweep asks about for a day) or an app order still on its way to a bill never holds the lock itself: the worker compares nothing meanwhile and the lock's own 5 minutes (step 5) still run, so the restaurant works again, the bill takes it, and the move is tried again (owner, 2026-12-14; shop-pc/server/src/cloud/sync.ts). Why: the worker waited for it before it looked at the 5 minutes, so the restaurant stayed locked until the owner cancelled the move. Example: Sara's Qi Card payment is confirmed at 21:20, after the PC locked at 21:16; no waiter could order. The cloud checks it once more at the last step: switch_step('finish_to_cloud') refuses with PAYMENTS_IN_PROGRESS while one is on its way, its waiting tries locked first (FOR UPDATE NOWAIT), so the PC's lock ends, the PC takes the payment and asks again (0343, audit #21). Why: the sweep can confirm one between the PC's last look and that step; the cloud took over and the payment reached no bill. Example: Sara's 40,000 is confirmed while the PC compares the copies; table 4 was asked to pay again and Corrections listed her 40,000 to give back.
3. While locked, the worker keeps draining. Each time the pending count goes down, it updates lockdown_last_progress_at and lockdown_last_progress_count.
4. When no 'pending' or 'in_progress' rows are left, the cloud takes over at once: nothing is counted or sent again
   first (owner, 2026-12-19). Why: every change entered sync_queue in its own transaction (fn_sync_enqueue, SYNC QUEUE
   GUARD), and a row is marked sent only once the cloud saved it, so an empty queue means the cloud has everything. A count
   that differed could only stop the move for a person to look: resending the same rows never fixed it, and the resend kept
   the restaurant locked past its 5 minutes or blocked the whole queue behind one refused row. Example: Riva's shop PC holds
   5,230 payments; with nothing waiting, the cloud holds the same 5,230.
   (Replaced 2026-12-19: step 4 previously counted every synced table on both sides, requeued differing tables once,
   and refused the move on mismatch; those unused comparison/requeue functions were dropped in 0440–0442. A request
   refused before this stays refused until the owner asks again (sync_barrier_lock, the owner's card:
   SWITCH_REFUSED).)
   Then move every cloud id sequence past this business's highest id. The cloud sequence is shared by all businesses, so it only ever moves forward.
   It is done by the cloud itself, in switch_step('finish_to_cloud') (fn_move_cloud_counters, 0142), in the same transaction that
   makes the cloud the writer, before it commits. For each synced table (the ones with a mirror guard), in name order:
       LOCK TABLE <table> IN EXCLUSIVE MODE;   -- other businesses' saves on this table wait a few milliseconds
       v_max := (SELECT MAX(id) FROM <table> WHERE id_business = <this business>);
       SELECT last_value, is_called INTO v_last, v_called FROM <that sequence>;
       IF v_max > v_last OR (v_max = v_last AND NOT v_called) THEN
         PERFORM setval(pg_get_serial_sequence('<table>', 'id'), v_max, true);
       END IF;
   A table held for more than 2 seconds (lock_timeout 2 s, above deadlock_timeout, 0297) fails the step with SWITCH_BUSY and
   nothing changes; the local server simply calls the step again. Why above deadlock_timeout: Postgres stops its own cleanup
   (autovacuum) for a waiting lock only after deadlock_timeout; with half a second (0142) the step gave up whenever the cleanup
   was on a table. A deadlock cancels the waiter, this step, never another business's save; the business never becomes the
   cloud's without its counters moved.
   Without this, the cloud can give a new row an id this business already used locally. Example: Riva's shop PC reached
   order line 50,000 while the shared cloud counter was at 20,000; after the switch back her waiter's next line got 20,001,
   which she already had, and every save failed until the counter passed 50,000.
   Why the lock and the "only if greater": the sequence is shared by all businesses. Reading
   it and then setting it is two steps; if another business saved a row in between, setval
   could move the sequence BACK below that row, and that business's next save would get an
   id it already used and fail once. With the table locked nobody can save to it during the
   two steps, and the sequence only ever moves forward.
   Why in the step's own transaction and not one short transaction per table: the step is one call from the local server,
   and a call is one transaction; the locks are held for the few milliseconds the step takes. (Replaced 2026-11-27: "each
   table in its own short transaction", which no function did, so nothing moved the counters at all.)
   No staff account is created on the cloud: staff always log in through the server, in both modes (LOCAL LOGIN
   RULE), so the switch changes nothing about how they log in.
   (Replaced 2026-11-22, owner's decision: a cloud function created one Supabase Auth account per staff member,
   {username}@{organization_slug}.invalid, with the bcrypt hash imported.)
   Then, in this order:
     a. On the cloud: Business.sync_type = 'cloud'. From this moment the cloud is the source of truth, cloud writes are allowed (SYNC LOCK GUARD) and apply_sync_batch() rejects any further push for this business.
        In the same transaction, first, the APPROVAL CHECK runs one last time on the cloud (switch_step('finish_to_cloud'), 0078; since 2026-12-07 it finds nothing, as the cloud answers before the bill, and the shop PC finishes the orders on their way to a bill before it locks, Approval order step 4): every waiting app order whose line is already on a bill is set 'approved', with id_staff_approved = the line's id_staff and approved_at = the line's created_at. Why: from this moment set_pending_order_status refuses the business (it is not hybrid), so a line approved on the local server while its step 2 never reached the cloud would stay "waiting" and expire after 30 minutes while the dish is on a bill. The lines were drained in step 4, so the cloud reads them itself.
     b. On the local server: Business.sync_type = 'cloud', switch_requested_to = NULL, consecutive_failed_lockdowns = 0. is_lockdown_mode stays true. The local database now rejects every write for good, and the same PC carries on as the cloud business's shop PC (AFTER THE MOVE, below).
   If the worker stops between a and b, it repeats b on its next run: the cloud already says 'cloud', so it only has to finish the local side.
5. If there is no progress for 5 minutes, the barrier unlocks automatically (is_lockdown_mode = false; sync_type was never changed, so the business is back to normal hybrid work), consecutive_failed_lockdowns is increased, and SYNC_BARRIER_TIMEOUT is logged. After 2 failures in a row, the barrier does not engage again for 1 hour. The switch request stays in place and is retried later.
   The 5 minutes also count while the cloud cannot be reached (2026-12-03). Why: the worker
   asks the cloud before each step, so an outage in the middle of the move kept the business locked until the internet was
   back. Example: it drops on a Friday at 21:00 with 40 changes left; no table could order for 3 hours.
   One case stays locked until the cloud answers, however long: nothing is left to send and the cloud may have taken over with
   only its answer lost (the worker asked for the last step, or it just started and has not heard from the cloud yet). Why:
   unlocked, the shop would save orders in two places. An outage before the last step was asked for unlocks like any other.
   They also count when nobody asks for the move any more while the business is still locked: the lock comes off.
   For the same reason finishing b after the cloud took over never runs the 5-minute unlock.
BUILT (0171-0172, 2026-12-01): the owner's "Move back to the cloud" (Settings → General → Shop PC, request_mode_switch('cloud'),
  the owner's email login; enabled on the view-only cloud address, it exists only there). Do not move while operating:
  wait until all open bills and waiting orders are finished, outside opening hours (warned in the modal and help).
  CANCEL THE MOVE (0285, 2026-12-11): until the cloud took over, the owner may take the request back (Settings → General → Shop PC,
  "Cancel the move", cancel_move_to_cloud: any owner login, since it switches nothing off; also after a refusal made before
  2026-12-19, step 4).
  The cloud clears switch_requested_to in one compare-and-set under the business lock; switch_step('finish_to_cloud') needs
  the request, so the two never both happen. The shop PC reads it with its position within 30 seconds, locks no more for
  it, and a lock already on comes off by step 5 (5 minutes after the last change it was sending went). Why: a move that
  could not finish stayed asked for good: the card said "Moving back to the cloud". Example: Riva asks
  to move back while unpaid, then decides to keep her shop PC; nothing could take the request away. The shop PC's sync worker
  learns of the request from get_sync_position (before every batch, so within 30 seconds) and runs the steps one a round:
  sync_barrier_lock (steps 1-2; not again after a refusal until the owner asks again, a later switch_requested_at),
  sync_barrier_progress (steps 3 and 5), switch_step('finish_to_cloud') then sync_barrier_end (step 4, then a-b; again after
  a crash between them). (The older compare/requeue step was retired on 2026-12-19 and dropped in 0441; historical
  SWITCH_REFUSED rows remain handled by sync_barrier_lock and fn_shop_pc_health.)
  Both sides show how far it is, with a bar, the percentage and the time left (owner, 2026-12-01): the owner's card from
  what the PC reports (report_local_server: changes sent of those to send, in the copy fields while the request is in
  place), and the staff on the PC from its own status: a line under the top bar while the restaurant still works, a screen
  over the app while it is locked ("Orders pause…"), then one that asks them to log in again, at the same address.
  AFTER THE MOVE (owner, 2026-12-02; shop-pc/server/src/start/lifecycle.ts: carryOnForTheCloud): the PC stays the business's active
  server and carries on by itself as a cloud business's shop PC (CLAUDE.md section 2, Cloud mode with a shop PC): it prints
  from the cloud and passes the tablets' requests on. Nothing to tap, no new approval, the same address on every tablet. A
  login the PC signed before the move is answered LOGIN_AGAIN, since the cloud cannot check it. Its own old copy is never
  opened again, also after a restart; asked to switch to hybrid, it keeps printing from the cloud and says LOCAL_NOT_EMPTY
  until the owner taps "Start again on this PC" (TRYING HYBRID AGAIN, below).
  Why: a restaurant moves back to keep working. Example: Riva moves back at 23:03; at noon the next day a waiter sends two
  grills to table 5 and the kitchen's ticket prints as always. (Replaced: the PC took nothing and printed nothing until the
  owner started it again and approved it, so those grills were on the bill and never cooked.)

OWNER PASSWORD FROM THE CLOUD RULE (owner, 2026-12-01): the owner of a business working on its shop PC sets a new shop PC
password from the cloud address, with the email code, e.g. after forgetting it.
  Why: in hybrid the shop PC accepts only the username and password, and the cloud copy is read only (SYNC LOCK GUARD), so
  an owner who forgot that password could get in nowhere. Example: Riva forgets it at home on a Friday night; she sets a
  new one from her phone, and her shop PC takes it within 30 seconds.
  1. On the cloud, request_owner_pos_password(p_password): the owner only, from their email login at any time (0313;
     OWNER REAUTH RULE: a POS login is refused, so a stolen shop PC login can never set a new password); only
     their own password (it takes no staff; the username stays); a strong one (STAFF PASSWORD RULE). It is hashed there
     (bcrypt) and kept in business_sync.pos_reset_hash with pos_reset_at; a newer request replaces an older one. The
     table refuses anything but a bcrypt hash with its time (business_sync_pos_reset_check, DATABASE IS THE GATE).
  2. The shop PC reads it with get_sync_position, before every batch, and applies it (apply_owner_pos_password, local):
     the business's owner row only, found there, never an input; every device logged in as the owner must log in again
     (STAFF TOKEN RULE); a Log row says it came from the cloud; both sync back as usual. Once per request
     (business_sync.pos_reset_at on the local copy); a password the owner changed on the PC after asking wins. Locked
     (moving to the cloud), switched off or closed: it waits on the cloud.
  3. Then the PC tells the cloud (confirm_owner_pos_password), which removes that request only (a newer one stays).
  The cloud never shows the hash to a login, and it needs the shop's internet once: a PC offline takes it when it is back.
  Changing the username stays on the PC (Settings there): the username is only typed, never forgotten in the same way.

SWITCH FROM CLOUD TO HYBRID (the other direction):
1. Request. The owner requests the switch (cloud business_sync.switch_requested_to = 'hybrid') and installs the local server. The owner's POS username must already be set (LOCAL LOGIN RULE).
   How the PC hears it (owner, 2026-12-02): the cloud tells it live (REALTIME RULE: business_sync), and the PC then asks the cloud once whether it is so. A message lost: it asks again whenever its live connection comes back, when someone presses "Check now" on its setup page, and every 30 minutes by itself. Why: asking every 15 seconds, as before, was 173,000 requests a month per shop for a tap made once. Example: Adam taps Switch on his phone, and the PC starts copying at once.
2. Freeze the cloud. In one transaction: first take the business lock (pg_advisory_xact_lock(id_business), the lock every write takes first in fn_block_on_lockdown, LOCK BEFORE READ RULE), then set the cloud Business.sync_type = 'hybrid'. From the commit on, the SYNC LOCK GUARD blocks every cloud write for this business except sync pushes.
   Why: the local server is about to copy everything. If the cloud kept taking orders during the copy, the rows written meanwhile would exist only on the cloud and never reach the local server.
   Not while a customer is still paying online (a try on the provider's page, under 15 minutes old; 1 minute before it gave its page, 0317): the step refuses with PAYMENTS_IN_PROGRESS and the PC asks again; no new try starts after the request (ONLINE PAYMENT GATEWAY RULE point 11, 0307). Why: a payment finishing as the copy reads the bills could miss the copy.
   Why the business lock: the guard only stops writes that START after the freeze. A payment that started a moment before could still be saving while the copy reads the payments table; it would be left out, the local server would later give its id to a new payment, and that push would stop the business's sync on an id collision. With the lock, the freeze waits for any write in progress to finish, and every later write sees 'hybrid' and is refused, so the copy never meets a half-saved row. (Replaced: "the existing guard is the lock; nothing new is needed".)
3. Download. The local server runs the LOCAL START RULE: downloads every row (consistent, because the cloud is frozen; a download cut off goes on where it stopped, each page saved on its own), moves its id sequences past them, clears cloud switch_requested_to through a local server call, switch_step('hybrid_started') (refused with SERVER_REPLACED if the owner pressed GO BACK TO CLOUD in the meantime; the local server then switches itself off, below, before it ever took a write), and only then sets its own Business.sync_type = 'hybrid' (last: until then its copy says 'cloud', so a restart in the middle never takes a half copy for a whole one; SHOP PC SECRET RULE, point 5; shop-pc/server/src/start/lifecycle.ts, markReady) and starts accepting writes. Sync pushes to the cloud begin. (Replaced 2026-12-14: the request was cleared after the PC opened, so a GO BACK TO CLOUD in between would have switched off a PC that had already taken orders.)
4. Reconnect. Apps read sync_type = 'hybrid' and connect to the local server.
GO BACK TO CLOUD (closed decision): while the switch is still in progress (cloud business_sync.switch_requested_to = 'hybrid'), for example the download fails (no internet, broken install) or looks stuck, the owner may press "Go back to cloud" on the cloud. The button exists only in that state; once the local server has finished step 3, going back is the normal SYNC BARRIER.
  1. The screen first warns: "Orders taken on the local server since the switch started will be lost and must be entered again here."
     BUILT (2026-12-04): Settings → General → Shop PC, "Go back to the cloud" (the owner's email login, at any time since 0313; pressable although the screen is view only then). Pressed after the switch was over, it says so and changes nothing. Why it matters: no screen called go_back_to_cloud before. Example: the new PC's disk breaks in the middle of the copy; the cloud stayed closed for orders and the owner had no way to open it again.
  2. On the cloud, in one transaction: take the business lock, then UPDATE business_sync SET switch_requested_to = NULL, id_local_server = NULL WHERE id_business = this business AND switch_requested_to = 'hybrid' (0 rows: the switch already finished, refused); then every cloud id counter is moved past this business's highest id (fn_move_cloud_counters, 0142, as in SYNC BARRIER step 4: rows the new local server already pushed keep their ids); then Business.sync_type = 'cloud'. The cloud is the source of truth from that commit; its data wins, and the local server's data is never synced.
  3. The local server may keep running until its next call to the cloud. That call is refused with SERVER_REPLACED (id_local_server no longer matches), so it stops taking orders for good (ONE ACTIVE SERVER RULE, step 3) and opens the UNSENT CHANGES screen.
  4. Staff enter those changes by hand on the cloud, using that screen.
  Why: one line used to say "set the cloud back to 'cloud'", which made the cloud a full writer again without telling the local server, which might already be open. Two servers then took orders at the same time. Example: the local server opens at 07:20 and loses internet before telling the cloud; at 07:40 the owner goes back to cloud. Table 5's bill is saved on the local server as bill 413 and a delivery on the cloud also as bill 413: when the internet returns, sync stops on the id collision and each side has sales the other never sees. Now the cloud alone wins, the local server switches itself off at its first contact, and table 5's bill is shown to staff to enter on the cloud.
  TRYING HYBRID AGAIN: the owner starts the switch again (step 1). The old local copy cannot be continued: the cloud has taken new orders since, and the cloud may have used the same ids (the delivery's bill 413), so continuing would stop sync on a collision or count table 5 twice. So the local server empties its database (a new one built from migration 0001, like a fresh install, takes its place) and downloads a fresh copy (LOCAL START RULE). Before that, if it still has unsent changes, the switch screen warns: "N changes on this server never reached the cloud. Starting erases them. Have you entered them on the cloud?" with "Show list" (the UNSENT CHANGES screen) and "Start anyway". Nothing is erased without that tap.
  BUILT (2026-12-01, owner): on the PC itself, its setup page offers "Start again on this PC" when it was switched off or
  its business moved back to the cloud (that PC prints from the cloud meanwhile, SYNC BARRIER: AFTER THE MOVE). It takes the owner's own username and password, checked by the cloud's signing
  function (only the owner erases a PC: OWNER_ONLY for anyone else); with changes never sent it shows how many, "Show
  list" (the UNSENT CHANGES screen after a login) and "Start anyway", and the PC refuses without that tap
  (UNSENT_CHANGES). Then the PC makes a new, empty database with the same owner and settings, swaps it with its own in one
  step, deletes the old one last (why: deleted first, a power cut at that moment left a PC that never started again), runs every
  migration from 0001 (shop-pc/server/src/start/fresh.ts), forgets its pairing and cloud logins, and asks at once, as the owner,
  with a new PC id (pairing.ts: startAgain). The owner approves it on the cloud and switches to it (steps 1-3), and the
  business is copied fresh. Approved for another business instead (asked for with its login), the PC's program starts once more by
  itself, so nothing of the first one stays (its address, certificate, time zone: shop-pc/server/README.md, step 7). Why on the PC and not from the cloud's switch: a switched-off PC hears nothing from the cloud
  (SERVER_REPLACED), and the person erasing it must see there what it still holds.

UNSENT CHANGES screen (closed decision): on a local server that was switched off (business_sync.is_replaced = true: GO BACK TO CLOUD, or a newer server approved, ONE ACTIVE SERVER RULE), the staff app opens "Changes not sent to the cloud". It shows exactly what staff must enter again on the cloud, so nothing is forgotten or entered twice.
  - At the top: the count ("5 things to enter on the cloud") and a Print list button.
  - Then one card per bill or action, oldest first, in plain words with everything needed to enter it again, e.g. "Table 5, bill opened 07:30 by Sara: 2 × Shawarma (5,000), 1 × Cola (1,500); payment 11,500 IQD cash; closed 07:55", "Stock received 07:35: 24 × Yogurt, invoice #88 from Al-Noor", "Expense 07:50: 10,000 IQD, Cleaning". A bill's lines, payments and close are grouped on its one card.
  - It lists only what a person did (orders, payments, cancels, stock, expenses, cash in or out), read from the Log rows still in sync_queue (status 'pending' or 'in_progress'; there is no 'failed' status, RETRY RULE): every action writes one, with the staff member and the time. It leaves out what the system works out by itself (totals, drawer, stock counts, summaries): they are recalculated when the actions are entered on the cloud.
  - Read only: the server accepts no writes (fn_block_on_lockdown, SERVER_REPLACED); staff read it or print it while they enter each item on the cloud. It stays until the database is emptied (TRYING HYBRID AGAIN, or a reinstall).
  BUILT (0176, 2026-12-01): list_unsent_changes (local only; its own login check, since fn_staff_login refuses every call
  on a switched-off PC) and the screen over the staff app after a login (apps/staff/app/shop-pc-unsent.tsx); the
  switched-off PC still takes logins for it (shop-pc/server/src/main.ts) while the database refuses every save. Each action
  reads in the Change history's words (shared/ui/log-words.ts), with the dish's name and the money's currency. Its
  "Start this PC again" leads to the setup page (TRYING HYBRID AGAIN), which the screen never covers.
  Why: "N changes never reached the cloud" alone tells staff that something is missing but not what. Example: table 5's bill, a yogurt delivery and a cleaning expense were saved on the switched-off server; with only "3 changes", staff would have to guess, and the yogurt delivery (stock and supplier debt) would likely be forgotten.
Downtime: between steps 2 and 3 nobody can write, for as long as one business's download takes (usually minutes). Do not switch while operating: finish all open bills and waiting orders first, outside opening hours.
Why this order: freezing first, then copying, then opening the local server means there is never a moment with two writers (RULE 1) and never a row that was written but not copied.

-----------------------------------------------------------------------------
CONFLICT HANDLING (Mode A only)
-----------------------------------------------------------------------------

When the sync worker pushes a row to the cloud and the cloud already has that
row (same id_business, id), TWO possible things have happened:

  1. Retry case — the previous push succeeded on the cloud but the
     acknowledgment failed (network drop between cloud INSERT and
     local UPDATE-to-completed). The worker's next try sees the row still
     'pending' locally, tries again, and finds it already on the cloud
     with the same values (compared as described below, not as raw text).

  2. Update case — the row was successfully pushed once, then the
     local server UPDATED it (e.g. reservation.is_discharged flipped
     false → true at close_bill). The next push carries new values.

Policy depends on table type, see below.
---
Two policies, chosen by table type.

Mutable tables (all synced tables except the append-only list below): upsert with INSERT ... ON CONFLICT (primary key) DO UPDATE. Overwriting a row with identical data changes nothing, and overwriting with newer data is the update case.

Append-only tables (reservation_transaction, invoice_transaction, product_finish_movement, add_take_money, expenditure, Log, product_price_history, exchange_rate_history, order_status): insert with INSERT ... ON CONFLICT (primary key) DO NOTHING. These tables have BEFORE UPDATE triggers (fn_raise_immutable) that always raise. An ON CONFLICT DO UPDATE on an existing row would fire that trigger, raise an error on every retry and block the business's sync forever, on a retry that should succeed. If nothing was inserted, apply_sync_batch() reads the existing cloud row and compares it with the pushed copy, like this:
    1. Read the pushed copy into a real row of the table: v_pushed := jsonb_populate_record(NULL::<table>, payload).
    2. Write both rows out the same way, on the cloud: to_jsonb(existing_row) and to_jsonb(v_pushed).
    3. Keep only the keys that the payload has (on both sides), then compare the two.
  Never compare to_jsonb(existing_row) = payload directly.
  Why: (a) the payload was written as text by the local server, the existing row by the cloud. Even with both databases on UTC (TIME RULE), a server set up wrongly writes the same moment as '...10:00:00+03:00' on one side and '...07:00:00+00:00' on the other. Reading the payload into a real row first and writing both out on the cloud makes the format identical. (b) The cloud is updated first (SCHEMA DEPLOYMENT RULE), so its row can have a new column the older local server's payload does not have. Comparing only the payload's keys ignores that column. Without both, a normal retry is reported as an id collision: e.g. a 50,000 IQD payment taken at 9pm is pushed, the internet drops before the "OK" comes back, the retry is called a collision, retried forever, every row behind it waits, and the cloud stops updating. Updating the local server would not help, because the stuck queue row keeps its old payload.
  A real collision is still caught: a different amount, bill, currency or date in any column both sides have still makes the rows different.
  Result of the comparison:
  - identical → a normal retry (the earlier push succeeded but its confirmation was lost). Skip it.
  - different → an id collision. RAISE 'id collision on <table> <primary key>: the cloud already has a different row'. The RETRY RULE keeps retrying it, the FAILING ROW rule marks exactly that row, rows after it wait, and SYNC_STUCK_ROWS reports it through system_error_log.
Why: DO NOTHING alone skips ANY existing row with the same key, not only the same row arriving again. If ids ever collide (a future bug, a reinstall that missed the LOCAL START RULE sequence step, a manual restore), today's 50,000 IQD payment (7, 500) would be skipped because last month's 20,000 IQD payment already has (7, 500), the local side would mark it done, and that money would never reach the cloud with no warning anywhere. The comparison turns that silent loss into a visible stuck row.
Mutable tables cannot be checked this way: their pushes legitimately change existing rows (a bill closing), so "different" is expected. The id rules (LOCAL START RULE, SYNC BARRIER step 4) and the ONE ACTIVE SERVER RULE are their protection.

Deleted rows (sync_queue.op = 'delete', any table): DELETE FROM <table> WHERE <primary key columns> = <values from the payload>. If the row is not on the cloud, nothing is deleted and nothing fails, so a retry is harmless. Append-only tables never queue a delete because they block DELETE locally.

The sync worker keeps a fixed list of append-only tables and picks the policy from it. A new append-only table must be added to this list in the same migration that creates its immutability trigger.

PRIMARY KEY RULE FOR SYNC (closed decision, do not re-open as an issue):
1. Every synced table has a column named id, because the enqueue trigger stores it as sync_queue.record_id.
2. Every synced table has an id_business column, with no exception (BUSINESS ISOLATION RULE). (Replaced: business_invoice_counter was the one exception, with id = business.id and no id_business, so the enqueue trigger, the SYNC LOCK GUARD and apply_sync_batch each needed a special case for it. It now has id_business like every other table.)
3. The ON CONFLICT target of every push (and the WHERE of every pushed delete) is the table's REAL primary key columns, read from the database catalog (pg_index), with the values taken from the queued payload. It is not always (id_business, id): business_summary uses (id_business, id_currency), monthly_business_summary_snapshot uses (id_business, id_currency, period_month). Log uses (id_business, id), like the other business tables (PARTITIONING RULE).
4. Synced tables never use GENERATED columns (GENERATED ALWAYS AS ...) or GENERATED ALWAYS AS IDENTITY. Ids are bigserial; calculated values are filled by triggers.
   Why: the push inserts the full row copy, including every column. Postgres refuses an INSERT that sets a GENERATED column, so the push would fail forever on that table.
5. Any new synced table must follow these rules.

---




#############################################################################
NO COALESCING RULE (this overrides every mention of coalescing, merging, ON CONFLICT or UPDATE on sync_queue in this document): the enqueue trigger always INSERTs a NEW sync_queue row for every INSERT, UPDATE or DELETE on a synced table.
It never updates an existing queue row, has no ON CONFLICT clause, and there is no unique index on (id_business, table_name, record_id).
The queue is an exact ordered record of what happened, and each row holds the full row snapshot at that moment.
Every table of group 1, BOTH, SYNCED (WHERE EACH TABLE EXISTS) gets this AFTER INSERT OR UPDATE OR DELETE, on the local server:

  AFTER INSERT OR UPDATE OR DELETE ON <table> FOR EACH ROW:

    -- ORDER LOCK (first statement of the enqueue trigger): take a
    -- per-business transaction lock so queue ids are assigned in
    -- commit order and a lower id can never commit after a higher id
    -- was already pushed. The lock is released automatically at commit.
    -- on DELETE there is no NEW, so the payload is the deleted row (OLD)
    v_row := CASE WHEN TG_OP = 'DELETE' THEN to_jsonb(OLD) ELSE to_jsonb(NEW) END;
  PERFORM pg_advisory_xact_lock((v_row->>'id_business')::bigint);

    INSERT INTO sync_queue (id_business, table_name, record_id,
                            op, payload, next_attempt_at)
    VALUES (
      (v_row->>'id_business')::bigint, TG_TABLE_NAME, (v_row->>'id')::bigint,
      CASE WHEN TG_OP = 'DELETE' THEN 'delete' ELSE 'upsert' END, v_row, now()
    );
    RETURN NULL;

  Why AFTER (not BEFORE): AFTER runs in the same transaction, so the
  enqueue commits atomically with the source write. If the source write
  rolls back, the enqueue rolls back too. If the enqueue fails, the
  source write fails. Cannot desync.

  Why DELETE is queued too: a row deleted locally but kept on the cloud
  blocks later rows through UNIQUE constraints (remove a discount and add a
  new one, change the main image, re-add a currency) and sync stops. Ledger
  and history tables already block DELETE, so they never queue one.
  ON DELETE CASCADE needs nothing extra: each cascaded child row fires its
  own enqueue trigger and queues its own delete.

  Why to_jsonb(NEW) not a delta: the cloud needs a full row to UPSERT.
  Deltas require applying against cloud state and silently corrupt if
  they disagree. Snapshots are idempotent; deltas are not.

  Why a new row every time (no coalescing): the queue is an exact
  ordered record of what happened. A later change never rewrites an
  earlier queue row, so rows are always pushed in the order they were
  recorded.





-----------------------------------------------------------------------------
Reservation totals triggers — derived cache (two triggers)
-----------------------------------------------------------------------------

Rule: Reservation.total, final_total, profit, final_profit are never written
by application code and never written by any function (fn_place_order_line,
close_bill, record_payment, cancel_transaction, cancel order line). A new bill
starts with all four at 0 (NOT NULL, default 0). Two triggers change them:
Trigger A adds or subtracts one line, Trigger B applies the discount.

Trigger A — fn_reservation_apply_line
  Fires: AFTER INSERT ON reservation_order FOR EACH ROW
         and AFTER UPDATE ON reservation_order FOR EACH ROW
             WHEN (OLD.is_deleted = false AND NEW.is_deleted = true)
         and AFTER UPDATE ON reservation_order FOR EACH ROW
             WHEN (OLD.price_buy IS DISTINCT FROM NEW.price_buy AND NEW.is_deleted = false)
  -- Only two events change money: a line is added, or a line is cancelled. A third changes
  -- profit only: correct_batch fixes an active line's price_buy (a cancelled line is no
  -- longer on the bill, so it changes nothing). Every other update (is_done, is_printed,
  -- note) does nothing here, and a saved line's quantity and price_sell can never change
  -- (trg_reservation_order_lock_fields). DELETE never happens
  -- (trg_reservation_order_block_delete).
  On a price_buy change, after the same bill lock:
    v_dcost := ROUND(NEW.quantity * NEW.price_buy, 3) − ROUND(OLD.quantity * OLD.price_buy, 3);
    UPDATE Reservation
       SET profit       = profit - v_dcost,
           final_profit = final_profit - v_dcost
     WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
    -- total, final_total and paid are not touched: the customer pays price_sell. So a
    -- paid bill never becomes overpaid or unpaid. Example: a cola line sold at 1,500 with
    -- price_buy 7,500 → 750: profit −6,000 → +750, final_total stays 1,500.
  On INSERT or cancel:
  v_sign  := CASE TG_OP WHEN 'INSERT' THEN 1 ELSE -1 END;
  v_sell  := ROUND(NEW.quantity * NEW.price_sell, 3);   -- this line's amount
  v_cost  := ROUND(NEW.quantity * NEW.price_buy, 3);    -- this line's cost
  -- Why ROUND per line: quantity and money both keep 3 decimals (MONEY IS A NUMBER RULE),
  -- so a line can produce more (0.333 kg × 12,500.5 = 4,162.6665 → 4,162.667). The line is
  -- rounded once when it is added, and exactly that rounded amount is subtracted when it is
  -- cancelled, so the total always returns to where it was.
  Every statement below filters by NEW.id_business too (BUSINESS ISOLATION RULE).

  PERFORM 1 FROM Reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
                                          -- LOCK BEFORE READ: the bill first, then its discount
  read reservation_discount (type, value)
    WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation
  UPDATE Reservation
     SET total        = total  + v_sign * v_sell,
         profit       = profit + v_sign * (v_sell - v_cost),
         final_total  = discount_applied(total + v_sign * v_sell, discount),
         final_profit = discount_applied(total + v_sign * v_sell, discount)
                        - ((total - profit) + v_sign * v_cost)
   WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
  -- (total - profit) is the bill's cost before this line; every right-hand side reads the
  -- row as it was before this UPDATE.
  -- A split line (SPLIT-PRINTING RULE) is several reservation_order rows; each adds its own
  -- amount when inserted and subtracts it when cancelled, so cancelling the parent (which
  -- cancels its children) takes the whole line off the bill.
  -- Why add and subtract instead of adding up every line again: it is simpler, it costs the
  -- same on a bill with 2 lines or 200, and it can never produce an empty total. Example:
  -- table 4's bill starts at reservation.total 0; a 25,000 shisha makes it 25,000; cancelling
  -- it makes it 0 again. (Replaced: the trigger added up every active line of the bill on each
  -- change; with no active line left, SUM gave an empty value instead of 0, and the overpay and
  -- closed-bill checks, comparing with empty, let a paid bill lose its only line with no refund.)

Trigger B — fn_reservation_recompute_discount
  Fires: AFTER INSERT OR UPDATE OR DELETE ON reservation_discount FOR EACH ROW
  Target: target_biz = COALESCE(NEW.id_business, OLD.id_business),
          target_res = COALESCE(NEW.id_reservation, OLD.id_reservation).

  SELECT total, profit FROM Reservation
   WHERE id_business = target_biz AND id = target_res FOR UPDATE;
  v_cost  := total - profit
  read reservation_discount (type, value)
    WHERE id_business = target_biz AND id_reservation = target_res
  v_final := discount_applied(total, discount)
  UPDATE Reservation
     SET final_total = v_final, final_profit = v_final - v_cost
   WHERE id_business = target_biz AND id = target_res

Discounts on a closed bill (CLOSED BILL RULE, CLOSED BILL BALANCE RULE):
  `trg_reservation_discount_guard` (0089) refuses every INSERT, UPDATE or DELETE on a closed
  bill's discount (`BILL_CLOSED`) unless `app.bill_correction = 'on'`, which only `refund_bill`
  and `return_items` set for their own transaction. Money back after closing is `refund_bill`
  (raises the discount and refunds the same amount in one call) or `return_items` (shrinks a
  fixed discount proportionally and refunds the difference), each with a reason and a Log row.
  `set_discount` and `remove_discount` lock the bill first (LOCK BEFORE READ).

discount_applied(total, discount):
  discount IS NULL          → total
  discount.type = 'amount'  → GREATEST(0, total - discount.value)
  discount.type = 'percent' → total - ROUND(total * discount.value / 100.0, 3)


-----------------------------------------------------------------------------
Reservation is_paid — derived cache, one writer (PAID FLAG RULE)
-----------------------------------------------------------------------------

PAID FLAG RULE (closed decision): is_paid on Reservation and on Invoice has exactly ONE
writer each: a BEFORE INSERT OR UPDATE trigger on that row itself, which compares two numbers
stored on the same row, what was paid and the total. Every change that can flip it (order
lines, discounts, deliveries, returns, payments, closing the bill) changes one of those two
numbers on that row, so the row's trigger always sees it. No other trigger, function or app
code writes is_paid.
  The two numbers on each row:
    Reservation: paid (Trigger 1 below) and final_total (the totals triggers above).
    Invoice:     amount_paid (fn_invoice_recompute_amount_paid) and final_total
                 (fn_invoice_recompute_final_total), both in the invoice's currency
                 (INVOICE SETTLEMENT RULE). Its one writer is fn_invoice_set_is_paid.
  Why: an older version recomputed Invoice.is_paid only when a supplier payment was added.
  Invoice #12 was paid in full at 50,000 IQD, then the rest of the delivery (30,000) was added
  to it; it still showed "paid" while 30,000 was owed, so nobody paid it. With the decision on
  the row, a new table that changes a total needs no is_paid code of its own.
  Why not a trigger on every table that affects it: a trigger on an order line or a discount
  runs before the total is recalculated, so it would decide with the old total.
  (Replaced: Reservation.is_paid had two writers, fn_recompute_reservation_is_paid_on_ledger
  and fn_reservation_sync_is_paid, each adding up the payments itself.)

Trigger 1 — fn_reservation_recompute_paid (keeps Reservation.paid)
  Fires: AFTER INSERT OR UPDATE OR DELETE ON reservation_transaction FOR EACH ROW
  Target reservation = COALESCE(NEW.id_reservation, OLD.id_reservation)
  Target business    = COALESCE(NEW.id_business,    OLD.id_business)

  -- LOCK BEFORE READ: lock the bill first, then add up in a new statement. A single UPDATE
  -- with the SUM inside can add up with an old view while another transaction's refund or
  -- write-off is committing, and leave paid wrong.
  PERFORM 1 FROM Reservation WHERE id_business = target_business AND id = target_reservation FOR UPDATE;

  UPDATE Reservation
     SET paid = COALESCE((SELECT SUM(amount_in_base_currency)
                          FROM reservation_transaction
                          WHERE id_business = target_business
                            AND id_reservation = target_reservation
                            AND type IN ('payment','refund','write_off','debt')), 0)
   WHERE id_business = target_business
     AND id          = target_reservation
  -- This UPDATE fires Trigger 2, which sets is_paid, and queues Trigger 3, which checks the
  -- bill at the end of the transaction. debt_payment is not in this sum: a debt paid later
  -- never changes the closed bill.

Trigger 2 — fn_reservation_set_is_paid (THE one writer of Reservation.is_paid)
  Fires: BEFORE INSERT OR UPDATE ON Reservation FOR EACH ROW

  unpaid = COALESCE(NEW.final_total, 0) - COALESCE(NEW.paid, 0)
  NEW.is_paid := (unpaid <= 0)
  -- NO CLOSE UNTIL SETTLED (strict, no exceptions): the moment a bill is closed
  -- (is_discharged false → true, or a new row inserted already closed), its paid must
  -- equal its final_total exactly. paid = its 'payment', 'refund', 'write_off' and 'debt'
  -- rows (fn_reservation_recompute_paid), so every way of settling counts, and nothing else.
  IF NEW.is_discharged = true
     AND (TG_OP = 'INSERT' OR OLD.is_discharged = false)
     AND unpaid <> 0 THEN
     RAISE EXCEPTION 'bill %.% cannot close: total %, settled %',
       NEW.id_business, NEW.id, NEW.final_total, NEW.paid
       USING ERRCODE = 'check_violation',
             DETAIL  = json_build_object('code','BILL_UNPAID','table','reservation','id',NEW.id)::text;
  END IF;
  RETURN NEW
  -- Why here and not only in close_bill: the database itself refuses to close a bill
  -- that is not settled, whoever tries (a function with a bug, a future function), and
  -- the bill stays open. Example: table 5's bill (final_total 65,000) has a 40,000 cash
  -- payment and nothing else (paid 40,000); setting is_discharged = true is refused with
  -- BILL_UNPAID, and the bill stays open until 25,000 more is paid, put on a debt or
  -- written off. Overpayment stays allowed while open (OPEN BILL RULE): a bill paid
  -- 70,000 on 65,000 is refused too, until close_bill gives the 5,000 back first.
  -- After closing, Trigger 3 keeps a closed bill balanced at the end of every transaction
  -- (CLOSED BILL BALANCE RULE).
  -- (Replaced: it raised on both at once, after every row, which made every correction of a
  -- closed bill impossible: each one passes through an unbalanced moment.)

Why BEFORE INSERT OR UPDATE, with no WHEN:
  assigning NEW.is_paid writes the column as part of the same statement, so
  Trigger 2 never issues a second UPDATE and cannot recurse. Both numbers are
  on the row, so setting the flag is one comparison with no query: running it on
  every insert and update costs nothing and can never miss a case.

Why the LOCK in Trigger 1:
  two sessions (adding an order line vs recording a payment) can otherwise
  each write from a stale view of the other's write. The row lock
  serializes them; the second one re-reads the committed state. Trigger 2
  needs no lock of its own: it runs inside the UPDATE of that row, which
  already holds it.

REFUND DAY RULE (owner, 2026-12-09; 0272): the Reports page's sales (report_period_sales) count a change made to a
closed bill after it closed (a refund, items brought back, a correction) on the day it was made, never on the day the bill
closed. A bill closed in the period counts as it was when it closed; each later change counts once, in the period it was
made, by its own time (reservation_transaction.created_at; for an item taken off, reservation_order.deleted_at). Since a
closed bill stays balanced (below), what it came to moves by exactly its money rows that count in reservation.paid made
after it closed. A period holding only a refund shows sales below 0.
  Why: the drawer is short on the day the money leaves. Example: a 30,000 bill closed Monday; on Wednesday 10,000 goes
  back in cash. Monday stays 30,000 and Wednesday shows −10,000; before, Monday quietly fell to 20,000 and Wednesday
  showed nothing although its drawer was 10,000 short.
  The bills count: a bill closed in the period counts if it had something on it when it closed, even if all of it came
  back later; a refund alone adds no bill.

CLOSED BILL BALANCE RULE (closed decision): a closed bill always balances: its paid equals
its final_total. No bill, open or closed, ever ends an action with paid below 0. Both are
checked once, at the end of every transaction that changed the bill (Trigger 3), not after
every row. And a bill can never be closed until it is settled: at the moment it closes,
its payments, debts, write-offs and refunds must equal its final_total exactly, otherwise
the database refuses and the bill stays open (NO CLOSE UNTIL SETTLED, in Trigger 2,
fn_reservation_set_is_paid).
  - OPEN BILL RULE (closed decision): while a bill is open (is_discharged = false), its paid
    may be ABOVE its final_total. The extra is settled when the bill closes: close_bill gives
    it back as a refund row in the same call, then closes (close_bill step 2).
    Why: real life passes through "paid more than the bill" on an open bill: a customer pays,
    then a dish is cancelled or a discount added; a payment in dollars is saved before its
    dinar change (CHANGE GIVEN BACK RULE).     Example: table 6 pays 70,000 on a 65,000 bill
    (reservation.paid 70,000, reservation.final_total 65,000); at closing, close_bill gives
    back 5,000 and the bill closes at paid 65,000.
    return_items does not give that extra back while the bill is open. It removes the
    reservation_order and puts the stock back; reservation.paid stays. close_bill is where
    the extra leaves. Why: a deposit is a reservation_transaction of type 'payment' on that
    bill. Example: reservation.paid 100,000, one reservation_order of 1,500,
    reservation.is_discharged false. Returning the drink used to insert a refund of −100,000.
    Now reservation.paid stays 100,000 until close_bill.
  - CASH BACK RULE (closed decision, owner, 2026-11-24): close_bill gives the extra back in
    cash only up to the cash paid on that bill: its 'payment' and 'refund' rows whose
    payment_method is 'cash', in the base currency (change rows and cancellations included,
    they are cash rows too). Above that it refuses with CASH_BACK_TOO_BIG, and staff choose
    card or transfer: the money goes back the way it came in. Card and transfer payments,
    deposits, and the change of a cash overpayment work as before (change itself is only for
    cash payments, CHANGE GIVEN BACK RULE, 0096). Manager corrections on a
    closed bill (refund_bill, return_items, correct_transaction, which need 'corrections') are
    not limited. return_items on an open bill gives nothing back (OPEN BILL RULE), so a card
    deposit is not turned into cash there; close_bill applies this rule when the bill closes.
    Why: the extra was handed back in cash whatever way it came in, and nothing checked that
    cash came in. Example: the bill is 1,500; a waiter types a 100,000 card payment (no card
    is swiped) and closes the bill; the drawer handed out 98,500 cash, and the night count
    still matched because the app took the 98,500 off the drawer too. Now closing refuses the
    cash, and the only way out is "back to the card", which takes nothing from the drawer.
    A guest who cancels a booking paid by card gets the deposit back on the card.
    Why in the function, not the table: it depends on which action gives the money back
    (the cashier's closing, or a manager's correction), which a table row cannot see; "who may
    do it" lives in the functions (DATABASE IS THE GATE RULE).
    (Replaced: no bill, open or closed, could ever be paid more than its final_total, checked
    on every payment row and at the end. That made a payment with change impossible to
    cancel, and refused change when the drawer held less than it, although the payment was
    coming in the same call.)
  - Paid below 0 (REFUND_TOO_BIG), on any bill, open or closed: a refund bigger than what was
    paid, or a payment cancelled after it was already refunded. Why: more money would leave
    the drawer than ever came in on that bill. Example: a customer pays 50,000 cash; the
    cashier records a 50,000 refund and then also cancels the payment. The system thinks
    100,000 left the drawer while 50,000 at most did, so the cashier can pocket the difference
    and the night count still matches; on a bill nobody closes, nothing else would ever catch
    it. It is checked at the end of the action, so a bill may pass below 0 in the middle and
    end at 0 or more: cancelling a payment and then its change (CHANGE GIVEN BACK RULE).
  - A single change on a closed bill (a refund, a cancelled payment, a cancelled line, a new
    or removed discount) leaves it unbalanced, so the whole action fails with BILL_CLOSED, as
    before. New items never go on a closed bill: fn_place_order_line refuses them (BILL_CLOSED).
  - CLOSED BILL RULE (closed decision, owner, 2026-11-24): a closed bill's lines are cancelled,
    and its discount added, changed or removed, ONLY by the two corrections made for it:
    return_items (an item really comes back) and refund_bill (money back for a complaint). They
    turn on the transaction flag app.bill_correction for that step; cancel_order_line,
    set_discount and remove_discount refuse a closed bill themselves (BILL_CLOSED), and the
    tables refuse it too (fn_reservation_order_soft_delete, trg_reservation_discount_guard),
    whichever function tries.
    Why: the balance check above only catches a change that moves the total. A free line
    (price 0), a bill at 100% off, or a bill refunded to 0 keeps its total, so such a change
    went through. Example: Riva comps a table's 3 beers (100% off) and closes the bill at 0;
    the next day a waiter cancels the beers with "put back": stock goes up by 3 beers that
    were drunk, they vanish from that day's sales, and the nightly check sees nothing wrong
    because the rows still add up. Now the cancel is refused; if a beer really comes back
    unopened, return_items takes it back.
  - A correction changes both sides in the same call, so the bill ends balanced and the
    correction is saved. The correction functions are the only ways to change a closed bill:
    correct_transaction, write_off_debt, return_items and refund_bill (WRITE-FLOW RULE). A
    closed bill is never reopened.
  - Correction rows carry today's date, so a month's snapshot never changes (Locked Periods).
  - close_bill settles what is left, or gives back what was paid above the total (OPEN BILL
    RULE; in cash only up to the cash paid, CASH BACK RULE), and refuses with BILL_UNPAID if paid still does not equal the total; Trigger 3 is
    the backstop. Any payment, debt, write-off, split or debt customer/request typed when nothing is left (another tablet paid meanwhile) is refused with BILL_ALREADY_PAID and
    nothing is saved (0257, 0416, 0431). Why: skipped without a word, money handed over went unrecorded and a stale debt or write-off on an overpaid bill triggered an unconfirmed cash refund. Example: Lana closes with
    Ali's 45,000 cash or on Ali's tab a second after Omar saved Sara's 45,000; Lana's call is refused so she reloads the bill.
    MONEY ONLY WITH A PAYMENT (owner, 2026-12-09; 0279, 0412): close_bill saves money only with the way 'payment'; money sent with
    'debt', 'write_off' or 'split' (an amount, a currency, a method, change, a tip, keep the change or p_pay_for) is refused with
    INVALID_VALUE and nothing is saved (p_pay_for goes only with 'payment'). Why: it was ignored without a word. Example: a 15,000 bill, 5,000 cash now and
    10,000 on the tab, sent as one 'debt' close: all 15,000 went on the tab and the 5,000 cash was never recorded. The app
    saves the payment first (record_payment), then closes the rest. With 'payment', p_pay_for checks what the screen thought
    was left (0412): if another tablet paid part meanwhile, close_bill refuses with BILL_CHANGED and saves nothing instead of
    turning the extra into a tip.
  Why at the end of the transaction: every correction passes through an unbalanced moment
  (after the refund and before the line is cancelled, or the other way round). A check after
  every row would refuse every correction.
  Why corrections at all: without them, a mistake found after closing could only be covered
  with fake rows. Example: a 65,000 IQD card payment saved as cash leaves the drawer 65,000
  short at night; a fake "take money out" makes the count match but reports cash taken out
  and card sales 65,000 too low. A perfume returned the next day stays "sold": the shelf has
  one more than the system, and the last bottle is refused as insufficient stock.
  Why not reopen the bill: the table may already have a new open bill (only one is allowed
  per place), and a reopened bill would show as open on every screen, on the cloud, and to
  customers who still hold its QR code.
  (Replaced: trg_reservation_transaction_block_on_discharged, step 1 of
  trg_reservation_order_soft_delete and fn_reservation_discount_guard refused every
  bill-changing row, cancelled line and discount on a closed bill, and corrections were "not
  yet implemented".)

Trigger 3 — fn_reservation_check_balance (CLOSED BILL BALANCE RULE)
  CREATE CONSTRAINT TRIGGER trg_reservation_check_balance
    AFTER INSERT OR UPDATE ON Reservation
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION fn_reservation_check_balance();
  -- Runs at COMMIT. NEW is the row as it was at one change of it, so it reads the bill as it
  -- is at the end of the transaction (the transaction already holds the row's lock):
  SELECT final_total, paid, is_discharged INTO v_total, v_paid, v_closed
    FROM Reservation WHERE id_business = NEW.id_business AND id = NEW.id;
  IF v_closed AND v_paid <> v_total THEN
     RAISE EXCEPTION 'closed bill %.% must stay balanced: total %, paid %',
       NEW.id_business, NEW.id, v_total, v_paid
       USING ERRCODE = 'check_violation',
             DETAIL  = json_build_object('code','BILL_CLOSED','table','reservation','id',NEW.id)::text,
             HINT    = 'A closed bill changes only through correct_transaction, '
                       'write_off_debt, return_items or refund_bill.';
  END IF;
  -- No "paid above the total" check here: an open bill may be paid more than its total
  -- (OPEN BILL RULE), and a closed one is caught by the check above.
  IF v_paid < 0 THEN
     RAISE EXCEPTION 'bill %.%: paid would be %, below zero',
       NEW.id_business, NEW.id, v_paid
       USING ERRCODE = 'check_violation',
             DETAIL  = json_build_object('code','REFUND_TOO_BIG','table','reservation','id',NEW.id)::text,
             HINT    = 'A refund or a cancelled payment can never take back more than was paid.';
  END IF;
  RETURN NULL;
  -- Sync pushes and the LOCAL START download run with triggers off, so it never runs for
  -- them (SYNC PUSH SESSION RULE).

Composition with the totals triggers above:
  Both totals triggers (fn_reservation_apply_line,
  fn_reservation_recompute_discount) issue UPDATE Reservation SET final_total = …
  which fires fn_reservation_set_is_paid. is_paid recomputes automatically.


Why FOR UPDATE in both triggers:
  Two cashiers adding lines to the same bill at the same moment must never lose
  one line's money. Trigger A's UPDATE adds to the value on the row itself
  (total = total + …), and the row lock makes the second one wait and add to the
  first one's result. Trigger B reads total and profit, so it locks the bill
  before reading them (LOCK BEFORE READ).

Why two triggers and not one:
  Trigger A covers "a line was added or cancelled".
  Trigger B covers "the discount changed".
  Both work out final_total from the stored total and the discount, so they agree
  in any order (discount added before lines, after lines, or removed entirely).

Composition with the is_paid trigger (fn_reservation_set_is_paid):
  Both triggers issue UPDATE Reservation SET final_total = … which fires
  fn_reservation_set_is_paid (the bill row's BEFORE INSERT OR UPDATE trigger,
  Trigger 2 above, PAID FLAG RULE). is_paid recomputes automatically. No extra
  wiring needed. The whole chain per order line is: INSERT → Trigger A →
  UPDATE Reservation → the row's is_paid trigger → commit. Three hops, one
  transaction.

Removed from fn_place_order_line:
  It no longer writes total / final_total / profit / final_profit.
  fn_place_order_line's only jobs are: lock batches, split, INSERT rows.
  product.item_left is updated by the stock triggers
  (fn_product_finish_apply_movement → fn_product_apply_item_left),
  never by this function. Everything else is trigger-owned.
  Why: a second writer would count every sale twice (the trigger recounts
  18 → 16, then the function subtracts 2 again → 14). Its body shrinks by ~15 lines.

-----------------------------------------------------------------------------
Ledger immutability guards
-----------------------------------------------------------------------------

Nine append-only tables are documented in this schema:
  - The 5 money ledgers: reservation_transaction, invoice_transaction,
    product_finish_movement, add_take_money, expenditure.
  - The 4 history/audit logs: Log, product_price_history,
    exchange_rate_history, order_status (owner's decision 2026-11-22: an order's step
    is never edited, only a new step added).
All nine reject UPDATE and DELETE. The following trigger function
enforces it in the database — a write raises instead of silently
corrupting or erasing history.

fn_raise_immutable
  RETURNS TRIGGER LANGUAGE plpgsql AS $$
  BEGIN
    RAISE EXCEPTION
      '% is append-only: % is not allowed. Insert a reversal row instead.',
      TG_TABLE_NAME, TG_OP
      USING ERRCODE = 'check_violation',
            HINT    = 'Use cancel_transaction / cancel_movement / reversal row.';
  END $$;

Each of the 5 ledgers gets:

  CREATE TRIGGER trg_<table>_immutable
    BEFORE UPDATE OR DELETE ON <table>
    FOR EACH ROW EXECUTE FUNCTION fn_raise_immutable();

The 4 append-only history/audit tables get the same guard, explicitly:

  CREATE TRIGGER trg_log_immutable
    BEFORE UPDATE OR DELETE ON Log
    FOR EACH ROW EXECUTE FUNCTION fn_raise_immutable();

  CREATE TRIGGER trg_product_price_history_immutable
    BEFORE UPDATE OR DELETE ON product_price_history
    FOR EACH ROW EXECUTE FUNCTION fn_raise_immutable();

  CREATE TRIGGER trg_exchange_rate_history_immutable
    BEFORE UPDATE OR DELETE ON exchange_rate_history
    FOR EACH ROW EXECUTE FUNCTION fn_raise_immutable();

  CREATE TRIGGER trg_order_status_immutable
    BEFORE UPDATE OR DELETE ON order_status
    FOR EACH ROW EXECUTE FUNCTION fn_raise_immutable();

On the cloud only, the admin app's record of what each admin did gets it too (ADMIN TABLE RULE, 0378): a record an admin
could edit proves nothing.

  CREATE TRIGGER trg_admin_action_immutable
    BEFORE UPDATE OR DELETE ON admin_action
    FOR EACH ROW EXECUTE FUNCTION fn_raise_immutable();

Reversal rows are filled by a BEFORE INSERT trigger that assigns fields on
NEW before the row is written. No UPDATE statement is ever issued on any
ledger row — not by the app, not by any function. The BEFORE UPDATE OR DELETE
trigger above enforces this in the database: any attempt to edit a ledger
row raises 'append-only: UPDATE is not allowed' and the whole transaction
rolls back. Corrections remain new reversal rows.

-----------------------------------------------------------------------------
Overpay trigger
-----------------------------------------------------------------------------

ORDER: these overpay triggers (the customer-debt one on reservation_transaction, the two on
invoice_transaction) read NEW.amount_in_base_currency (the invoice ones read
NEW.amount_in_invoice_currency), which is set by trg_<table>_fill_base. Postgres runs BEFORE triggers in name order, so each
overpay trigger's name must sort after the fill trigger's name
(e.g. trg_reservation_transaction_overpay_debt runs after
trg_reservation_transaction_fill_base). Otherwise it reads NULL.

EFFECTIVE VALUES: for a cancellation row (id_reversed_transaction set), each overpay
trigger reads the type, the bill / invoice / customer and the amount from the ORIGINAL row
itself, found WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction:
v_type = original.type, v_reservation / v_invoice = original.id_reservation /
original.id_invoice, v_amount_base = original.amount_in_base_currency × -1. For a normal row:
v_type = NEW.type, v_reservation / v_invoice = NEW.id_reservation / NEW.id_invoice,
v_amount_base = NEW.amount_in_base_currency. This way the result never depends on whether the
reversal trigger has already run.

BILLS HAVE NO PER-ROW OVERPAY CHECK (closed decision): an open bill may be paid more than its
final_total (OPEN BILL RULE); a closed bill must balance and no bill may end an action with
paid below 0. Both are checked once, at the end of the action (CLOSED BILL BALANCE RULE,
Trigger 3). Example: bill 100,000, paid 100,000; a 20,000 dish is cancelled (bill 80,000)
while the bill is open: allowed, and close_bill gives the 20,000 back before closing. On a
closed bill the same cancel fails (BILL_CLOSED) unless return_items gives the money back in
the same call.
  (Replaced: a BEFORE INSERT trigger refused every row that took a bill's paid above its
  final_total. Together with "paid never below 0" it made a payment with change impossible to
  cancel in either order, and forced the change row before its payment, so change was refused
  as "insufficient funds" when the drawer held less than it.)

WHAT IS CHECKED for invoices (closed decision): every row that RAISES "paid", not only some
types. A row raises paid when its type is in the paid formula and v_amount_inv > 0, in the
invoice's currency (INVOICE SETTLEMENT RULE). That covers payments, write-offs AND
cancellations of refunds (a refund is negative, so cancelling it adds the money back).
  Why: an older version checked only payments. Example: invoice 100,000, paid 100,000; the
  supplier refunds 20,000 (paid 80,000) after 20,000 of goods were returned (invoice 80,000);
  a staff member then cancels the refund by mistake and paid becomes 100,000 on an 80,000 invoice.
  The drawer expects 20,000 that is not there.
  Rows that lower paid (a refund, a cancelled payment) cannot overpay; they are checked the
  other way: total paid may never go below 0, and a supplier refund or cancelled payment may
  never push net money paid (payments + refunds, excluding write_off: 0436) below 0
  (REFUND_TOO_BIG), by trg_invoice_transaction_overpay. Cancelling a write_off itself is still
  checked only against total paid >= 0.
  PAYING A SUPPLIER IN ADVANCE (closed decision): a normal 'payment' row (not a cancellation)
  on an invoice that has NO batch yet (no product_finish row with this id_invoice) is not
  checked: the goods have not arrived, so final_total is still 0. From the first batch on,
  every row that raises paid is checked as above.
    Why: suppliers are often paid before they deliver. Example: the owner creates invoice #88
    for Al-Noor and pays 500,000 IQD today (invoice.amount_paid 500,000, final_total 0); the
    meat arrives tomorrow (receive_stock), final_total becomes 500,000 and the invoice is
    exactly paid. Without this the payment is refused (OVERPAY), the cash can only leave the
    drawer as add_take_money, and tomorrow the invoice shows 500,000 still owed although it
    was paid.
    If the goods come to less (480,000), the invoice stays paid 20,000 above its total and the
    supplier owes us that (business_supplier_summary.total_due −20,000, "Negative = supplier
    owes us"); staff record the supplier's refund (record_invoice_payment, type 'refund') or
    the next goods on the same invoice. A write-off on an invoice with no goods stays refused:
    there is nothing to forgive yet.
    Safe against two tablets: the check reads "has a batch" after locking the invoice, and
    every new batch locks the same invoice first (fn_invoice_apply_stock), so a batch saved
    at the same second waits (LOCK BEFORE READ).

INVOICE PAID ABOVE TOTAL RULE (closed decision, owner 2026-12-08; 0254): a supplier invoice's total
may never go DOWN below what is already paid on it, whatever lowers it: a batch deleted
(delete_unused_batch), goods returned to the supplier (record_return_to_supplier), a batch
corrected (correct_batch), a discount (set_discount), or a row written straight into a table.
It is refused with OVERPAY and nothing is saved: staff record the supplier's refund first
(record_invoice_payment, type 'refund'), then make the change. Held by the table:
trg_invoice_paid_above_total, BEFORE UPDATE ON invoice WHEN final_total goes down and
amount_paid > the new final_total (DATABASE IS THE GATE RULE). It skips sync pushes (the shop
PC already checked it) and lets only the nightly recount through (app.reconcile, which writes
the true values whatever they are).
  Why: before 0254 only correct_batch and set_discount checked it, so a delete or a return left
  an invoice paid above its total. Example: Abu Ali's invoice of 100,000 is paid in full by card;
  staff delete its unused batch to enter it again under the right product; the invoice said 0
  owed, 100,000 paid, "paid", the Suppliers page showed Abu Ali owing us 100,000, and the
  crates entered again on a new invoice looked unpaid, so he could be paid twice.
  Also for money paid in advance: once goods are on the invoice its total never goes further
  down until the refund, not even by deleting or returning its last batch. Why: "no goods
  left" cannot tell money paid before the goods came from money paid for goods that were then
  deleted, and Abu Ali's invoice above has exactly one batch. A total that only goes up (goods
  received below what was paid in advance, PAYING A SUPPLIER IN ADVANCE) is never refused, and
  the table is the only check: correct_batch and set_discount have none of their own (0341).
  Why: their own check refused every change while the invoice was paid above its total, even
  one that raised it. Example: 500,000 paid to Abu Ali in advance, 100 crates of 400,000
  arrive; fixing them to 110 crates (440,000) was refused as "paid too much".

REMOVED SUPPLIER RULE (closed decision, owner 2026-12-09; 0259): a supplier is removed only once no
money is open with them, in any currency, and a removed supplier's invoices never change again.
  - update_supplier refuses a removal with SUPPLIER_OWED while any business_supplier_summary.total_due
    of theirs is above 0 (the business owes them: pay or write off first), else SUPPLIER_OWES_US while
    one is below 0 (paid in advance, or goods sent back before their refund: record the refund first).
    The table holds it too: trg_supplier_removed_owes_nothing, BEFORE UPDATE ON supplier when
    is_deleted becomes true. It locks the supplier's summary rows FOR SHARE, so a payment or a batch
    saving at the same second is waited for and counted (LOCK BEFORE READ).
  - A new invoice for a removed supplier, and anything that changes what one of their invoices is
    worth or has paid (a batch received, corrected, deleted or sent back, a payment, refund or
    write-off or its cancel, a discount), is refused with SUPPLIER_REMOVED by the invoice table itself:
    trg_invoice_supplier_removed_insert and trg_invoice_supplier_removed (BEFORE UPDATE when
    final_total or amount_paid changes), which read the supplier FOR SHARE.
  - Also when no money moves (0348): a batch received, corrected or deleted on their invoice, a return to them or its
    cancel, and a discount are refused by the rows themselves (fn_removed_supplier_stock_frozen), since the invoice guard
    sees only money. Example: 5 free crates added, or 10 crates corrected to 20 at the same total. Selling, using or writing
    off what their batches still hold goes on.
  - Their own row neither (0351): a name or an email changed after the removal is refused (trg_supplier_removed_frozen);
    removing them again changes nothing and answers as the first time.
  - All skip sync pushes (the shop PC already checked it) and the invoice guard lets only the nightly
    recount through (app.reconcile). A supplier removed before 0259 stays as it was.
  Why: a removed supplier leaves the Suppliers list and its "You owe" total, and their invoices can no
  longer be opened, so the money was hidden. Example: the owner removes Fresh Farms while 400,000 IQD
  is owed; the total drops by 400,000 and nobody can open the invoices to pay them. And without the
  second half, a tablet that still had a paid invoice of theirs open could record a refund of 50,000,
  so the business owes them again, out of sight.

LOW STOCK RULE (owner, 2026-12-15; 0353): a product sold from stock is Low once product.item_left is at or
below product.low_stock_limit (0368; replaced 0362, which added the batches up again for the same number), a number staff set for it on Inventory, in its own unit (set_low_stock_limit,
'receive_stock'). Empty means no warning. Inventory colours its row and its Low filter lists it, also when
none is left (its badge says Out). It only warns, never stops a sale. Expired units count as left (EXPIRED STOCK RULE). Example: 5 is set for rice in kg; at 5 kg
Inventory says Low, so the owner orders before it runs out. Why a number and not a share of the last
delivery: 24 kg of a 100 kg delivery is plenty, and 2 kg of a 5 kg one is not.

REMOVED PRODUCT RULE (closed decision, owner 2026-12-15; 0346): a product is removed only once nothing of
it is left in stock, and nothing puts stock back on a removed product.
  - The product table refuses a removal with PRODUCT_HAS_STOCK while product.item_left or any of its
    batches is above 0 (trg_product_removed_has_no_stock, BEFORE UPDATE when is_deleted becomes true):
    staff sell it, write it off, use it or send it back first. Expired units count too (EXPIRED STOCK RULE).
  - Nor while a product sold from stock is on an open bill (PRODUCT_ON_OPEN_BILL, 0352): the line could never be
    cancelled afterwards. Example: the last cola is on table 4 and Cola is removed.
  - Anything that would raise a removed product's stock is refused with PRODUCT_REMOVED and saves nothing,
    in the one function every change of stock passes through (fn_product_apply_item_left): a batch
    received, made or corrected up, a loss cancelled, an order line cancelled (put back or wasted), an
    online order cancelled, items brought back. The owner's decision: blocked completely, also the money
    back that goes with returned items; a removed product is never brought back (update_product).
    Money alone can still go back with refund_bill.
  - A dish made in the kitchen has no stock, so neither half touches it.
  - Both skip sync pushes (the shop PC already checked it), and the second lets the nightly recount
    through (app.reconcile). A product removed before 0346 with stock left stays as it was.
  Why: a removed product leaves Inventory, so its units could no longer be written off or sent back and
  their value vanished, while the supplier's invoice still counted them. Example: the owner removes Cola
  with 10 cans left; or removes it at 0, and then the damage of 10 cans is cancelled: 10 cans in stock
  that no screen shows.

BEFORE INSERT on invoice_transaction,
if v_type IN ('payment','refund','write_off') AND v_amount_inv > 0:
  (v_amount_inv = NEW.amount_in_invoice_currency; on a cancellation row
   original.amount_in_invoice_currency × -1, EFFECTIVE VALUES above)

  LOCK the invoice FOR UPDATE: WHERE id_business = NEW.id_business AND id = v_invoice

  IF v_type = 'payment' AND NEW.id_reversed_transaction IS NULL
     AND NOT EXISTS (SELECT 1 FROM product_finish
                     WHERE id_business = NEW.id_business AND id_invoice = v_invoice)
     THEN RETURN NEW;   -- PAYING A SUPPLIER IN ADVANCE: no goods yet, nothing to compare
  END IF;

  -- Compare in the INVOICE's currency (INVOICE SETTLEMENT RULE): final_total and every
  -- row's amount_in_invoice_currency are in it, so a rate change can never make them differ.
  unpaid_now = final_total - COALESCE(SUM(amount_in_invoice_currency), 0)
               WHERE id_business = NEW.id_business
               AND id_invoice = v_invoice
               AND type IN ('payment','refund','write_off')

  IF v_amount_inv > unpaid_now
     THEN RAISE EXCEPTION 'overpay: invoice final_total=%, paid=%, attempted=%', ...
          USING ERRCODE = 'check_violation', DETAIL = json_build_object('code','OVERPAY','table','invoice','id',v_invoice)::text   -- ERROR LAYERS RULE

BEFORE INSERT on invoice_transaction,
if v_type IN ('payment','refund','write_off') AND v_amount_inv < 0:
  (a supplier refund, or a cancelled payment or write-off: it lowers amount_paid)

  LOCK the invoice FOR UPDATE: WHERE id_business = NEW.id_business AND id = v_invoice

  paid_now = COALESCE(SUM(amount_in_invoice_currency), 0)
             WHERE id_business = NEW.id_business AND id_invoice = v_invoice
             AND type IN ('payment','refund','write_off')
  money_paid_now = COALESCE(SUM(amount_in_invoice_currency), 0)
             WHERE id_business = NEW.id_business AND id_invoice = v_invoice
             AND type IN ('payment','refund')

  IF paid_now + v_amount_inv < 0
     THEN RAISE EXCEPTION 'invoice %: paid would be %, below zero', ...
          USING ERRCODE = 'check_violation', DETAIL = json_build_object('code','REFUND_TOO_BIG','table','invoice','id',v_invoice)::text   -- ERROR LAYERS RULE
  -- 0436: a supplier refund or cancelled payment may never exceed actual money paid (write_off moved no money)
  IF v_type IN ('payment','refund') AND money_paid_now + v_amount_inv < 0
     THEN RAISE EXCEPTION 'invoice %: money paid would be %, below zero', ...
          USING ERRCODE = 'check_violation', DETAIL = json_build_object('code','REFUND_TOO_BIG','table','invoice','id',v_invoice)::text   -- ERROR LAYERS RULE
  -- Checked at once: an invoice has no change row, so it never passes below 0 on the way.
  -- Why: a supplier refund bigger than what was paid would put cash in the drawer that never
  -- came, and a cancelled payment that was already refunded would count the money twice.


BEFORE INSERT on reservation_transaction (trg_reservation_transaction_overpay_debt):
1. PAID DEBT STAYS (0140): if v_type = 'debt' AND v_amount_base < 0 (a cancelled or reduced debt):
   lock Reservation and business_customer FOR UPDATE, compute v_owed = fn_bill_open_debt(...).
   IF v_owed + v_amount_base < 0 → RAISE DEBT_ALREADY_PAID (cancel the customer's payment on this bill first).
2. DEBT OVERPAY: if v_type IN ('debt_payment', 'debt_write_off') AND v_amount_base > 0:
  -- (A cancelled debt_payment or debt_write_off, and a negative debt_write_off from MONEY
  --  BACK step 3, raise what is owed, so they cannot overpay.)

  -- What is still owed on THIS bill (BILL DEBT RULE), with the bill and then the customer row
  -- locked (v_reservation: the original's bill for a cancellation row, EFFECTIVE VALUES):
  PERFORM 1 FROM Reservation
   WHERE id_business = NEW.id_business AND id = v_reservation FOR UPDATE;
  PERFORM 1 FROM business_customer
   WHERE id_business = NEW.id_business AND id = NEW.id_business_customer FOR UPDATE;
  v_owed := fn_bill_open_debt(NEW.id_business, v_reservation, NEW.id_business_customer);
  -- 0258, 0436: a new debt_payment with change in another currency may cover open debt plus
  -- app.payment_change_base ONLY when open debt v_owed > 0.

  IF v_amount_base > v_owed
     THEN RAISE EXCEPTION 'debt overpay: bill owes %, attempted %', ...
          USING ERRCODE = 'check_violation', DETAIL = json_build_object('code','DEBT_OVERPAY','table','business_customer','id',NEW.id_business_customer)::text   -- ERROR LAYERS RULE
-----------------------------------------------------------------------------



Reversal trigger for Expenditure:
BEFORE INSERT on Expenditure, if id_reversed_transaction is set:
  look up original row
  reject if original is itself a reversal
  overwrite id_business, id_expenditure_type, id_currency, exchange_rate, payment_method,
          id_staff, id_staff_receiver, recipient_name from original
  set amount = original.amount × -1
  set amount_in_base_currency = original.amount_in_base_currency × -1
  (REVERSAL RULE below)

Reversal trigger for add_take_money:
BEFORE INSERT on add_take_money, if id_reversed_transaction is set:
  look up original row
  reject if original is itself a reversal
  overwrite id_business, id_currency, exchange_rate, id_staff, is_tip_payout, payment_method from original
  set amount = original.amount × -1
  set amount_in_base_currency = original.amount_in_base_currency × -1
  (REVERSAL RULE below)

REVERSAL RULE (closed decision) — the four money ledgers (reservation_transaction,
invoice_transaction, expenditure, add_take_money):
  - A cancellation row copies id_currency, exchange_rate, payment_method (on the tables
    that have one, PAYMENT METHOD RULE) and id_staff from the ORIGINAL
    row, never from what the app sends. On a cancellation the app sends only
    id_reversed_transaction (and a note). id_currency is NOT NULL, which still works:
    the BEFORE INSERT trigger fills it before the constraint is checked.
    Why the currency: each currency has its own drawer (business_summary.balance, native
    amounts). A $50 USD payment cancelled while the app's currency picker shows IQD
    would be saved as −5,000 IQD: the USD drawer would still show the $50 that is gone,
    the IQD drawer would show 5,000 IQD less than is in it, and if the IQD drawer was
    nearly empty the cancellation would fail with "insufficient funds".
    Why the staff member: id_staff feeds each staff member's balance. If Ahmed took
    the $50 and Sara cancels it, the cancellation belongs to Ahmed, so his balance
    returns to 0 and Sara's is untouched; each balance matches the money that person
    actually handled.
    Why the method: a 300,000 IQD card payment cancelled as cash would take 300,000
    out of a drawer it never entered.
  - Who pressed cancel is recorded by cancel_transaction in a Log row (id_staff =
    the staff member who cancelled), so it is never lost.


-----------------------------------------------------------------------------



Image cap trigger for product_img:
BEFORE INSERT on product_img:
  -- lock the product row first so two simultaneous uploads cannot both pass the check
  PERFORM 1 FROM product WHERE id_business = NEW.id_business AND id = NEW.id_product FOR UPDATE;
  cnt = SELECT COUNT(*) FROM product_img
        WHERE id_business = NEW.id_business AND id_product = NEW.id_product
  IF cnt >= 3
     THEN RAISE EXCEPTION 'product % already has 3 images (max)', NEW.id_product
          USING ERRCODE = 'check_violation', DETAIL = json_build_object('code','MAX_IMAGES','table','product','id',NEW.id_product)::text   -- ERROR LAYERS RULE


-----------------------------------------------------------------------------


#############################################################################
        NAMING — Reservation vs booking (READ BEFORE CODING)
#############################################################################
- `booking`   = a calendar entry. "Table 5 is booked Friday 5pm." It does
                not hold money itself and has no bill field. It exists so the
                owner can see the schedule and staff know the guest is coming.
                Has status: pending → arrived / cancelled / no_show.

- `Reservation` = a bill. Created when the customer is physically here, when
                  an online order is approved, or when a booking takes a
                  deposit (BOOKING DEPOSIT RULE). Money is owed or held on it.
                  Order lines, discounts, transactions, profit — all belong
                  to Reservation.

RULE 1: booking is a calendar. Reservation is a bill. The only link is
        Reservation.id_booking, set on a deposit bill (BOOKING DEPOSIT RULE).

RULE 2: booking NEVER has id_reservation. The link goes one way only, from
        the bill to its booking (Reservation.id_booking), so a booking without
        a deposit needs nothing and a booking has at most one bill (UNIQUE).

RULE 3: When a booked customer arrives:
        - no deposit: staff open a normal bill (open_bill) and mark the
          booking 'arrived' (mark_booking_arrived);
        - with a deposit: mark_booking_arrived puts the place staff pick (the booked one first) on the
          deposit bill; that bill becomes the guest's normal bill.

RULE 4: Child tables (reservation_order, reservation_transaction,
        reservation_discount) NEVER reference booking. Only Reservation.

RULE 5: If you are writing INSERT INTO Reservation for something that has
        not happened yet → STOP. You want `booking`. The one exception is
        open_booking_bill, which opens a deposit bill with no place.

RULE 6: If you are writing INSERT INTO booking for someone already here →
        STOP. You want `Reservation`.

BOOKING OVERLAP RULE (closed decision, 2026-11-22): a place cannot be booked twice for overlapping times.
create_booking and update_booking refuse (BOOKING_OVERLAP, nothing saved) a booking whose [booked_for, departure_at)
overlaps another pending or arrived booking of the same place. Only bookings with an end time count: a restaurant
booking without one ("table 5 at 19:00") is never refused, so a table can be booked at 17:00 and at 21:00. Cancelled
and no-show bookings free their time. Touching ends are allowed (one stay ends at 12:00, the next starts at 12:00).
The check is fn_booking_overlap_check, which locks the place first (LOCK BEFORE READ), so two receptionists booking the
same room at the same second get one booking.
  The table itself refuses it too (0067): the exclusion constraint booking_no_overlap_excl (DATABASE IS THE GATE RULE).
  The function checks first only so staff get the friendly BOOKING_OVERLAP.
  Why: Example: a hotel booked room 12 for Mr Ali Monday to Wednesday and for Mrs Huda Tuesday to Thursday, both with
  deposits; Mrs Huda arrived Tuesday evening to a full hotel and a refund.

BOOKING DEPOSIT RULE (closed decision): money paid before the guest arrives (a hotel room,
a clinic visit, a restaurant event) is a normal payment on the guest's bill, opened early.
  - open_booking_bill(id_booking) opens the bill: id_booking set, id_place NULL (no table
    or room looks taken before the guest arrives), order_type 'on_site'. The deposit is
    then a normal record_payment on it (an open bill may be paid more than its total,
    OPEN BILL RULE).
  - Arrival (mark_booking_arrived): the bill gets the place staff pick (the booked one first), and the stay,
    dishes or visit are added to it as usual. Checkout asks only for what is left.
  - Cancelled or no-show: the booking cannot be marked so while its bill is open
    (BOOKING_BILL_OPEN). Staff first settle the bill: give the deposit back (close_bill
    saves the refund of what was paid above the total, CLOSED BILL BALANCE RULE; a deposit
    paid by card goes back to the card, CASH BACK RULE), or keep
    it by adding the business's fee item (e.g. "No-show fee" or one room night, a normal
    product with its own price) and then close_bill: anything paid above the fee is given
    back, and a fee above the deposit is collected or left as debt, as on any bill. Closing the bill ends the
    booking by itself (BOOKING ENDS WITH ITS BILL RULE, below).
  Why: a deposit is a payment that arrives early. On the bill, the drawer, currency,
  cancel, correct, refund, sync and the nightly checks already work; a separate deposit
  table would be a second payment system that every money check must also read.
  Example: a guest books room 12 for next week and pays 100,000 IQD. open_booking_bill
  opens bill 501 (id_booking = the booking, id_place NULL); record_payment 100,000
  (reservation.paid 100,000). At check-in mark_booking_arrived sets id_place = room 12;
  the stay is added (final_total 300,000); at checkout the guest pays 200,000 and the bill
  closes balanced. If the guest cancels instead, close_bill gives the 100,000 back.
  (Replaced: "booking does NOT create a bill, does NOT hold money", "No FK between them",
  "no link, no merge": a booking deposit had nowhere to go, so the cash was in the drawer
  and the system knew nothing about it.)
  BOOKING ENDS WITH ITS BILL RULE (owner, 2026-12-10; 0282): when a booking's deposit bill closes
  (reservation.is_discharged becomes true) while booking.status = 'pending', the booking ends with it:
  booking.status = 'cancelled' before booking.booked_for, 'no_show' from then on; booking.cancelled_at = now,
  booking.id_staff empty (the system did it). An arrived booking is left alone. Held by the table
  (trg_reservation_end_booking), so every way a bill closes ends its booking; skipped for sync pushes, since the
  shop PC's booking change arrives by sync on its own.
  Why: a booking has only one bill (reservation.id_booking is unique), so a closed one can take no more deposit,
  and the booking stayed 'pending', holding its table and time. Example: a booking pays a 20,000 deposit and staff
  close its bill: a new booking at the same table and time was refused (BOOKING_OVERLAP). Now the booking is
  'cancelled', the table is free, and if the customer still comes, staff make a new booking.
  Why the time decides: closed before the booking's time, the customer cancelled; after it, they did not come.
#############################################################################


#############################################################################
        DISCOUNT CALCULATION (one discount per reservation / invoice)
#############################################################################
Applies to: reservation_discount, invoice_discount

No stacking. At most ONE discount row per reservation (or invoice).

Given `total` in the row's NATIVE currency (a plain number, MONEY IS A NUMBER RULE), and one discount row:

  Native currency per table:
    reservation_discount  → BASE currency  (Reservation.total is base;
                            reservation_order.price_sell and product_price.price
                            are stored in base currency)
    invoice_discount      → INVOICE currency  (Invoice.total is in Invoice.id_currency;
                            product_finish.cost of a batch with an invoice is in the
                            invoice's currency)

  The formula is identical in both cases — it operates on whatever unit
  `total` is already in, and `discount.value` must be in that same unit.

  if no discount row exists:
      final_total = total

  if discount.type = 'amount':
      final_total = MAX(0, total - discount.value)

  if discount.type = 'percent':
      final_total = total - ROUND(total * discount.value / 100, 3)
      # ROUND half away from zero to 3 decimals (ROUNDING RULE)

final_profit (reservations only):
    = final_total - cost
    where cost = SUM of ROUND(reservation_order.quantity × reservation_order.price_buy, 3)
                 per line, WHERE is_deleted = false (0 with no active line; kept on the
                 bill as total − profit by fn_reservation_apply_line)
    — price_buy is always base currency (see fn_place_order_line rule), so
    final_profit is always in base currency. Deleted lines are excluded from
    cost just as they are from total — otherwise profit shows cost for goods
    that were never billed.

  Invoices have no profit column — supplier cost is captured once as
  product_finish.cost; the margin is realized on the sale side via
  reservation_order.price_buy / price_sell.

Constraint:
  discount.value > 0
  if type = 'percent' → value > 0 AND value <= 100  (decimals allowed, e.g. 12.5%)
#############################################################################



#############################################################################
        CUSTOMER ORDER TRACKING STATUS RULES
#############################################################################
Two order types: 'delivery', 'takeaway'.

delivery  → preparing → done → shipping → delivered
takeaway  → preparing → done → picked_up

Valid transitions only:
  preparing  → done
  done       → shipping    (delivery only)
  done       → picked_up   (takeaway only)
  shipping   → delivered   (delivery only)
  preparing  → cancelled   (cancel_online_order, staff only, with a reason)
  done       → cancelled   (same)

Rules:
  1. 'shipping' / 'delivered' are valid ONLY when order_type = 'delivery'.
  2. 'picked_up' is valid ONLY when order_type = 'takeaway'.
  3. Status is a one-way street — no going backwards. 'cancelled', 'delivered' and
     'picked_up' are final. Once an order is 'shipping' or handed over it can no longer be
     cancelled.
     Why 'cancelled' exists: without it, an approved order that staff cancel (the customer
     phoned, the kitchen ran out) keeps showing "Preparing" in the customer's app forever.
  4. customer_order_tracking.status is a CACHE of the latest order_status row.
     On insert into order_status → trigger updates customer_order_tracking.status.
  5. On-site orders (order_type 'on_site') do NOT use this table (the customer is at the
     business; staff hand it over).
  6. Closing the bill finishes the order: close_bill moves it to 'picked_up' or 'delivered'
     (step 3b of close_bill) and refuses while it is still 'preparing' (ORDER_NOT_READY).
#############################################################################


#############################################################################
        BUSINESS_CUSTOMER — FIND OR CREATE (READ BEFORE CODING)
#############################################################################
business_customer is per-tenant. It is NOT Customer (global app account).

Before creating a new business_customer, ALWAYS search:
  1. If person has a registered Customer account:
       SELECT id FROM business_customer
       WHERE id_business = ? AND id_customer = ?
  2. Else if phone_number is provided:
       SELECT id FROM business_customer
       WHERE id_business = ? AND phone_number = ?

Found → reuse. Not found → INSERT, but only under a name no other active customer of the business has
(CUSTOMER NAME RULE, below).

CUSTOMER NAME RULE (owner's decision, 2026-12-05, 0233, 0234): within one business, two customers not removed never share
a name, capitals and spaces at the ends ignored ("Omar", "omar " and "OMAR" are one name). No number or mark is ever added
to a name: when the name is taken, staff pick that customer from the list (the Bill's debt part and the Customers page
filter it as they type), or type the person's full name ("Omar Saleh"). Held by the table (the unique index
business_customer_name_key); find_or_create_business_customer, update_business_customer, and fn_close_debt
check first and answer CUSTOMER_NAME_TAKEN (app customers link through confirmed debt requests in fn_close_debt,
DEBT CONFIRMED FIRST RULE, 0235). A removed customer's name is free again.
Two businesses may use the same names.
  Why: with two "Omar", staff cannot tell whose debt is whose. Example: Omar owes 10,000; a close was refused after the
  cashier typed "Omar" as a new customer, and on the next try a second "Omar" was added; his debts were split over two
  people. Now the second is refused, and the cashier picks the Omar already in the list.

If the person is a registered Customer taking debt:
  the business_customer with id_customer = Customer.id is found or made by close_bill from the debt request the
  customer confirmed (DEBT CONFIRMED FIRST RULE), with the name and phone they shared; never typed or picked by staff.
  NEVER leave id_customer = NULL for a registered customer.
  With no internet (hybrid), the customer's answer cannot be read: staff record the person as a customer without the app
  (name and phone) instead, or take a payment.

DEBT RULE (closed decision): what a customer owes is their debt rows minus their debt payments.
  - A 'debt' row (close_bill) holds the bill (id_reservation) and who owes it
    (id_business_customer).
  - Paying back is a 'debt_payment' row for the same customer, on the bill staff choose: the
    full amount owed on that bill, or part of it; the rest is paid later the same way.
  - What the customer still owes = SUM of their 'debt' rows - SUM of their 'debt_payment'
    and 'debt_write_off' rows (WHERE id_business_customer = that customer).
  - BILL DEBT RULE (closed decision): each bill is paid back on its own. A 'debt_payment' or
    'debt_write_off' can never be more than the bill's open debt for that customer: SUM(amount_in_base_currency) of that bill's 'debt'
rows minus its 'debt_payment' and 'debt_write_off' rows, for that business_customer
(cancellation rows included);
    otherwise DEBT_OVERPAY. A bill with no debt of that customer has 0 open, so nothing can be
    paid on it. That number is fn_bill_open_debt(id_business, id_reservation,
    id_business_customer), the one place it is written; the bill is locked before it is read.
    Why: the payment says which bill it pays, and the report "what was paid for" reads it.
    Example: Ahmed owes 30,000 on bill 12 (a jacket) and 20,000 on bill 20 (shoes). He pays
    30,000 "for the jacket", and the cashier taps bill 7, a stranger's old bill. His total was
    right, but bill 12 still showed "not paid back" and bill 7 showed a debt payment it never
    had. Now the payment on bill 7 is refused, and a payment on bill 12 can be at most 30,000.
    (Replaced: a payment was checked only against what the customer owed in total.)
  - PAID DEBT STAYS (0140): the same check the other way. A debt that goes down (cancelled, moved to another customer by
    correct_transaction, or given back by MONEY BACK) can never leave less owed on its bill than that customer already paid
    or was forgiven on it: otherwise DEBT_ALREADY_PAID, "cancel that payment first". Held by the table's own trigger
    (trg_reservation_transaction_overpay_debt), so every function that lowers a debt follows it.
    Why: the payment says which bill it pays. Example: Ahmed (no app account, added by name) owes his own bill 101 (1,500);
    Omar's dinner, bill 102 (1,500), is put on Ahmed's tab by mistake, and Ahmed pays 1,000 on bill 102. If the cashier then
    moves bill 102's debt to Omar, Ahmed's 1,000 stays on a bill he no longer owes, and bill 101 keeps showing 1,500 owed:
    paying it in full is refused, and paying his real 500 leaves bill 101 showing 1,000 unpaid forever. The customer's total
    check (debt >= 0) caught it only when he owed nothing else. Now staff cancel the payment, move the debt, then record the
    payment again on bill 101.
  - business_customer.debt holds that number. Only the trigger fn_business_customer_debt
    writes it: a 'debt' row adds to it, a 'debt_payment' or 'debt_write_off' row takes from
    it, a cancellation row undoes its original. Nobody edits it by hand; the nightly recount
    checks it.
  - Forgiving a debt (write_off_debt) is a 'debt_write_off' row for the customer: no money
    moves and the bill does not change.
  - A returned item or a refund on a bill with a debt first takes its value off the debt: a
    'debt' row with a negative amount (its sum still counts as a 'debt' row above, so it
    lowers both what the customer owes and the bill's paid); what was forgiven of that debt
    is taken back next (a negative 'debt_write_off' with a negative 'debt' row); only the
    rest is given back as money (MONEY BACK, at CORRECTIONS). It never takes off more than
    the customer still owes, so business_customer.debt never goes below 0.
  Example: Ahmed's bill 12 ends with a 30,000 debt; he pays 10,000 on Monday and 20,000 on
  Friday: 30,000 - 10,000 - 20,000 = 0, so he owes nothing.
  (Replaced: a write-off cancelled the debt row and entered it again lower, with a
  'write_off' row on the bill.)

Debt only on an active customer:
  A 'debt' row (close_bill, correct_transaction) is refused with CUSTOMER_INACTIVE when the
  customer is inactive or removed (is_active = false or is_deleted = true). Those functions
  lock the bill first, then the customer (LOCK BEFORE READ order: bill → business_customer).
  A customer who still owes anything cannot be removed (is_deleted = true): CUSTOMER_HAS_DEBT.
  A debt never goes below 0 and a removed customer's debt never changes (the table rules on business_customer). A cancel or
  a move that would break them is refused with DEBT_ALREADY_PAID (part of the debt was paid: cancel that payment first)
  or CUSTOMER_REMOVED (0130). The same holds on each bill, even while the customer owes other bills (BILL DEBT RULE, PAID
  DEBT STAYS, 0140). Example: Ahmed's 1,500 tab was Omar's meal and Ahmed already paid 1,000 of it; moving it to Omar is
  refused until the cashier cancels Ahmed's 1,000.
  Why: a debt on a hidden customer is never collected. Example: the owner removes a duplicate
  "Ahmed (old)"; a cashier picks him at closing for a 25,000 debt, and nobody ever sees it.

DEBT FROM JOIN RULE (replaced 2026-12-05, 0235, by the DEBT CONFIRMED FIRST RULE below): a debt on a customer with the app
was allowed when they had joined the bill by its QR code. Joining is no longer enough: the customer confirms first
(read_bill_joins and find_or_create_app_business_customer were dropped in 0440).

DEBT CONFIRMED FIRST RULE (closed decision, owner, 2026-12-05, 0235–0237, strict, every business type): a debt on a customer
with the app exists only once the customer agreed to it on their phone. The bill stays open until then.
  1. Staff choose who owes it among the guests with the app seated at the bill, by the nickname the other guests see
     (list_bill_debts): never a phone, an email or the account's name. Why: a waiter must not be able to read the phone
     numbers of everyone who scans a table's code. Example: Omar, Sara and Lana sit at table 5; the cashier sees "omar_s",
     "sara" and "Guest 3", nothing more.
  2. Staff ask one of them for an amount (ask_debt, take_payment): a debt_request row (cloud only, never synced), 'pending',
     and a push "Riva asks you to confirm a debt of 10,000 IQD" (PUSH RULE). One open request per guest (DEBT_ALREADY_ASKED);
     a guest who left the table is not asked (CUSTOMER_LEFT); a closed bill neither (BILL_CLOSED).
     Nor a guest who is an inactive customer of this business (CUSTOMER_INACTIVE, 0287), since step 5 would refuse their
     debt. Why here: otherwise they say yes on their phone for nothing. Example: the owner turned Omar's Active off; Omar
     confirmed 30,000 and Close refused it. The message says how to allow it: Active on in Customers → Edit, or take payment.
  3. The customer confirms, choosing one of their own phones the business may call, or denies (answer_debt_request, the
     bell in the customer app). The same answer again answers the same; the other answer afterwards is
     DEBT_ALREADY_ANSWERED; a request that ended is DEBT_REQUEST_ENDED; confirming without a phone is PHONE_REQUIRED, and
     from an account with no name yet (made with Face ID, which asks none: PASSKEY SIGN-UP RULE) NAME_REQUIRED (0289): the
     bell's card then says "Add your name". The debt_request guard holds it for the table too: a request is confirmed
     only with the customer's own name. Why: staff call about the debt by name. Example: a Face ID account with no name
     confirmed 40,000, and the cashier's list said "App customer", a name nobody can call.
  4. Only then do staff see the customer's name and the phone they chose (list_bill_debts), so they can call them if the
     debt is never paid. Why: the phone is shared for this one debt, by the customer's own choice. Example: Omar confirms
     10,000 IQD; the cashier sees "Omar Saleh · 0770 123 4567" and closes the bill on him.
  5. close_bill takes the confirmed request (p_id_debt_request), never a business customer: the debt is exactly the amount
     confirmed (DEBT_AMOUNT_CHANGED), in the base currency; a request still waiting is DEBT_NOT_CONFIRMED, a denied one
     DEBT_DENIED, one taken back or of another bill NOT_FOUND. It finds or makes the business customer of that account,
     named as the account (CUSTOMER NAME RULE: a name taken → CUSTOMER_NAME_TAKEN, and staff type the full name, p_name),
     and saves the phone they shared on it when no other customer has it. The debt row names its request
     (reservation_transaction.id_debt_request, UNIQUE: one debt per request).
  6. Staff take a request back while the bill is open (remove_debt_request): waiting, confirmed or denied, so the guest can
     be asked again, e.g. for another amount. One already used is DEBT_ALREADY_USED. The shared phone is erased.
  7. When the bill closes, the request its debt was made from becomes 'used' and every other open one 'closed', their phones
     erased (fn_discharge_join_tables). A deleted account closes its open requests and erases their phones
     (CUSTOMER ACCOUNT DELETION RULE).
  8. Held by the tables (DATABASE IS THE GATE RULE): trg_reservation_transaction_debt_join refuses a positive debt on a
     business customer with id_customer unless it names a confirmed request of this bill, for this customer and amount
     (DEBT_NEEDS_CONFIRMATION, DEBT_NOT_CONFIRMED, DEBT_DENIED, DEBT_AMOUNT_CHANGED, NOT_FOUND); a request on a customer
     without the app is INVALID_VALUE; correct_transaction moving a debt onto an app customer is refused the same way.
     trg_debt_request_guard holds the request's own life: born 'pending' with no name or phone, only forward (pending →
     confirmed, denied, removed, closed; confirmed → used, removed, closed; denied → removed; removed or closed → used only
     after a confirmation), what was asked never changes, a name and a phone only with the confirmation.
  9. Hybrid: the requests are the cloud's. The shop PC passes a tablet's list, ask and remove on to the cloud for the staff
     member it checked (list_bill_debts_server, ask_debt_server, remove_debt_request_server; shop-pc/server/src/cloud/debts.ts),
     and the cloud's staff functions refuse a hybrid business (HYBRID_READ_ONLY). Closing on a request, the shop PC's own
     trigger first refuses with DEBT_NEEDS_INTERNET naming the bill; the program reads the bill's requests (read_bill_debts)
     and runs the call once more with them in app.bill_debts. No internet: DEBT_NEEDS_INTERNET reaches the tablet, and staff
     take a payment or put the debt on a customer without the app. A request the shop PC used before the cloud heard of it
     and then taken back becomes 'used' when the debt reaches the cloud. Why in the shop PC's table too: hybrid writes are the
     shop PC's, and a function that forgot the check could put a debt on anyone.
  10. Customers without the app are not affected: a business customer by name and phone takes debt as before. Rows that
      only lower a debt (payments, forgiving, MONEY BACK, cancellations) are not checked.
  11. Lock order: every staff writer of a request (ask, remove, close) locks the bill first; the request is held by its bill.
      The customer's answer locks only the request; an account deletion locks the Customer row, then its requests.
  Why: a debt is money a person is told they owe. Joining the table proved the person sat there, not that they agreed to
  pay later. Example: four friends at table 5 leave; the cashier puts the whole 60,000 bill on Sara, who had only scanned the
  menu. Now Sara's phone asks her first, she denies, and the bill stays open until someone pays or agrees.
  (Replaced: DEBT FROM JOIN RULE, above.)
DEBT CONFIRMATION RULE (closed decision, owner's design, 2026-11-23): a debt counts against a customer's app account only
once the customer confirmed it. Every positive 'debt' row (not a cancellation) on a business customer linked to an app
account makes a question for that customer, saved on the cloud in debt_confirmation (cloud only): "Riva's restaurant says
you owe 50,000 IQD for the bill of 23 Nov. Confirm or deny." Best moment: at the table, right when the bill is closed on
debt, like signing a tab.
  1. The question is made by the cloud's own trigger trg_reservation_transaction_debt_confirmation (AFTER INSERT ON
     reservation_transaction). Unlike the cloud's other triggers it runs for sync pushes too, so a debt made on the
     shop's PC, or written there by hand, is asked about like any other. It writes only its own cloud-only table, so
     the pushed rows are still saved exactly as sent and sync never stops. A retried push asks once (UNIQUE). A link to
     an account that does not exist or was deleted asks nobody.
  2. The customer answers with answer_debt (confirm or deny). The answer is final (DEBT_ALREADY_ANSWERED); the same
     answer again returns the first result. It is allowed also for a closed business, so a customer can always deny.
  3. The answer is never a field on the debt row: that row belongs to the business and, in hybrid mode, is written by
     the shop's PC, which could fake it; a customer never changes a business's records (BUSINESS ISOLATION RULE point
     5). Only the cloud's trigger and the customer write debt_confirmation; no login writes it directly.
  4. A denial changes nothing in the business's books: the bill is closed and must stay balanced (CLOSED BILL BALANCE
     RULE). The debt is marked disputed on the owner's screen; the owner cancels a wrong one with the existing
     correction tools, or talks to the customer about a real one. No answer: it stays "not confirmed", and the owner
     sees that too. A deleted account's question stays unanswered.
  5. Customers see debts only through list_my_debts (each question with its business, bill, amount, what is still
     owed on that bill today and the answer); they have no read on the business's debt rows (a guard test). A debt row
     that was reversed/moved (id_reversed_transaction = t.id, e.g. fixed with correct_transaction or cancel_transaction)
     is excluded from list_my_debts, list_my_visits, answer_debt and start_debt_payment (0432). Staff who
     handle debts (take_payment, manage_customers, corrections) and the business's active local server read the
     answers through RLS; Realtime sends them at once (REALTIME RULE).
  6. A debt made from a confirmed request (DEBT CONFIRMED FIRST RULE, 0235) was already agreed: its question is saved
     'confirmed' at once, with no push, when the cloud finds that request confirmed for the same bill, customer and amount.
     Every other debt on an app account (one from before 0235, or pushed by a shop PC still on an older version) is asked
     as before.
  7. Debts someone had before they used the app (by name and phone) are not on their app account, so nothing is asked.
  Why: in hybrid mode the shop's PC is the source of truth and the cloud saves its rows as sent, so someone who opens
  the PC's database can write a debt by hand on any app customer. Example: at night someone puts Ali's 50,000 IQD bill
  on Sara's account; it syncs. Sara's app asks her to confirm it, she denies, and Riva sees "Sara denies this debt".
  Nothing counts against Sara. (Replaced: hiding debts on bills the customer never joined; owner's decision.)
#############################################################################




#############################################################################
        PLACE STATUS — DERIVED, NOT STORED (READ BEFORE CODING)
#############################################################################
place.status stores ONLY 'available' or 'not_available'.
It describes whether the table EXISTS for use at all.

Do NOT store 'reserved' or 'checked out' on the table.
The UI computes the live display state by combining three sources:

  derived_state =
    'not_available'  if table.status = 'not_available'
    'seated'         if EXISTS active Reservation (is_discharged = false)
    'reserved'       if EXISTS upcoming booking (status='pending' AND booked_for >= now())
    'available'      otherwise

All four can be shown together, e.g. on a table card:
  "Table 5 — available now · booked 5pm · booked 7pm"
  This is the exact use case in the schema comment; deriving it live
  is the only way to keep it correct without triggers fighting
  every booking/reservation change.
#############################################################################


#############################################################################
        PRODUCT_FINISH — SOURCE (READ BEFORE CODING)
#############################################################################
Every batch is bought from a supplier, on its invoice (id_invoice). Only a batch made in-house before 0371 has none
(STOCK FROM AN INVOICE RULE). The source column ('purchase' or 'production') was removed in 0372 (owner, 2026-12-19):
it only repeated whether id_invoice is set.

FEFO/FIFO ignores the invoice — it only cares about expiry_date then created_at.

Cost comparison:
  - Suppliers: the batches with an invoice (id_invoice IS NOT NULL), grouped by id_supplier via invoice.
  (Replaced 2026-12-19: "Buy vs make", the cost of 'purchase' batches against 'production' ones; no batch is made any
  more, and what the kitchen makes has its cost in product_prep.)
#############################################################################



#############################################################################
        SPLIT-PRINTING RULE (READ BEFORE CODING)
#############################################################################
When FEFO/FIFO splits a single order line across multiple batches:
  - The FIRST row (the first batch taken in FEFO/FIFO order, not necessarily the
    largest) is the PARENT (parent_order_id = NULL).
  - Every subsequent row has parent_order_id pointing at the parent row.
  - Each row still has its own id_product_prep OR id_product_finish.

Printing:
  - Only the PARENT row is sent to the kitchen printer.
  - Split children (parent_order_id IS NOT NULL) get is_printed = true at INSERT
    automatically, so they are never printed separately.
  - The kitchen sees ONE ticket with the FULL quantity of the line: the parent's
    quantity plus the quantities of all its children (parent_order_id = parent.id).
    fn_print_jobs adds them up for the print worker (0249), and the staff app's Bill, Kitchen and Corrections pages add
    them up the same way (fullLines, shared/services/supabase/bills.ts); no extra field. A guard checks that no function
    and no app code reads only the parents (sql_test/attack/69_split_line_quantity.sql, shared/services/split-line-guard.test.ts).
    Before 0249 the ticket and the Bill page showed the parent's own quantity. Example: 9 colas
    taken as 3 from an old batch and 6 from a new one printed "Cola × 3", and the bar brought 3.
    Why: the parent holds only the first batch's part. Printing it alone would show
    "Burger × 7" for an order of 10, the kitchen would cook 7, and the bill (which
    already adds the rows) would charge 10.
    The sum is always complete: fn_place_order_line saves the parent and all its
    children in one transaction, so when the printer sees the parent, every child
    already exists. Only the parent row is marked printed, after the printer accepts
    the ticket (CLAUDE.md section 2, Printing).
  - A gift line (id_reservation_gift_receiver set) prints where to serve it:
    "Chocolate cake × 1 → table 5 (gift from table 9)". The receiver's table comes
    from that Reservation's table, the gifter's from the line's own bill.
    Why: the line is on table 9's bill, but the cake goes to table 5; without this
    the waiter brings it to the table that pays.

Cancellation:
  - Cancelling the parent means cancelling the whole line (parent + children).
  - Return quantities to their exact original batches via id_product_prep /
    id_product_finish on each row.
  - Never cancel a split child independently.

Bill display:
  - Customer's bill shows combined quantity: 1× "Burger" × 10, NOT 7 + 3.
  - Only ACTIVE lines count — deleted lines are excluded so the customer
    never sees a line they cancelled.
  - Combine by: SELECT SUM(quantity) FROM reservation_order
                 WHERE id_business = ? AND id_reservation = ? AND id_product = ?
                   AND is_deleted = false
                 GROUP BY id_product.

Example — customer orders 10 burgers, batch1 has 7, batch2 has 3:
  Row A: quantity=7, id_product_finish=batch1, parent_order_id=NULL,    is_printed=false  ← prints
  Row B: quantity=3, id_product_finish=batch2, parent_order_id=RowA.id, is_printed=true   ← never prints
  Kitchen ticket: "Burger × 10" (Row A 7 + Row B 3), printed once, from Row A.
#############################################################################






```



#############################################################################
        SEND ORDER RULE (closed decision, owner, 2026-11-25)
#############################################################################
The waiter chooses the items of an order on the tablet first, then taps "Send". Only "Send" reaches the
database: send_order(p_request_key, p_id_reservation, p_lines) puts every chosen item on the bill in ONE
transaction, each through the one sale logic (fn_place_order_line). It is the only function a login can call
that sells (guard test C16, 03_privilege_escalation.sql).
  - All or nothing: one refused item (out of stock, removed from the menu, a bad quantity) refuses the whole
    send and saves nothing. The waiter sees which item was refused, fixes it, and taps "Send" again. Every refusal of
    one item names it (its product, in the error's detail), a note over 500 characters too (0195); only an item with
    no product at all (a badly formed request) names the bill.
    Why: the lines of one send appear together, so the printer never sees half an order (PRINT TICKET RULE).
    A partly saved order would print half a ticket and leave the waiter guessing which items went through.
  - Before "Send", the chosen items stay only on the tablet, saved in the browser for that bill, so a refresh
    or a crash does not lose them (CLAUDE.md section 9). The kitchen and the other tablets see only sent items.
    Leaving the bill with unsent items asks "Send or discard?".
    Why not in the database: a chosen item is not an order yet. Saving it would take stock and show it on
    the bill before the waiter decided.
  - Items are saved in product-id order, so the products of two sends at the same second are always locked
    in the same order (LOCK BEFORE READ RULE). The reply gives each item's line in the order sent.
  - Everything else is the sale logic's: the price, cost and batch from the database (LINE PRICE RULE,
    FEFO/FIFO), the bill still open, the note at most 500 characters (INPUT SIZE RULE), and the request key
    for "Try again" (REQUEST KEY RULE).
  Example: the waiter adds chicken, beef and a cola for table 5, then taps "Send". The three lines are saved
  together; the kitchen gets one ticket "Table 5: Chicken x1, Beef x1", the bar one "Table 5: Cola x1".
  If the beef is out of stock, none of the three is saved and the tablet still shows all three.
  (Replaced, 0107: place_order_line saved one item per call, so the kitchen could get one ticket per item.)
#############################################################################



#############################################################################
        PRINTER RULE (closed decision, owner, 2026-12-03)
#############################################################################
A shop's printers are set up once, on the Printers page, with nothing to set on the router and no address to read or type:
  - A printer is known by the number it has from the factory (printer.hardware_id), never by its address: a network printer's
    MAC address, a USB printer's maker, model and serial number. The shop PC finds the printers on its own network and its USB
    ports, and before every ticket checks that number at the address, so a ticket is never printed by another printer.
    Why: the router gives a printer another address whenever it likes. Example: the power goes out at Riva's; the kitchen's
    printer comes back with the bar's old address, and the grills would print at the bar.
  - Staff know it by its name: one found for the first time is listed as "Printer 2" (with its brand and model when it tells);
    "Print test" makes it print "Printer 2" in big letters, so they see which one it is; they name it ("Kitchen"), choose its
    paper (80 mm, or 58 mm for the small ones) and switch on its sections (set_printer, set_menu_printer). Two printers never
    share a name, capitals ignored (PRINTER_NAME_TAKEN).
  - The paper is the printer's, not the shop PC's: each ticket is drawn as wide as the printer it goes to. Why: a ticket for
    80 mm on 58 mm paper loses a third of every line, and a shop may have both (80 mm in the kitchen, a small one at the bar).
  - All of it is in the database and synced (printer, menu_printer), nothing on the shop PC. Why: when the PC breaks, the new
    one prints as soon as the owner approves it: it finds the same printers by their numbers, with their names, paper and
    sections.
  - One of them may also print the bills and receipts (printer.prints_bills, one per business: BILL PRINT RULE).
  - "Forget it" (remove_printer) takes the name and every section in one transaction; a printer found again has no name.
    Why: a loop of one call per section stopped halfway would leave a printer half forgotten.
  - The limits (told to the owner): the printer is on the shop PC's own network; a printer replaced, or moved from cable to
    Wi-Fi (another factory number), is set up again; a Wi-Fi repeater that hides the printer's number makes it look like another
    one; a cheap USB printer without a serial number is known by the USB port it is in, from the first time it is found, so a
    second identical one never touches it (2026-12-03: only a pair had the port in its number; the bar's new printer stopped
    the kitchen's), and moved to another port it is set up again. Two whose maker gave both the same serial number: the first
    is named again when the second arrives. USB on a Linux PC and, since 2026-12-22 (owner), a Windows PC; on macOS later. On
    Windows, a USB printer that shows itself as a serial (COM) port, or only through its maker's own driver, is not found; and of two with the same serial number Windows gives it to whichever it
    meets first, so while both are plugged in both go by their USB port, never by that number.
  (Replaced, 0208: menu_printer.printer_name held the printer's IP address, which had to be fixed on the router; printers the
  scan missed and the paper's width were settings on the shop PC, FASOLYA_PRINTERS and FASOLYA_PRINT_WIDTH.)
#############################################################################



#############################################################################
        PRINT TICKET RULE (closed decision, owner, 2026-11-25)
#############################################################################
The print worker (the local server, CLAUDE.md section 2, Printing) prints ONE ticket per bill and per printer:
  - It reads every parent line of that bill that is not printed yet (is_printed = false, parent_order_id IS
    NULL) and goes to that printer (the line's id_menu → menu_printer → printer, PRINTER RULE), and prints them together, each with its
    full quantity (SPLIT-PRINTING RULE), its note, and for a gift where to serve it.
  - When the printer accepts the ticket, it marks all of them printed with ONE mark_lines_printed call (print
    first, mark second). If the print fails, none is marked, and the whole ticket prints again later.
  - A live update for a line that is already on a ticket being printed, or already printed, prints nothing:
    the worker reads is_printed again before it prints.
  Why it works: a waiter's send (SEND ORDER RULE) and an approved app order (approve_online_order) each save
  all their lines in one transaction, so when the worker sees the first line, the others already exist.
  Two sends to the same table while the printer was off print as one ticket for that table, which is what the
  kitchen needs.
  Example: Send with chicken and beef (kitchen) and a cola (bar): the kitchen printer prints one ticket with
  two lines, the bar printer one ticket with one line, and the three lines are marked printed in two calls.
  BUILT (0177-0178, 2026-12-01): the worker reads fn_print_jobs (list_print_jobs on a hybrid PC, list_print_jobs_cloud in
  cloud mode): every bill still to print, of which the worker takes each printer's 20 oldest tickets a round; a section that prints on two printers marks its line only once both took the ticket, and
  a printer that took it is not sent it again; a line cancelled before it printed is only marked. Staff screens say
  "Printer problem" for a line still not printed a minute after it was sent whose section has a printer
  (list_print_problems).
  ONE PRINTER NEVER HOLDS ANOTHER BACK (0217): the list has no limit and each printer takes its own tickets. Why: the list was
  the 20 oldest bills of all printers together, so 20 bills stuck on one printer were the whole list, again and again.
  Example: the bar's printer runs out of paper on Friday; after 20 tables with a cocktail, table 21's grill never reached the
  kitchen, whose printer worked.
  THE TIME ON A TICKET (owner, 2026-12-02) is in the business's own time zone (Business.timezone), never the shop PC's setting
  (shop-pc/server/src/printing/zone.ts). Why: a mini-PC that came set to US time printed 09:05 on a grill sent at 20:05, so the cook
  could not tell which order had waited longest.
  A SECTION WITH NO PRINTER (0201, owner 2026-12-02): fn_print_jobs lists only lines whose section prints on a printer.
  Why: such a line is never printed, so it stayed "not printed" for good; the list was then the 20 oldest bills with an
  unprinted line, so once 20 bills held one, nothing new ever printed. Example: Riva's cold drinks have no printer; after 20 tables
  with a Pepsi, table 21's grill never reached the kitchen, while every printer worked.
  PRINTED BY 7 AM (owner, 2026-12-02; 0201): every hour, run_daily_jobs marks printed every line still not printed on a bill
  that closed before 7:00 this morning in the business's own time (fn_mark_closed_bills_printed). Why: a closed bill's
  ticket must never print later. Example: a café works three months on the cloud, then gives its kitchen a printer; it would
  print three months of old orders first, and tonight's would wait behind them. Why not at closing: a takeaway paid at the
  counter is cooked after it is paid; if the printer is out of paper then, its ticket must still print once refilled.
#############################################################################



#############################################################################
        CANCEL TICKET RULE (owner, 2026-12-15; 0337)
#############################################################################
A dish cancelled after its ticket printed prints again, on a ticket of its own headed "Cancelled" (ملغى), on the printers of its
section, so the cook stops making it. One switch for the whole business, "Print cancelled dishes" on the Printers page
(set_print_cancelled, permission manage_printers), saved on every printer (printer.print_cancelled); on from the start, and a new
printer takes the business's choice (set_printer).
  - The moment of cancelling decides (fn_reservation_order_cancel_ticket, BEFORE UPDATE of reservation_order): a parent line, already
    printed, on a bill not discharged, whose section prints on a printer with the switch on, gets is_cancel_printed = false. A line
    cancelled before it printed is only marked, as before (PRINT TICKET RULE). A CHECK keeps is_cancel_printed true on every line
    not cancelled.
  - The worker lists it with fn_print_jobs ('cancel_ticket' true), prints it apart from the bill's new dishes, then marks it with
    mark_lines_printed (is_cancel_printed = true). PRINTED BY 7 AM marks a closed bill's waiting cancel tickets too.
  - Turned off while one waits: its printers are no longer listed, and the worker only marks it. Why: off means nothing more prints.
  - Synced: both columns travel with their rows; the trigger skips the sync push, so the cloud copies the shop PC's answer.
  Why: a cancel only on the screen never reaches a cook who works from paper. Example: table 5's grill is cancelled a minute after it
  printed; without a ticket the kitchen grills it and it is thrown away.
  - Cancelled after a printer took its ticket but before the line could be marked printed (the mark failed, or the second in
    between): the database lists it as cancelled before it printed, but the worker remembers which printers took it and prints
    their "Cancelled" ticket itself, only on a printer whose switch is on (fn_print_jobs says it, 0405), then marks the line
    (review, 2026-12-23). Example: table 5's burger prints, the internet drops so it is not marked, the waiter cancels it; the
    kitchen now gets "Cancelled: 1 × Burger". (Replaced: "Known limit: … gets no cancel ticket".)
    Left: the worker remembers this only while its program runs; restarted in between, no "Cancelled" ticket prints.
#############################################################################



#############################################################################
        BILL PRINT RULE (closed decision, owner, 2026-12-06; 0241)
#############################################################################
One printer of the business prints bills and receipts (printer.prints_bills, switched on the Printers page with set_printer):
  - At most one per business: switching another one on switches the first off in the same call, and a UNIQUE index refuses a
    second one written straight into the table. Why: the counter must know where the paper comes out. Example: Riva turns it on
    for the bar's printer; the counter's stops, and its next bill comes out at the bar.
  - THE BILL prints when someone asks for it: the waiter's "Wants bill" or the customer's "Ask for the bill" in the app
    (reservation.bill_requested_at set, trg_reservation_print_wait sets bill_print_at). Taking the ask back takes the wait back.
    It shows the business's name, the table, the bill's number and time, each dish "2 × name" with what it comes to, the total,
    the discount, what is to pay, and what was already paid. Why: the customer sees on paper how much to pay.
  - THE RECEIPT prints when the bill closes (receipt_print_at): the same, then how it was settled: payments by method and
    currency, change given back, money back, what was forgiven, the debt with the name of the customer who owes it (never their
    phone: the paper stays on the table), debt paid back, tips, overpayments received/returned, and what is still to pay. A bill that closes at 0 prints none.
    Example: table 4 pays 20,000 IQD cash and $20; the receipt shows both, the change, and nothing left to pay.
  - "Print" on the Bill page (print_bill_again) prints the bill again while it is open, the receipt once it is closed. Any staff
    member may (it prints only what the Bill page already shows), and it leaves a Log row: a receipt printed twice could be handed
    to a second customer as if paid, so the owner sees who printed it. No bills printer: NO_BILL_PRINTER, which says to choose one.
  - The waits (bill_print_at, receipt_print_at) are the database's: no login reads or writes them, a CHECK refuses a bill waiting
    on a closed bill or a receipt on an open one, and switching off the last bills printer drops every wait. Why: a paper switched
    on next month must not print last month's bills.
  - The shop PC prints them as it prints tickets (PRINT TICKET RULE): read (list_bill_prints, list_bill_prints_cloud: the 20
    oldest), print, then clear (mark_bill_printed, mark_bill_printed_cloud), compare-and-set on the time it waited since, so a bill
    asked again while the first was printing prints once more and a "Try again" clears nothing more. Drawn as a picture, as
    wide as the printer's paper, its words from the business type's file (shop-pc/server/src/printing/bill.ts).
  - Hybrid: the shop PC decides; on the cloud copy the trigger does nothing, and the waits arrive with sync.
  - Staff screens say "Printer problem: table 5's bill didn't print" for a bill or receipt still waiting a minute after it was
    asked (list_print_problems, "what"). Still waiting since before 7:00 in the business's time: dropped by the hourly step
    (fn_mark_closed_bills_printed, PRINTED BY 7 AM). Why: last night's receipts must not come out before the first breakfast's.
#############################################################################



#############################################################################
        TABLE READ RULE (owner, 2026-11-27, 0124)
#############################################################################
A table on a screen (CLAUDE.md STRICT SCREEN RULES 18) reads its rows from ONE read function that sorts, filters,
counts and pages in the database, never in the app:
  - Inputs: the filter and search the person chose, the column to sort by and its direction (choice), the
    language the names are sorted in (choice), and how many rows the screen already has (p_offset, count).
    Nothing else (MINIMUM INPUT RULE).
  - It answers 50 rows a page (the admin app's lists 20: owner, 2026-12-20, 0390), after the p_offset rows already shown, sorted by the chosen column and then by id,
    so a row never shows twice or goes missing between two pages. With the page come the total that match the
    filter and search, and the totals the table's footer shows, counted over every matching row, not only the 50.
  - A column the login may not read is never sorted on for it: a sort by cost or value without the cost
    permission is refused (NO_PERMISSION, COST READ RULE), since the order alone would tell which product costs
    most.
  - The offset is 0 to 100,000; an unknown filter, sort or language, or a search longer than 100 characters, is
    INVALID_VALUE.
  Why: the screen loads 50 at a time, so only the database sees every row. Example: Riva has 312 products; sorting
  the 50 loaded on the tablet by value would show chicken as the dearest stock while lamb, worth twice as much,
  waits in the next 50.
#############################################################################
        INVOICE LINES RULE (owner, 2026-12-14, 0323)
#############################################################################
A supplier's paper is saved whole, in one transaction: create_invoice_with_stock opens the invoice with every line on it,
and receive_stock_lines adds more lines to an invoice already open, both through fn_receive_lines.
  - A line is a known product (its id) or a new one (its name, menu section and unit; it needs 'manage_menu' as well as
    'receive_stock'), how many, the total the supplier charged for it (BATCH TOTAL RULE), its expiry, and the barcode
    on its box. Only those keys are read (MINIMUM INPUT RULE); 1 to 100 lines.
  - The same new product on two lines of one paper (the same name, menu section and unit) is ONE product with two
    batches (owner, 2026-12-19, 0374): the later line uses the product the earlier line made. Names are compared in the
    four languages, without the spaces around them and without capitals. Another unit, section or name is another
    product. Its barcode follows the rules of a product that has one: the same code on both lines is fine, another code
    is PRODUCT_HAS_BARCODE.
    Why: a line holds one expiry, so a new product delivered with two expiry dates is typed on two lines, and the second
    line cannot pick a product that is not saved yet. Example: Riva's first "Basmati rice" comes as 10 kg expiring in
    March and 10 kg in June; each line used to make its own "Basmati rice" with 10 kg, the Bill and Inventory showed the
    name twice, and selling one never lowered the other.
  - The barcode is saved on the product (product.barcode), never on the batch: the same box carries the same code on
    every delivery, so the next paper's scan picks the product at once. One product per code among the products in use
    (BARCODE_TAKEN, product_barcode_key). A paper never replaces a product's own other code (PRODUCT_HAS_BARCODE); a
    wrong code is changed or cleared in the Menu page's product window (set_product_barcode), which shows it, and Menu's
    search finds a product by it (list_menu_products, 0324).
  - All or nothing: one refused line saves no invoice, no line, no new product and no barcode. The request key makes a
    "Try again" answer the first save.
  - The known products are locked in id order before anything else (LOCK BEFORE READ RULE).
  Why: one window for the whole paper. Example: Al-Noor's paper has 6 lines; saved one call per line, the internet
  dropping on line 3 left an invoice of 2 products that matched no paper. Now the 6 are saved, or none.
#############################################################################
