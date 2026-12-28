# SQL index

`sql/` is the source of truth for the database. Rules and change order: see [CLAUDE.md](../CLAUDE.md) section 4.

Start a new file by copying the `_template.sql` in the same folder.

- [RULES.md](RULES.md) — the database rules shared by many tables, functions and triggers, with their
  why and examples (CURRENCY RULE, LOCK BEFORE READ RULE, the sync and mode-switch rules, the nightly
  jobs, ...). A table's own rules are in its `tables/` file's header.

## Where each table exists

Moved word for word from the design notes on 2026-11-22. This is THE one list; the commit check
(scripts/check-consistency.py) reads it and refuses a table file whose `EXISTS ON` line, or
whose group heading under Tables below, says another group.

```text
WHERE EACH TABLE EXISTS — the ONE list (closed decision)
-----------------------------------------------------------------------------

  Every table is in exactly ONE of the four groups below. This is the only place that says
  where a table exists and whether it syncs. Every other section (migrations, the enqueue
  trigger, the SYNC LOCK GUARD, fn_block_on_lockdown, the LOCAL START RULE) points here
  instead of keeping its own copy. A new table is added to exactly one
  group in the same change that creates it, and its sql/tables/ file says the same group on
  its EXISTS ON line (CLAUDE.md section 4). A test checks every table of both databases against this list
  (sql/RULES.md: SYNC QUEUE GUARD): a table in no group, a group 1 table without its sync queue trigger, or a
  line in groups 2 to 4 without its reason in brackets fails; the commit check also refuses, on every commit, a group 1
  table whose trigger no shop PC migration creates.
  Why one list: two copies once disagreed. One left the customer chat tables out of the "not
  synced" side, so a builder would have put the SYNC LOCK GUARD on them, and in every hybrid
  restaurant the cloud would have refused every chat message.
  Why a table can exist on one server only: a table that can never hold a row on a server is
  clutter there, and an empty copy invites code that reads it on the wrong server and
  silently finds nothing (e.g. an approval that looks for reservation_order_pending on the
  local server finds no order, so every online order fails to approve).

  1. BOTH, SYNCED — created on both servers. In hybrid mode every change on the local server
     is copied to the cloud through the sync queue. Each gets the enqueue trigger (local server),
     the SYNC LOCK GUARD and fn_block_on_lockdown. These are the POS's own records; the cloud
     stores them verbatim so dashboards and the PWA can read them:
       reservation, reservation_transaction, reservation_discount,
       reservation_order, booking, place,
         -- Why place is synced: staff create tables / rooms on the local
         -- server, and Reservation and booking point to them. Without it the cloud
         -- dashboard and customer QR codes find no table, and with the app.sync_push
         -- fallback (foreign keys checked) the first bill with a table would block the
         -- whole sync.
       invoice, invoice_transaction, invoice_discount,
       add_take_money, expenditure,
       product_finish, product_finish_movement,
       business_customer, Log,
       supplier, menu, menu_printer, printer,
       currency, exchange_rate, exchange_rate_history,
       product, product_prep, product_price, product_price_history,
       product_img, expenditure_type, shortcut_order,
       business_summary, business_supplier_summary, business_invoice_counter,
       monthly_business_summary_snapshot,
       customer_order_tracking, order_status,
       Staff, access_permission

  2. BOTH, NOT SYNCED — created on both servers because both use them, but never copied
     through the sync queue and given none of the three triggers above:
       - business_type, access_list   (fixed lists, seeded by migration on both servers)
       - Business            (written by registration; sync_type is changed only by the SYNC
                              BARRIER or SWITCH FROM CLOUD TO HYBRID, which write it on both
                              servers themselves)
       - business_sync       (each server keeps its own copy; written by the switch steps and
                              by pairing, ONE ACTIVE SERVER RULE)
       - system_error_log    (each server logs its own errors; local rows reach the cloud by
                              their own path (SYSTEM ERROR LOG SYNC RULE))
       - schema_migration    (the migration tracking table: each server records which
                              migrations it ran, CLAUDE.md section 4)
       - request_key         (each server keeps the keys of the actions it saved itself,
                              REQUEST KEY RULE)
       - daily_job_run       (each server records which days it checked itself,
                              MISSED NIGHT RULE)
       - login_attempt       (each server limits the logins it checks itself,
                              LOGIN TRY LIMIT RULE)

  3. CLOUD ONLY — created only on the cloud. The local server has no such table:
       - Customer, customer_contact, customer_location   (customer accounts, phones and
                              addresses. Tables on both servers keep only the customer's uuid,
                              without a foreign key, CUSTOMER ID RULE.)
       - join_table          (JOIN TABLE OWNERSHIP RULE)
       - debt_confirmation   (a debt question and the customer's answer; made by a cloud trigger,
                              answered by the customer, DEBT CONFIRMATION RULE)
       - debt_request        (staff ask a seated guest to confirm a debt before it exists; the customer
                              answers on the cloud, DEBT CONFIRMED FIRST RULE)
       - reservation_order_pending   (the local server reads it from the cloud through
                              Realtime and re-fetches it after a reconnect, never through sync)
       - customer_chat, customer_chat_message, customer_block   (CUSTOMER CHAT RULE)
       - business_email_change   (the owner's email changes; the owner logs in on the cloud,
                              OWNER EMAIL CHANGE RULE)
       - push_outbox         (the one queue of push notifications; push is always sent from
                              the cloud, PUSH RULE)
       - staff_push_subscription, customer_push_subscription   (push is sent from the cloud,
                              CLAUDE.md section 8. Two tables: a customer row has no
                              id_business, and one table would need it empty.)
       - subscription_plan, business_subscription   (what a business pays for the cloud and the
                              months it paid; the payment provider talks only to the cloud,
                              and the local version is free: SUBSCRIPTION RULE)
       - country, city       (the fixed lists a business location and a customer address pick
                              from; search runs only on the cloud: CITY LIST RULE)
       - business_location   (BUSINESS DIRECTORY RULE: where a shop is. The apps that read it and
                              search run only on the cloud, and it is set there in both modes)
       - customer_favourite_business   (BUSINESS DIRECTORY RULE: a customer's own pins, read only
                              by search, which runs on the cloud)
       - business_search_listing   (SEARCH LISTING RULE: whether search engines may show a business.
                              The customer app and its sitemap run only on the cloud, and it is set
                              there in both modes, like business_location)
       - passkey_signup      (the Face ID sign-ups counted per address; customer accounts are made
                              only on the cloud, PASSKEY SIGN-UP RULE)
       - business_payment_gateway, customer_online_payment   (ONLINE PAYMENT GATEWAY RULE: a business's own
                              ZainCash, FastPay or Qi Card account, and its customers' online payments. The provider and
                              customers talk only to the cloud, its source of truth in both modes; a hybrid shop PC
                              fetches each confirmed payment, as it does reservation_order_pending)
       - admin_user, admin_action, admin_backup_run, admin_alert, admin_alert_email, admin_push_subscription   (the
                              admin app's own tables, ADMIN TABLE RULE: the admin app talks only to the cloud,
                              and a shop PC has no admin)

  4. LOCAL ONLY — created only on the local server:
       - sync_queue          (the queue itself. In cloud mode nothing is queued: there is no
                              local database and the cloud never pushes anywhere.)
       - online_payment_taken   (every customer online payment the shop PC took from the cloud, kept for
                              good, so it is never taken twice; on the cloud the payment's own row is the
                              record, ONLINE PAYMENT GATEWAY RULE, 0344)

  FUNCTIONS AND TRIGGERS follow the same groups (closed decision):
    - A function or trigger that touches only tables of groups 1 and 2 is the SAME file on
      both servers. It never reads or writes a CLOUD ONLY or LOCAL ONLY table, so there is
      never a second version of the same function.
    - Such a function must be correct on its own on both servers. It never relies on the
      business lock to be correct (the lock only prevents deadlocks); it takes its own row
      locks or uses a
      UNIQUE rule (LOCK BEFORE READ). Why: the same code then behaves the same everywhere;
      e.g. approving an online order line by line relied on the business lock and created
      two bills in cloud mode; approve_online_order fixed it with an existing UNIQUE rule.
      Why: the owner manages one function, not two copies that can drift apart.
    - A function that uses a CLOUD ONLY table exists only on the cloud (joining a table, gift
      wishes, chat, checkout, ...). The two cloud-only triggers on tables of group 1 are
      trg_reservation_discharge_joins (BILL CLOSED CLEANUP RULE) and
      trg_reservation_transaction_debt_join (DEBT CONFIRMED FIRST RULE), whose local half has the same trigger name and its own
      function (0210, 0237), since debt requests live only on the cloud.
    - Besides that one, only the enqueue trigger exists only on the local server, for sync (it
      writes sync_queue). fn_block_on_lockdown is on both servers, because every write
      function calls it, and takes the business lock on both; on the cloud
      (app.origin = 'cloud') it skips the lockdown checks and only refuses a closed business
      (CLOSED BUSINESS RULE). (Replaced: the business lock was local-only.)
    - Each rpc/ and triggers/ file says where it runs on its RUNS ON line (CLAUDE.md section 4).

  ADDING A NEW TABLE (checklist, follow every step in the same change):
    Why: a table is used by the sync, the guards, the downloads, the nightly checks and the
    privileges, and each of them reads its group from this list. A step forgotten fails
    silently. Example: a synced table without its enqueue trigger is saved on the local
    server but never reaches the cloud, and nobody notices until a report on the cloud is
    missing rows.
    1. Choose ONE group above and add the table to it, with a short why next to its name.
    2. Write sql/tables/<table>.sql from sql/tables/_template.sql. Its EXISTS ON line names
       the same group. It has id_business, unless it is on the NO ID_BUSINESS line (BUSINESS
       ISOLATION RULE), and every link to another business table is (id_business, id_x).
       Add its line to sql/INDEX.md under the same group.
    3. Add a new numbered migration. Its RUNS ON line follows the group: groups 1 and 2 →
       both, group 3 → cloud, group 4 → local. One migration never mixes groups.
       Why: a cloud-only table created on the local server is an empty copy that code could
       read by mistake (CLAUDE.md, Database rules 3).
    4. What each group needs:
       - Group 1, BOTH, SYNCED: a column named id (bigserial, never GENERATED) and
         id_business (PRIMARY KEY RULE FOR SYNC); the enqueue trigger a_sync_enqueue (ENQUEUE FIRST RULE)
         on the local server only; the SYNC LOCK GUARD trigger trg_<table>_mirror_guard and
         fn_block_on_lockdown on both servers. The mirror guard is also what lets
         apply_sync_batch accept the table's rows (SYNC PUSH CHECK): without it, every push
         for the table is dropped. If it is append-only: its fn_raise_immutable
         trigger, and the table added to the sync worker's append-only list in the same
         migration (CONFLICT HANDLING). Every column added later is nullable or has a
         DEFAULT (SCHEMA DEPLOYMENT RULE). The LOCAL START download covers it by itself,
         because it reads group 1.
       - Group 2, BOTH, NOT SYNCED: none of the three triggers of group 1. Each server writes
         its own copy.
       - Group 3, CLOUD ONLY: only cloud functions read or write it. A table of groups 1 or 2
         keeps only its id, with no foreign key to it (CUSTOMER ID RULE).
       - Group 4, LOCAL ONLY: only the local server reads or writes it.
    5. Privileges: logins get no INSERT, UPDATE or DELETE on it (RPC ONLY RULE), and a
       SELECT policy only if a login must read it. It is hard-deleted only if it is added to
       the "may be hard-deleted" list with its case (SOFT-DELETE RULE).
    6. Every function that writes it is added to the required functions list first
       (MISSING FUNCTION RULE), and docs/INDEX.md gets its line.
```

## Tables (`tables/`)

Add one line per table under its group (the groups of WHERE EACH TABLE
EXISTS above), the same group as its `EXISTS ON` line: `- [table_name](tables/table_name.sql) — what it stores`

Enum types are created in [0002_enum_types](migrations/0002_enum_types.sql); each table file's FIELDS
says which ones it uses.

### Both, synced

- [currency](tables/currency.sql) — a business's currencies; exactly one base, which never changes once anything is saved
- [staff](tables/staff.sql) — the owner and staff members; login is slug + username (no login reads password_hash)
- [access_permission](tables/access_permission.sql) — which permissions each staff member holds, switched on or off
- [exchange_rate](tables/exchange_rate.sql) — the current rate of each currency to the base, set by the owner
- [exchange_rate_history](tables/exchange_rate_history.sql) — every rate ever set (append-only)
- [business_summary](tables/business_summary.sql) — drawer cash, tips, supplier debt and customer debt per currency (cache)
- [monthly_business_summary_snapshot](tables/monthly_business_summary_snapshot.sql) — one frozen summary per month and currency
- [business_invoice_counter](tables/business_invoice_counter.sql) — the last supplier-invoice number of a business
- [place](tables/place.sql) — tables, rooms, counters
- [booking](tables/booking.sql) — future visits (a calendar; a deposit goes on a bill)
- [menu](tables/menu.sql) — sections that print their own tickets (kitchen, bar)
- [menu_printer](tables/menu_printer.sql) — which printer prints which section
- [printer](tables/printer.sql) — the business's receipt printers: the factory number the shop PC knows each by, its name, its paper's width (PRINTER RULE), and the one that prints bills and receipts (BILL PRINT RULE)
- [product](tables/product.sql) — everything sold or kept in stock; stock count cache
- [product_price](tables/product_price.sql) — the current price of each product
- [product_price_history](tables/product_price_history.sql) — every price a product had (append-only)
- [product_img](tables/product_img.sql) — up to 3 photos per product; path built by the database
- [product_prep](tables/product_prep.sql) — the cost of one unit of a dish made in the kitchen
- [supplier](tables/supplier.sql) — who the business buys from
- [business_supplier_summary](tables/business_supplier_summary.sql) — what is owed to each supplier per currency (cache)
- [expenditure_type](tables/expenditure_type.sql) — the business's kinds of expenses
- [shortcut_order](tables/shortcut_order.sql) — saved quick notes for order lines
- [invoice](tables/invoice.sql) — supplier invoices; totals and paid are caches
- [invoice_discount](tables/invoice_discount.sql) — the one discount on an invoice
- [invoice_transaction](tables/invoice_transaction.sql) — payments, refunds and write-offs on supplier invoices (append-only)
- [product_finish](tables/product_finish.sql) — stock batches, each bought on its invoice (made here only before 0371, with none), with what is left; saved at the supplier's total for the batch (BATCH TOTAL RULE)
- [reservation](tables/reservation.sql) — bills; totals, paid and closed are caches; a bill or receipt waiting for the bills printer (BILL PRINT RULE)
- [reservation_discount](tables/reservation_discount.sql) — the one discount on a bill
- [business_customer](tables/business_customer.sql) — people the business gives credit to, and what they owe
- [reservation_order](tables/reservation_order.sql) — bill lines; prices set by the database; cancelled lines stay
- [product_finish_movement](tables/product_finish_movement.sql) — every unit that leaves a batch, and why (append-only)
- [reservation_transaction](tables/reservation_transaction.sql) — every money event on a bill (append-only)
- [expenditure](tables/expenditure.sql) — expenses that are not supplier invoices (append-only)
- [add_take_money](tables/add_take_money.sql) — cash put into or taken out of the drawer (always cash), and tips handed to staff by cash, card or transfer (0444, append-only)
- [customer_order_tracking](tables/customer_order_tracking.sql) — approved delivery / takeaway orders and their current step
- [order_status](tables/order_status.sql) — each step of a delivery / takeaway order (append-only)
- [log](tables/log.sql) — the change history (append-only, the audit log); all of it for the owner and view_reports, own actions for other staff

### Both, not synced

- [schema_migration](tables/schema_migration.sql) — the migrations this server has run or recorded as not for it
- [business_type](tables/business_type.sql) — the fixed list of business types (restaurant, hotel, retailer, clinic)
- [access_list](tables/access_list.sql) — the fixed list of staff permissions, with their codes
- [business](tables/business.sql) — one row per business: slug, owner email, type, mode, time zone, closed, paid until (subscribed_until)
- [business_sync](tables/business_sync.sql) — a business's sync and mode-switch state on this server
- [system_error_log](tables/system_error_log.sql) — the developer's error log (no login can read it)
- [daily_job_run](tables/daily_job_run.sql) — the last day the nightly check ran for a business on this server
- [request_key](tables/request_key.sql) — the random key of each saved tap, so "Try again" never saves twice
- [login_attempt](tables/login_attempt.sql) — one row per wrong POS login (address, link name, username, time), to block a guessing address only; on a shop PC also the last right login of each tablet (succeeded, 0397; device, the fingerprint of the tablet's own name, 0400)

### Cloud only

- [customer](tables/customer.sql) — customer app accounts, shared by every business; erased on account deletion
- [customer_contact](tables/customer_contact.sql) — phones a customer saved (staff never read them)
- [customer_location](tables/customer_location.sql) — addresses a customer saved (staff never read them)
- [join_table](tables/join_table.sql) — customers who joined a bill by its QR code; kept forever as proof of who sat there
- [debt_confirmation](tables/debt_confirmation.sql) — a debt put on a customer's app account and the customer's answer: confirmed, denied or pending (DEBT CONFIRMATION RULE)
- [debt_request](tables/debt_request.sql) — a debt staff ask a seated guest to confirm before the bill closes on them; their name and phone only once they confirm (DEBT CONFIRMED FIRST RULE)
- [reservation_order_pending](tables/reservation_order_pending.sql) — app orders and gift wishes waiting for staff
- [business_email_change](tables/business_email_change.sql) — the owner's requests to change the business's login email
- [customer_chat](tables/customer_chat.sql) — one-to-one chats between seated customers; deleted when either leaves
- [customer_chat_message](tables/customer_chat_message.sql) — the messages of a chat
- [customer_block](tables/customer_block.sql) — who blocked whom from chat, in every restaurant
- [staff_push_subscription](tables/staff_push_subscription.sql) — where to send push notifications to staff devices
- [customer_push_subscription](tables/customer_push_subscription.sql) — where to send push notifications to customer devices
- [push_outbox](tables/push_outbox.sql) — the one queue of push notifications: who gets which event, claimed and sent by the push sender (PUSH RULE)
- [subscription_plan](tables/subscription_plan.sql) — the plans a business can pay for on the cloud and their monthly price (regular: 15 USD); read only, changed only by a migration (SUBSCRIPTION RULE)
- [business_subscription](tables/business_subscription.sql) — one row per month a business may use the cloud: the free month, then one per payment; append-only receipts and price history (SUBSCRIPTION RULE)
- [country](tables/country.sql) — the fixed list of countries (Iraq, Saudi Arabia, Canada), names in 4 languages; read only (CITY LIST RULE)
- [city](tables/city.sql) — the fixed list of towns in those countries, names in 4 languages, province and map point; read only (CITY LIST RULE)
- [business_location](tables/business_location.sql) — where a business is: city, street, unit, directions, map point; set by the owner (BUSINESS DIRECTORY RULE)
- [business_search_listing](tables/business_search_listing.sql) — whether the owner lets search engines show the business (SEARCH LISTING RULE)
- [business_payment_gateway](tables/business_payment_gateway.sql) — a business's own ZainCash, FastPay or Qi Card account; the secret in the Vault, only its last 4 here (ONLINE PAYMENT GATEWAY RULE)
- [customer_online_payment](tables/customer_online_payment.sql) — one row per customer's try to pay a bill online, the cloud its source of truth in both modes; written by start_online_payment / start_debt_payment (ONLINE PAYMENT GATEWAY RULE)
- [customer_favourite_business](tables/customer_favourite_business.sql) — the businesses a customer pinned; first in their home list and search (BUSINESS DIRECTORY RULE)
- [passkey_signup](tables/passkey_signup.sql) — one row per customer account made with Face ID or a fingerprint (address, time), to refuse the 31st from one address in an hour (PASSKEY SIGN-UP RULE)
- [admin_user](tables/admin_user.sql) — who may open the admin app (Fasolya's team); switched off or deleted (deleted_at, admin_delete_admin, 0391) (ADMIN TABLE RULE)
- [admin_action](tables/admin_action.sql) — everything an admin did, to which business, and the reason typed; append-only (ADMIN TABLE RULE)
- [admin_backup_run](tables/admin_backup_run.sql) — one row per night's backup copy that reached Cloudflare R2; a missing row is the alarm (ADMIN TABLE RULE)
- [admin_alert](tables/admin_alert.sql) — each problem to tell the admins once (critical error, silent shop PC, stuck sync, missed night, push not sent, missing backup), with its email and push sent times (ADMIN TABLE RULE)
- [admin_alert_email](tables/admin_alert_email.sql) — the addresses that get the alert emails, as many as wanted, not only admins (ADMIN TABLE RULE)
- [admin_push_subscription](tables/admin_push_subscription.sql) — the admins' devices for alert push notifications (ADMIN TABLE RULE)

### Local only

- [sync_queue](tables/sync_queue.sql) — hybrid: every change to a synced table, in order, waiting to be pushed to the cloud
- [online_payment_taken](tables/online_payment_taken.sql) — (local) every customer online payment the shop PC took from the cloud, with its answer, never deleted, so the same payment is never taken twice, even after a long outage (0344)

## RPC / stored functions (`rpc/`)

Add one line per function: `- [function_name](rpc/function_name.sql) — what it does`

- [fn_raise](rpc/fn_raise.sql) — raises a coded business error (DETAIL {code, table, id})
- [fn_check_quantity](rpc/fn_check_quantity.sql) — a quantity a person sends has at most 3 decimals and is below 100,000,000,000 (QUANTITY_DECIMALS, NUMBER_TOO_BIG, NUMBER LIMIT RULE)
- [fn_check_amount](rpc/fn_check_amount.sql) — a money amount, typed or worked out, is at most 10^15 and has at most 3 decimals (NUMBER_TOO_BIG, AMOUNT_DECIMALS, NUMBER LIMIT RULE, MONEY IS A NUMBER RULE)
- [fn_block_on_lockdown](rpc/fn_block_on_lockdown.sql) — the business lock, then refuses writes on a closed, locked or replaced business
- [fn_require_subscription](rpc/fn_require_subscription.sql) — on the cloud, refuses with SUBSCRIPTION_EXPIRED when the business has no paid time left; does nothing on the local server (SUBSCRIPTION RULE)
- [fn_staff_login](rpc/fn_staff_login.sql) — first step of every staff function: login, business lock, still active, permission
- [fn_customer_login](rpc/fn_customer_login.sql) — first step of every customer function: the customer is auth.uid(); an owner's email login is a customer too, a POS or shop PC login never (ONE LOGIN TWO APPS RULE, 0079)
- [fn_customer_uid](rpc/fn_customer_uid.sql) — the customer side's one login check: any Supabase login, never a POS staff login or the shop PC (ONE LOGIN TWO APPS RULE, 0081)
- [fn_customer_email](rpc/fn_customer_email.sql) — the login's real email, or none for a Face ID account's stand-in address (PASSKEY SIGN-UP RULE, 0288)
- [fn_business_today](rpc/fn_business_today.sql) — today in the business's own time zone
- [fn_to_base](rpc/fn_to_base.sql) — another currency → base, exact decimals, half away from zero
- [fn_from_base](rpc/fn_from_base.sql) — base → another currency
- [fn_current_rate](rpc/fn_current_rate.sql) — the one rate lookup (1 for the base currency)
- [discount_applied](rpc/discount_applied.sql) — a total after its one discount
- [fn_log](rpc/fn_log.sql) — writes one change-history row
- [fn_request_key_begin](rpc/fn_request_key_begin.sql) — records a tap's request key, or returns the first try's result
- [fn_request_key_finish](rpc/fn_request_key_finish.sql) — saves a function's result on its request key
- [fn_booking_overlap_check](rpc/fn_booking_overlap_check.sql) — refuses a booking that overlaps another of the same place (BOOKING OVERLAP RULE)
- [fn_bill_open_debt](rpc/fn_bill_open_debt.sql) — what a customer still owes on one bill
- [fn_take_online_debt_payment](rpc/fn_take_online_debt_payment.sql) — internal: puts a paid online payment on a customer's debt as a card debt payment with no staff member, or returns NULL when it is more than is still owed so the caller records type = 'overpayment' on the debt's reservation; finish_online_payment (cloud) and apply_online_debt_payment (shop PC) call it (ONLINE PAYMENT GATEWAY RULE point 12, 0318, 0425, 0426)
- [fn_name_filled](rpc/fn_name_filled.sql) — whether a name in the four languages says something in at least one (NAME FILLED RULE)
- [fn_name_valid](rpc/fn_name_valid.sql) — whether a section's or product's name is exactly en, ar, syr and ku, each a text of at most 120 characters (REQUEST VALIDATION RULE, 0193; the tables' CHECK too since 0239); run also by the sync account (0373)
- [fn_push_address_ok](rpc/fn_push_address_ok.sql) — (cloud) whether an address for notifications belongs to a real push service (Google, Mozilla, Apple, Windows): the one list (PUSH RULE point 9, 0394)
- [fn_description_ok](rpc/fn_description_ok.sql) — the table rule behind product.description: empty, or {en, ar, syr, ku} texts of 1 to 120 characters; run also by the sync account (0373)
- [log_system_error](rpc/log_system_error.sql) — writes one developer error-log row, numbered without gaps; at most 20 of one customer in an hour (ERROR FLOOD RULE, 0396)
- [fn_has_permission](rpc/fn_has_permission.sql) — true when a staff member is the owner or holds a permission
- [fn_take_payment](rpc/fn_take_payment.sql) — the one payment logic: payment, change in the same or another currency, tip / keep the change, what the money pays for (0232; counted as exactly that part, 0264); keep the change found in one step, not cent by cent (0273) (0277: CHANGE CURRENCY RULE; 0436: never snaps when nothing is left to pay)
- [fn_place_order_line](rpc/fn_place_order_line.sql) — the one sale logic: price and cost from the database, FEFO / FIFO batches, split lines; an app dish with a line already, cancelled too, gets nothing more (ONE LINE PER APP DISH, 0265)
- [discharge_reservation](rpc/discharge_reservation.sql) — marks a settled bill closed and its lines done (only close_bill calls it)
- [open_bill](rpc/open_bill.sql) — opens a bill for a place (or returns its open bill), or a bill with no place; keyed, so "Try again" never opens a second one (REQUEST KEY RULE)
- [send_order](rpc/send_order.sql) — [K] the waiter's "Send": every chosen item on the bill in one transaction, or none (SEND ORDER RULE)
- [cancel_order_line](rpc/cancel_order_line.sql) — [K] cancels a line: stock put back or recorded as waste; a retry with its key returns the first result (0251)
- [set_discount](rpc/set_discount.sql) — sets the one discount of a bill or an invoice
- [remove_discount](rpc/remove_discount.sql) — [K] removes a bill's (while open) or an invoice's discount; a retry with its key returns the first result (0251)
- [record_payment](rpc/record_payment.sql) — [K] a payment on an open bill, with change and tip; keep the change may name the share this money pays for (0232)
- [close_bill](rpc/close_bill.sql) — [K] settles the rest (payment, debt, write-off, or a debt + write-off split, 0229), gives back any extra (cash only up to the cash paid, CASH BACK RULE), finishes the order, closes; the extra goes back in the currency chosen (REFUND CURRENCY RULE, 0276) (0279: money only with a payment; 0412: p_pay_for refuses with BILL_CHANGED if less is left now)
- [cancel_transaction](rpc/cancel_transaction.sql) — [K] cancels a bill's money row (and a payment's change); a retry with its key returns the first result (0231); a write-off row needs 'corrections' too (0268)
- [record_debt_payment](rpc/record_debt_payment.sql) — [K] a customer pays back the debt of one bill, with cash change given back (0258) (0278: debt change, CHANGE CURRENCY RULE; 0436: refuses 0-debt bills immediately with DEBT_OVERPAY before any change snap)
- [fn_rls_staff_business](rpc/fn_rls_staff_business.sql) — for read policies: the login's business while the staff member is active
- [fn_rls_staff_business_with](rpc/fn_rls_staff_business_with.sql) — for the money tables' read policies: the login's business while the staff member is active and is the owner or holds one of the given permissions (FINANCE READ RULE)
- [read_costs](rpc/read_costs.sql) — the cost and profit of batches, order lines or bills a screen shows, for the owner, view_reports (and receive_stock for batches); logins cannot read those columns from the tables (COST READ RULE)
- [list_stock_outs](rpc/list_stock_outs.sql) — one product's stock outs (damaged, expired, used, returned) on Inventory (returns as history: they are made and cancelled on the invoice, 2026-12-19), newest first, 50 a page, counted, each saying whether it was cancelled (TABLE READ RULE, 0286)
- [list_stock](rpc/list_stock.sql) — the Inventory table: stock products sorted, filtered, counted and paged by the database, 50 a page, with cost each and value only for those read_costs answers (TABLE READ RULE)
- [list_menu_products](rpc/list_menu_products.sql) — the Menu table: products in a section or all, sorted, searched, counted and paged by the database, 50 a page, with the kitchen cost only for those allowed (TABLE READ RULE); on sale or not, and why (0305); its barcode, also searched (0324)
- [list_products_on_sale](rpc/list_products_on_sale.sql) — the ids of the products that can be sold now, for the Bill's menu (0305)
- [fn_sale_reasons](rpc/fn_sale_reasons.sql) — why a product cannot be sold now: no_price, no_cost, no_stock (0305)
- [list_customers](rpc/list_customers.sql) — the Customers table: customers (all, owing, switched off) sorted, searched, counted and paged by the database, 50 a page, for those the customer list's read policy lets in (TABLE READ RULE)
- [list_suppliers](rpc/list_suppliers.sql) — the Suppliers table: suppliers sorted, searched, counted and paged by the database, 50 a page, what is owed and the invoices only for the money permissions (TABLE READ RULE)
- [read_owed](rpc/read_owed.sql) — the Dashboard's two money cards: owed to suppliers with what is late, and owed by customers with how many unpaid bills, each part only for those who may see it (0354)
- [list_expenses](rpc/list_expenses.sql) — the Expenses table: expenses sorted, counted and paged by the database, 50 a page, cancelled ones marked, this month's total, for those expenditure's read policy lets in (TABLE READ RULE)
- [list_logs](rpc/list_logs.sql) — the Change history table: log rows of today, 7 or 30 days, everyone's or one person's, sorted, counted and paged by the database, 50 a page, as the LOG READ RULE allows (TABLE READ RULE)
- [list_month_ends](rpc/list_month_ends.sql) — the Reports month-end table: one row per month and currency, sorted, counted and paged by the database, 50 a page, for the owner and view_reports (TABLE READ RULE)
- [report_period_sales](rpc/report_period_sales.sql) — the Reports sales of a period: how many closed bills, their total and their discounts, counted in the database, for the owner and view_reports; a later refund counts on its own day (0272, REFUND DAY RULE)
- [fn_occasions](rpc/fn_occasions.sql) — the occasions that change what a business sells (Ramadan, the two Eids, Christmas, New Year, Nowruz, Easter), each year's days; inner, not granted (INSIGHT OCCASION RULE, 0355)
- [fn_stock_forecast](rpc/fn_stock_forecast.sql) — the stock forecast's one count, a row per stock product, its work in step with the products: insight_forecast shows it, insight_shopping_list orders from it; inner, not granted (INSIGHT FORECAST RULE, 0401)
- [insight_forecast](rpc/insight_forecast.sql) — Insights: each stock product's use in the next 7 and 30 days, from the last 28 days and the same day or occasion last year; what to buy; what will expire before it is used; for the owner and advanced_reports (INSIGHT FORECAST RULE, 0355)
- [insight_suppliers](rpc/insight_suppliers.sql) — Insights: each bought product's cheapest supplier, the last price paid, the saving per unit and in 30 days, and silent price rises (ADVANCED REPORTS RULE, 0355)
- [insight_waste](rpc/insight_waste.sql) — Insights: what was damaged or expired in a period, per product, and its cost (ADVANCED REPORTS RULE, 0355)
- [insight_profit](rpc/insight_profit.sql) — Insights: each product's sales, cost and profit in a period, before bill discounts (ADVANCED REPORTS RULE, 0355)
- [insight_busy_hours](rpc/insight_busy_hours.sql) — Insights: the bills of each weekday and hour in a period, and how many of each weekday it held (ADVANCED REPORTS RULE, 0355)
- [insight_shopping_list](rpc/insight_shopping_list.sql) — Insights: what the forecast says to buy for 7 or 30 days, at each product's cheapest supplier in use, grouped by supplier with totals (ADVANCED REPORTS RULE, 0356)
- [list_currencies](rpc/list_currencies.sql) — the Settings currency table: currencies with their rate to the base, sorted, counted and paged by the database, 50 a page (TABLE READ RULE)
- [list_printers](rpc/list_printers.sql) — the Printers table: each printer the business named, its paper, the sections it prints and whether it prints bills, sorted, counted and paged by the database, 50 a page, and the sections no printer prints (TABLE READ RULE)
- [list_bookings](rpc/list_bookings.sql) — the Bookings table: one day's bookings (today, tomorrow, later) with their place and deposit bill, sorted, counted and paged by the database, 50 a page (TABLE READ RULE)
- [list_closed_bills](rpc/list_closed_bills.sql) — the Corrections table: the bills closed in a period or the bill of a number, sorted, counted and paged by the database, 50 a page, for corrections (TABLE READ RULE)
- [list_bill_history](rpc/list_bill_history.sql) — the Reservation history table: every closed bill (0311), filtered by paid / unpaid, days, final total, a dish, one bill (a scanned QR code) and a name (on a debt, or the bills an app guest of that name joined), sorted, counted and paged by the database, for view_reports; names on debts only for a login that may read them (0308)
- [list_app_orders](rpc/list_app_orders.sql) — the Online orders page's Approved table: the app's takeaway and delivery orders still on their way, with their step, sorted, counted and paged by the database, 50 a page (TABLE READ RULE)
- [create_invoice](rpc/create_invoice.sql) — [K] opens a supplier invoice (number and rate set by the database), with its due day if the paper gives one (0322)
- [create_invoice_with_stock](rpc/create_invoice_with_stock.sql) — [K] a supplier's whole paper in one go: the invoice and every line on it, known or new products, expiry, barcode; all or nothing (INVOICE LINES RULE, 0323)
- [set_invoice_due_date](rpc/set_invoice_due_date.sql) — sets, moves or clears an invoice's due day; an unpaid invoice past it is overdue (0322)
- [list_supplier_invoices](rpc/list_supplier_invoices.sql) — a supplier's invoices filtered (overdue, not paid, paid), sorted, counted and paged by the database, with what was bought, paid, owed and is overdue (TABLE READ RULE, 0322)
- [receive_stock](rpc/receive_stock.sql) — [K] adds a stock batch bought on an invoice, at the total on the supplier's paper (BATCH TOTAL RULE); never without its invoice (BATCH_NEEDS_INVOICE, STOCK FROM AN INVOICE RULE, 0371; no source input since 0372)
- [receive_stock_lines](rpc/receive_stock_lines.sql) — [K] more of a paper's lines on an invoice already open, all at once (INVOICE LINES RULE, 0323)
- [correct_batch](rpc/correct_batch.sql) — fixes a batch's quantity, total or expiry date (0446) and everything that came from it
- [delete_unused_batch](rpc/delete_unused_batch.sql) — deletes a batch nothing was taken from
- [record_invoice_payment](rpc/record_invoice_payment.sql) — [K] pays a supplier, records a supplier refund or write-off
- [cancel_invoice_transaction](rpc/cancel_invoice_transaction.sql) — [K] cancels a supplier money row; a retry with its key returns the first result (0248)
- [fn_record_movement](rpc/fn_record_movement.sql) — shared body of the four stock-out functions
- [record_damage](rpc/record_damage.sql) — [K] stock broken or lost, on the batch staff chose
- [record_write_off](rpc/record_write_off.sql) — [K] stock expired or thrown away
- [record_consumption](rpc/record_consumption.sql) — [K] stock used up while cooking (end-of-day estimate)
- [record_return_to_supplier](rpc/record_return_to_supplier.sql) — [K] stock given back to the supplier (lowers that invoice)
- [cancel_movement](rpc/cancel_movement.sql) — [K] undoes a damage (including a wasted or broken line), write-off, consumption or return; a sale is undone only by cancelling the line; a retry with its key returns the first result (0248)
- [create_product](rpc/create_product.sql) — [K] adds a product made by the business (a dish, a room night, a visit): always is_prepared; a bought one comes in on a supplier's paper (MENU MAKES PREPARED RULE, 0357); the unit is piece, kilo or litre, none chosen means piece (UNIT RULE, 0366)
- [update_product](rpc/update_product.sql) — changes a product: its section, name, whether it is sold now, or removes it (soft delete); a dead unit (portion, tray, gram, millilitre) cannot be set (UNIT RULE, 0366)
- [set_product_description](rpc/set_product_description.sql) — the owner writes a dish's short line for the customer app's menu, per language ('manage_menu')
- [set_product_barcode](rpc/set_product_barcode.sql) — gives, changes or clears a product's barcode from the Menu page ('manage_menu'; one product per code, 0323)
- [set_low_stock_limit](rpc/set_low_stock_limit.sql) — sets or clears the number at which a product sold from stock is Low (product.low_stock_limit, LOW STOCK RULE, 0353)
- [set_my_photo](rpc/set_my_photo.sql) — the customer's picture: Fasolya's illustration, their own photo, or none (0148)
- [set_enable_chat](rpc/set_enable_chat.sql) — the customer turns chat on or off; off also declines the requests waiting for them (0153)
- [set_my_customer_language](rpc/set_my_customer_language.sql) — (cloud) the customer chooses their app language (en, ar, syr, ku); it follows them to any phone (0199)
- [set_my_customer_email](rpc/set_my_customer_email.sql) — (cloud) after the customer adds an email on Account and types its code, saves the login's now-confirmed email on their row (PASSKEY SIGN-UP RULE, 0288)
- [set_product_price](rpc/set_product_price.sql) — sets a product's current price in the base currency (0 = free)
- [set_product_prep_cost](rpc/set_product_prep_cost.sql) — sets the cost of one unit of a product made in the kitchen (base currency), used as the line cost
- [create_menu](rpc/create_menu.sql) — [K] adds a menu section that prints its own tickets (kitchen, bar)
- [update_menu](rpc/update_menu.sql) — renames or removes a menu section (soft delete: products and old lines still point to it)
- [set_printer](rpc/set_printer.sql) — names a printer the shop PC found, or changes its name and paper (PRINTER RULE), or whether it prints bills and receipts, one per business (BILL PRINT RULE)
- [remove_printer](rpc/remove_printer.sql) — forgets a printer and every section it prints (a hard delete on the SOFT-DELETE RULE's list); the bills printer forgotten, no bill or receipt waits any more
- [set_menu_printer](rpc/set_menu_printer.sql) — makes a printer print a menu section's tickets
- [set_print_cancelled](rpc/set_print_cancelled.sql) — the business's one "Print cancelled dishes" switch, on every printer (CANCEL TICKET RULE)
- [remove_menu_printer](rpc/remove_menu_printer.sql) — stops a printer printing a section (a hard delete on the SOFT-DELETE RULE's list)
- [add_shortcut_order](rpc/add_shortcut_order.sql) — saves a quick note for order lines ("no onion")
- [remove_shortcut_order](rpc/remove_shortcut_order.sql) — deletes a saved quick note (hard delete on the SOFT-DELETE RULE's list)
- [create_place](rpc/create_place.sql) — [K] adds a table, room, counter spot or clinic room
- [update_place](rpc/update_place.sql) — changes a place's number or label, closes it for repair (not_available) or removes it (soft delete)
- [create_supplier](rpc/create_supplier.sql) — [K] adds a supplier; its zero summary rows per currency are made by trigger
- [update_supplier](rpc/update_supplier.sql) — changes or removes a supplier (soft delete: invoice history stays); removed only with no money open with them (0259)
- [create_expenditure_type](rpc/create_expenditure_type.sql) — [K] adds a kind of expense (rent, electricity)
- [update_expenditure_type](rpc/update_expenditure_type.sql) — renames or removes a kind of expense (soft delete)
- [add_currency](rpc/add_currency.sql) — the owner adds another currency the business accepts (never a second base)
- [update_currency](rpc/update_currency.sql) — the owner corrects a currency's code (only while no money row uses it, BASE CURRENCY CHANGE RULE and trg_currency_lock_fields), changes its symbol, or stops offering it
- [delete_currency](rpc/delete_currency.sql) — the owner deletes a currency nothing uses (never the base)
- [set_exchange_rate](rpc/set_exchange_rate.sql) — the owner sets a currency's rate to the base currency, typed the way it is read: "1 <stronger> = X <weaker>" (RATE PRECISION RULE)
- [find_or_create_business_customer](rpc/find_or_create_business_customer.sql) — finds the business's customer with this phone, or adds one under a name no other customer has (BUSINESS_CUSTOMER — FIND OR CREATE, CUSTOMER NAME RULE)
- [update_business_customer](rpc/update_business_customer.sql) — changes or removes one of the business's customers; a name another customer has is refused (CUSTOMER NAME RULE)
- [add_staff](rpc/add_staff.sql) — the owner adds a staff member with a POS login (slug + username + password)
- [update_staff](rpc/update_staff.sql) — the owner changes a staff member's username or password (NULL keeps it), suspends or reactivates them, or removes them for good
- [set_owner_pos_login](rpc/set_owner_pos_login.sql) — the owner sets their own POS username and password, needed before switching to hybrid (LOCAL LOGIN RULE)
- [set_staff_permission](rpc/set_staff_permission.sql) — gives (true) or takes away (false) one permission of a staff member, under the GRANT LIMIT RULE: the caller needs 'grant_permissions' and may give or take away only permissions they hold themselves (the owner holds all); never on the owner's row
- [set_my_language](rpc/set_my_language.sql) — the logged-in staff member chooses their app language (en, ar, syr, ku); it follows them to any device (0198)
- [set_my_theme](rpc/set_my_theme.sql) — the logged-in staff member chooses their own look, light / dark / system (color_mode); it follows them to any device
- [add_product_image](rpc/add_product_image.sql) — adds a photo row and builds its storage path itself (PHOTO PATH RULE): {id_business}/products/{id_product}/{id}.webp, and on the local server also local_path
- [delete_product_image](rpc/delete_product_image.sql) — deletes a photo row (hard delete on the SOFT-DELETE RULE's list) and returns its paths, so the app or the local worker deletes exactly this business's file
- [record_expenditure](rpc/record_expenditure.sql) — [K] records money the business spent that is not a supplier invoice (rent, a plumber)
- [cancel_expenditure](rpc/cancel_expenditure.sql) — [K] cancels an expense with a reversal row (REVERSAL RULE: currency, rate and staff come from the original); a retry with its key returns the first result (0248)
- [record_add_take_money](rpc/record_add_take_money.sql) — [K] cash put into the drawer (positive) or taken out (negative; always cash), or tips handed to staff by cash, card or transfer (0444)
- [cancel_add_take_money](rpc/cancel_add_take_money.sql) — [K] cancels a cash in / out or tip payout with a reversal row (REVERSAL RULE: currency, rate, staff, tip flag and payment method come from the original, 0444); a retry with its key returns the first result (0248)
- [create_booking](rpc/create_booking.sql) — [K] staff book a future visit (a calendar entry; it holds no money: a deposit goes on its bill, BOOKING DEPOSIT RULE)
- [update_booking](rpc/update_booking.sql) — changes a booking that is still pending (place, time, people, booker, departure, note)
- [open_booking_bill](rpc/open_booking_bill.sql) — opens a booking's deposit bill (BOOKING DEPOSIT RULE): no place yet, so no table looks taken
- [mark_booking_arrived](rpc/mark_booking_arrived.sql) — the booked guest arrived
- [cancel_booking](rpc/cancel_booking.sql) — marks a booking cancelled or a no-show
- [set_order_status](rpc/set_order_status.sql) — staff tap a delivery or takeaway order's next step: done, shipping, delivered, picked_up
- [cancel_online_order](rpc/cancel_online_order.sql) — [K] staff cancel an approved delivery or takeaway order (the customer phoned, the kitchen ran out), in one step: refused while the customer has paid anything (refund first), every line comes off the bill (stock back, or wasted), the customer sees 'cancelled' with the reason, and the empty bill closes; a retry with its key returns the first result, an order already cancelled ALREADY_CANCELLED (0251)
- [request_email_change](rpc/request_email_change.sql) — the owner asks to change the business's login email (email-code login, fn_owner_reauth, 0313; 1 hour)
- [confirm_email_change](rpc/confirm_email_change.sql) — with a login proven for the new email, changes business.email; old logins are refused
- [set_line_done](rpc/set_line_done.sql) — the kitchen marks a line ready (or not yet), only on an open bill
- [set_bill_request](rpc/set_bill_request.sql) — the waiter marks a table "Wants bill" or takes the mark off, only on an open bill (bill_requested_at)
- [move_bill](rpc/move_bill.sql) — a table's open bill moves to another free, available table, with everything on it
- [fn_money_back](rpc/fn_money_back.sql) — MONEY BACK (CORRECTIONS): gives back an amount of a bill, first off the tabs of everyone on it (or whom staff chose, p_debts), then off what was written off or forgiven, the rest as money, never more than came in (0253); the money in the currency chosen (fn_refund_money, 0276)
- [fn_refund_money](rpc/fn_refund_money.sql) — REFUND CURRENCY RULE: saves money handed back as one 'refund' row in the currency staff chose, worth at least what goes back, the bill counting exactly that (0276); 1:1 non-base currencies (rate = 1) keep exact base amounts (0430)
- [fn_close_debt](rpc/fn_close_debt.sql) — one person's part of a bill put on their tab while close_bill closes it: a customer without the app, or a guest through the request they confirmed for exactly this amount (0253)
- [fn_close_debts](rpc/fn_close_debts.sql) — SEVERAL ON THE TAB RULE: the people at a table who each take part of the bill on their tab; locks their customers in id order, then saves each part through fn_close_debt (0253); the same request or customer twice is INVALID_VALUE before anything is saved (0255)
- [fn_receive_lines](rpc/fn_receive_lines.sql) — INVOICE LINES RULE: a paper's lines saved as batches on one invoice, new products made and barcodes given, the known products locked in id order first (0323); a new product's unit is piece, kilo or litre (UNIT RULE, 0366); the same new product on two lines of one paper is one product with two batches (0374)
- [write_off_debt](rpc/write_off_debt.sql) — [K] forgives all or part of a customer's debt on one bill (a customer who will never pay): a 'debt_write_off' row in the base currency
- [refund_bill](rpc/refund_bill.sql) — [K] money back on a closed bill with no item coming back (a complaint): raises the bill's discount by the amount (a percent discount is first turned into the amount it took off), then gives the same amount back as MONEY BACK says; money goes back in the currency chosen (0276)
- [list_overpaid_bills](rpc/list_overpaid_bills.sql) — lists reservations in this business with an unreturned overpayment balance on reservation_transaction (type = 'overpayment', 0424), newest first; works on both cloud and local servers
- [refund_overpayment](rpc/refund_overpayment.sql) — [K] returns an overpayment recorded on a reservation (type = 'overpayment', 0424) directly on reservation_transaction even when the bill is closed; cash lowers the drawer, card/transfer leaves it unchanged; never alters reservation.paid or sales reports; 1:1 non-base currencies keep exact base amounts (0430)
- [return_items](rpc/return_items.sql) — [K] a customer brings items back (above all a shop's return the next day); a fixed discount shrinks with the bill (RETURN DISCOUNT RULE); money goes back only when the bill is already closed (OPEN BILL RULE); money goes back in the currency chosen (0276); the same line twice in one return is added into one quantity first (0364)
- [correct_transaction](rpc/correct_transaction.sql) — [K] fixes a bill money row saved with the wrong method (payment, refund, debt payment, tip), on the wrong customer (debt, debt payment), or with the wrong currency, amount or cash change (payment, refund, debt payment, tip): cancels it and saves a corrected copy (id_corrected_transaction); a payment's change goes with it, cancelled before the copy (0258), and can be edited, added, switched to another currency or cleared (0447); checks the drawer and tips once at its end (0270); "count it at today's rate" for a row saved at a mistyped rate (0274; 0437: debt payments split overpay into immediate refunded overpayment and write off cash-change loss as debt_write_off); a bill payment's copy is capped with its change (0275); money going back in the currency chosen (0276) (0277: CHANGE CURRENCY RULE)
- [approve_online_order](rpc/approve_online_order.sql) — puts one whole app order on one bill (internal; cloud function or the local server's program); a delivery or takeaway joins the bill it is given only while that order is still 'preparing' (0226); a dish with a line already, cancelled too, adds nothing (0265)
- [fn_discharge_join_row](rpc/fn_discharge_join_row.sql) — (cloud) the ONE place a join ends (LEAVING RULE): marks it left, deletes every chat of this customer at this business for both people (messages first), expires their open gift wish nobody gifted yet, their app orders still waiting on that bill (0098), and gives back the gifts they made from it that staff have not approved (0103)
- [fn_discharge_join_tables](rpc/fn_discharge_join_tables.sql) — (cloud) cleans the cloud-only rows of a bill the moment it is saved closed on the cloud, in both modes (BILL CLOSED CLEANUP RULE): ends every open join of it (fn_discharge_join_row), reopens wishes this bill had gifted but staff had not approved, expires wishes whose wisher's bill closed, and settles the app orders still waiting on it (BILL CLOSED, ORDERS WAITING): already on the bill → approved, otherwise → expired
- [register_business](rpc/register_business.sql) — (cloud) sign-up (BUSINESS REGISTRATION RULE, CLOUD FIRST RULE): creates the business in cloud mode and its base currency in one transaction; triggers add the owner's staff row, the invoice counter, the sync row and the drawer row; and the free first month (SUBSCRIPTION RULE)
- [record_subscription_payment](rpc/record_subscription_payment.sql) — (cloud) one confirmed payment = one month; called only by the billing Edge Function (role fasolya_billing); the same payment sent twice adds one month, a wrong amount none (SUBSCRIPTION RULE)
- [reverse_subscription_payment](rpc/reverse_subscription_payment.sql) — (cloud) a lost chargeback: marks its paid month reversed, so the paid time moves back; called only by the billing Edge Function (SUBSCRIPTION RULE point 8)
- [custom_access_token_hook](rpc/custom_access_token_hook.sql) — (cloud) supabase's access token hook: before a login pass is issued, adds id_business and id_staff for the owner (business.email) only; staff log in through the server (0035)
- [register_customer](rpc/register_customer.sql) — (cloud) creates the logged-in customer's account row (Customer.id = auth.uid()) at the name step; a name and a nickname required, also with Face ID, and given to an account kept from before with none (0291); a deleted account opens again empty (0082); calling it again changes nothing; a Face ID account gets no email (0288)
- [update_my_profile](rpc/update_my_profile.sql) — (cloud) the customer changes their own name, nickname and look, light / dark / system (color_mode); never takes the name or nickname away (0291)
- [add_contact](rpc/add_contact.sql) — (cloud) the customer saves a phone for delivery orders
- [remove_contact](rpc/remove_contact.sql) — (cloud) the customer removes a saved phone (hard delete on the SOFT-DELETE RULE's list; orders keep their own copy)
- [add_location](rpc/add_location.sql) — (cloud) the customer saves a delivery address for delivery orders: city from the city list, street, unit (CITY LIST RULE)
- [remove_location](rpc/remove_location.sql) — (cloud) the customer removes a saved address (hard delete on the SOFT-DELETE RULE's list; orders keep their own copy)
- [join_reservation](rpc/join_reservation.sql) — (cloud) a customer joins a bill by scanning its QR code (HOW A CUSTOMER JOINS A BILL); locks the customer's own row first, so one account is seated in one place only (ONE PLACE RULE)
- [leave_table](rpc/leave_table.sql) — (cloud) the customer taps "Leave table": ends their own open join at this business (chats deleted, open wish expired)
- [ask_for_bill](rpc/ask_for_bill.sql) — (cloud) a customer seated at a table asks for the bill; for a hybrid business saved on the cloud copy only (SYNC LOCK GUARD exception); the business lock first (0267)
- [checkout_order](rpc/checkout_order.sql) — (cloud) a customer places an order (CHECKOUT RULE): every line of the checkout in one call, sharing one order_group the function makes; at most 1,000 different items (0143)
- [cancel_pending_order](rpc/cancel_pending_order.sql) — (cloud) the customer cancels their order while it still waits for staff: every line of that checkout together, in one statement
- [restore_cancelled_order](rpc/restore_cancelled_order.sql) — (cloud) that customer sends a cancelled order back to waiting, with a fresh 30 minutes; staff and a direct write cannot
- [create_gift_wish](rpc/create_gift_wish.sql) — (cloud) a seated customer wishes for one item others here can gift (GIFT WISH RULE, restaurants only): one open wish at a time, and not when a gift was already received here this month (business time zone)
- [list_gift_wishes](rpc/list_gift_wishes.sql) — (cloud) the open wishes in the restaurant a seated customer may gift: only the wish, the wisher's nickname, the item and the table ("A5"), never anyone's id (customers stay anonymous)
- [gift_wish](rpc/gift_wish.sql) — (cloud) a seated customer at another table gifts a wish: the item will be billed to their bill once staff approve it
- [list_people_here](rpc/list_people_here.sql) — (cloud) for chat (CUSTOMER CHAT RULE): the other seated customers here who have a nickname and chat on (0153): nickname, table ("A5") and join number only, never an id, name, phone or email; nobody blocked either way
- [request_chat](rpc/request_chat.sql) — (cloud) asks a person picked by their join number for a one-to-one chat (CUSTOMER CHAT RULE)
- [answer_chat](rpc/answer_chat.sql) — (cloud) the person asked accepts or declines a chat
- [send_chat_message](rpc/send_chat_message.sql) — (cloud) sends a message locked on the phone in an accepted chat, only while both people are still seated here; plain text refused, the two keys copied from the chat (CHAT ENCRYPTION RULE, 0298)
- [set_chat_key](rpc/set_chat_key.sql) — (cloud) the customer's phone puts its public key on a chat it is in (CHAT ENCRYPTION RULE, 0298)
- [block_customer](rpc/block_customer.sql) — (cloud) blocks someone picked from the list (join number) or from an open chat: any chat between the two is deleted at once, and neither can ask the other again anywhere until the blocker unblocks
- [unblock_customer](rpc/unblock_customer.sql) — (cloud) the blocker removes a block (hard delete on the SOFT-DELETE RULE's list)
- [list_my_blocks](rpc/list_my_blocks.sql) — (cloud) the people the caller blocked, by nickname only, so they can unblock
- [list_my_chats](rpc/list_my_chats.sql) — the seated customer's chats here, with the other person's nickname and table, state and who asked (0149)
- [delete_customer_account](rpc/delete_customer_account.sql) — (cloud) the customer deletes their account (CUSTOMER ACCOUNT DELETION RULE): personal data erased everywhere it is theirs, money history kept; keeps the login when it owns a business (delete_login, 0080)
- [get_business](rpc/get_business.sql) — (cloud) what the customer app needs to open go.fasolya.com/<slug>: the business id, name, type, whether it is closed, whether it takes orders now (SUBSCRIPTION RULE), and where it is (BUSINESS DIRECTORY RULE); a visitor who is not signed in may call it (0119)
- [set_business_location](rpc/set_business_location.sql) — (cloud) the owner sets where the business is: city from the list, street, unit, directions, map point; both modes (BUSINESS DIRECTORY RULE)
- [set_search_listing](rpc/set_search_listing.sql) — (cloud) the owner lets search engines show the business, or not; both modes (SEARCH LISTING RULE)
- [list_search_listings](rpc/list_search_listings.sql) — (cloud) a visitor's read: the link names of the open businesses whose owners did not turn it off (never chosen = shown, 0294), for the sitemap (SEARCH LISTING RULE)
- [payment_gateway_owner](rpc/payment_gateway_owner.sql) — (cloud) the payment-gateway cloud function's check with the caller's login: the owner's email login at any time, never the POS login (EMAIL_LOGIN_NEEDED, 0310); which Vault secret is saved (ONLINE PAYMENT GATEWAY RULE)
- [save_payment_gateway](rpc/save_payment_gateway.sql) — (cloud) saves a provider account after the provider accepted it; called only by the payment-gateway cloud function (role fasolya_payments) (ONLINE PAYMENT GATEWAY RULE)
- [record_payment_gateway_test](rpc/record_payment_gateway_test.sql) — (cloud) "Test connection": records the provider's answer; a failed check switches online payment off; fasolya_payments only (ONLINE PAYMENT GATEWAY RULE)
- [set_payment_gateway_enabled](rpc/set_payment_gateway_enabled.sql) — (cloud) the owner lets customers pay online with a checked account, or stops it; both modes (ONLINE PAYMENT GATEWAY RULE)
- [get_payment_gateways](rpc/get_payment_gateways.sql) — (cloud) the owner's Online payments card: each account without its secret, only the last 4 characters (ONLINE PAYMENT GATEWAY RULE)
- [fn_payment_gateway_settings_ok](rpc/fn_payment_gateway_settings_ok.sql) — (cloud) internal: each provider's settings keys, shared by the table's CHECK and the save (ONLINE PAYMENT GATEWAY RULE)
- [start_online_payment](rpc/start_online_payment.sql) — (cloud) a seated customer's Pay online: full, mine or custom, the amount worked out by the database, tries still waiting counted (ONLINE PAYMENT GATEWAY RULE)
- [start_debt_payment](rpc/start_debt_payment.sql) — (cloud) a customer pays a confirmed, unreversed debt online, all or a part, the tries on their way counted (ONLINE PAYMENT GATEWAY RULE point 12, 0319, 0432)
- [set_online_payment_ref](rpc/set_online_payment_ref.sql) — (cloud) keeps the provider's reference on a try, under the business lock (0435), the try's and then its bill's lock (0361); fasolya_payments only (ONLINE PAYMENT GATEWAY RULE)
- [finish_online_payment](rpc/finish_online_payment.sql) — (cloud) the provider's answer: paid (a card payment on a cloud business's bill, a card debt payment on the debt: 0319, or an overpayment when late: 0425, reporting overpaid: 0435) or failed; fasolya_payments only (ONLINE PAYMENT GATEWAY RULE)
- [my_online_payment](rpc/my_online_payment.sql) — (cloud) the customer's own try, its provider, and whether a paid try landed as an overpayment (0435), for the confirmation on the way back from the provider's page (ONLINE PAYMENT GATEWAY RULE)
- [fn_business_location_json](rpc/fn_business_location_json.sql) — (cloud) where one business is, with city and country names, as the customer app shows it (internal)
- [fn_distance_km](rpc/fn_distance_km.sql) — (cloud) the straight-line distance in km between two map points; the one formula for near me and the 50 km check (internal)
- [search_businesses](rpc/search_businesses.sql) — (cloud) signed-in customers find open businesses by name or city (typed, in any of the four languages), type and near me; pinned first; 30 a page (BUSINESS DIRECTORY RULE)
- [add_favourite_business](rpc/add_favourite_business.sql) — (cloud) the customer pins a business (a second pin changes nothing)
- [remove_favourite_business](rpc/remove_favourite_business.sql) — (cloud) the customer unpins a business (hard delete on the SOFT-DELETE RULE's list)
- [get_menu](rpc/get_menu.sql) — (cloud) a business's menu for customers: active products that can be ordered (no dish without a kitchen cost, 0306) with their section, name, unit, price and uploaded photos; a visitor who is not signed in may call it (0119)
- [get_my_profile](rpc/get_my_profile.sql) — the customer's own name, email, nickname, look (color_mode) and language (CUSTOMER NAME READ RULE)
- [get_my_bill](rpc/get_my_bill.sql) — (cloud) the bill the seated customer joined: its lines (combined per product, active only), discount, total, paid and the join code for friends; each line says whether it is the caller's own, and my_total adds those (0292) with their share of the bill's discount (0293)
- [get_my_seat](rpc/get_my_seat.sql) — where the customer sits now, at any business: the place, the table and since when (0147)
- [list_my_debts](rpc/list_my_debts.sql) — (cloud) the customer's "My debts": each unreversed debt put on their account, what is still owed and their answer (DEBT CONFIRMATION RULE, 0432), with the currency's code and symbol (0191; no decimal places since 0244) and the ways the place takes payments online (pay_methods, 0319); only the current account's (0082)
- [answer_debt](rpc/answer_debt.sql) — (cloud) the customer confirms or denies an unreversed debt; final; never changes the business's books (DEBT CONFIRMATION RULE, 0432); only the current account's (0082)
- [list_my_orders](rpc/list_my_orders.sql) — (cloud) the customer's own app orders: waiting ones (and why one was rejected or expired) and approved delivery / takeaway orders with their current step; only the current account's (0082)
- [list_my_visits](rpc/list_my_visits.sql) — the customer's History: every closed bill they were on, with its dishes, total and their own unreversed debt, all / paid / unpaid and by days, 20 a page (0147, 0312, 0432)
- [fn_server_login](rpc/fn_server_login.sql) — (cloud) the first line of every function a business's local server calls on the cloud: the login must be that business's sync account or printer server (login_kind 'sync' or 'server'), and its server id must be the business's one active local server (ONE ACTIVE SERVER RULE)
- [approve_online_order_cloud](rpc/approve_online_order_cloud.sql) — (cloud) cloud mode: staff answer the lines of an app order still waiting in ONE transaction (WHO MAY CALL IT; each on its own, 0223; joins the order's bill only while it is open, 0225): lock the order's rows, put the approved ones on one bill (approve_online_order, with the rows' own values), mark them approved and the unticked ones rejected with their reason; refused while the business has no paid time (SUBSCRIPTION RULE)
- [set_pending_order_status](rpc/set_pending_order_status.sql) — (cloud) hybrid "Approval order" step 2 (approves and rejects, before the bill there, 2026-12-07): the business's own local server sets waiting app orders approved or rejected on the cloud, each ONLY IF it is still waiting, and learns what each row is now; hybrid businesses only (0078); refuses 'approved' with SYNC_LOCKDOWN while a mode switch is in progress (0443)
- [read_bill_debts](rpc/read_bill_debts.sql) — (cloud) hybrid DEBT CONFIRMED FIRST RULE: the shop PC reads one bill's debt requests, read only, to close it on a confirmed one
- [list_bill_debts](rpc/list_bill_debts.sql) — (cloud) the Close bill window: the guests at the bill by nickname and its debt requests, the name and phone only once confirmed (DEBT CONFIRMED FIRST RULE)
- [list_bill_debts_server](rpc/list_bill_debts_server.sql) — (cloud) the same for a hybrid shop PC's tablet, after the PC checked its login (shop-pc/server/src/cloud/debts.ts)
- [ask_debt](rpc/ask_debt.sql) — (cloud) staff ask a seated guest to confirm a debt; the bill closes on it only once they confirm (DEBT CONFIRMED FIRST RULE)
- [ask_debt_server](rpc/ask_debt_server.sql) — (cloud) the same for a hybrid shop PC's tablet
- [remove_debt_request](rpc/remove_debt_request.sql) — (cloud) staff take a debt request back while the bill is open; a shared phone is erased (DEBT CONFIRMED FIRST RULE)
- [remove_debt_request_server](rpc/remove_debt_request_server.sql) — (cloud) the same for a hybrid shop PC's tablet
- [list_my_debt_requests](rpc/list_my_debt_requests.sql) — (cloud) the debts places ask this customer to confirm, for the bell's cards (DEBT CONFIRMED FIRST RULE)
- [answer_debt_request](rpc/answer_debt_request.sql) — (cloud) the customer confirms (sharing one of their phones and their name) or denies a debt a place asks (DEBT CONFIRMED FIRST RULE)
- [fn_bill_debts](rpc/fn_bill_debts.sql) — (cloud) what list_bill_debts and list_bill_debts_server answer: seats by nickname, requests, name and phone only once confirmed
- [fn_ask_debt](rpc/fn_ask_debt.sql) — (cloud) the shared part of ask_debt and ask_debt_server: checks the seat, the bill, the amount and that the guest is not an inactive customer, saves the request
- [fn_remove_debt_request](rpc/fn_remove_debt_request.sql) — (cloud) the shared part of remove_debt_request and remove_debt_request_server
- [fn_debt_request_read](rpc/fn_debt_request_read.sql) — (cloud) one debt request of one bill, for close_bill and the debt guard, read from debt_request
- [fn_debt_request_read (local)](rpc/fn_debt_request_read_local.sql) — (local) the shop PC's half: reads app.bill_debts, set by the shop PC program from read_bill_debts; else DEBT_NEEDS_INTERNET
- [list_deleted_customers](rpc/list_deleted_customers.sql) — (cloud) cUSTOMER ACCOUNT DELETION RULE step 2: the deleted customers who still have a finished delivery record at this business whose phone or address is not erased yet (read from the cloud's copy)
- [mark_product_image_uploaded](rpc/mark_product_image_uploaded.sql) — (cloud) cloud mode: after the app uploaded a photo to the path the database built, marks it uploaded, only if the file really is in the storage bucket (PHOTO PATH RULE)
- [close_business](rpc/close_business.sql) — (cloud) the owner closes the business for good (CLOSED BUSINESS RULE): every write is refused from then on, nobody logs in, the link shows "closed", all data is kept and the slug stays taken
- [save_push_subscription](rpc/save_push_subscription.sql) — (cloud) saves where to send Web Push to this device, for the logged-in staff member or customer, as the app says (p_app, 0080; CLAUDE.md section 8)
- [remove_push_subscription](rpc/remove_push_subscription.sql) — (cloud) turns push off on this device for the logged-in person, in the app that asks (p_app, 0080; hard delete on the SOFT-DELETE RULE's list)
- [fn_rls_server_business](rpc/fn_rls_server_business.sql) — (cloud) for read policies (RLS): the login's business when the login is that business's ACTIVE local server (sync account or printer server, ONE ACTIVE SERVER RULE), otherwise NULL
- [fn_rls_customer_since](rpc/fn_rls_customer_since.sql) — (cloud) when the login's current customer account started; customer read policies show only rows made since (0082)
- [fn_rls_customer_order_current](rpc/fn_rls_customer_order_current.sql) — (cloud) true when a delivery's bill was opened since the customer account started (0082)
- [erase_customer_delivery_data](rpc/erase_customer_delivery_data.sql) — cUSTOMER ACCOUNT DELETION RULE step 3: replaces the phone and address of a deleted customer's FINISHED (delivered / picked up / cancelled, and its bill closed) delivery records of one business with '[erased]' (the delivery CHECK stays true)
- [fn_reconcile_truth](rpc/fn_reconcile_truth.sql) — the true values of one cached row (each recount formula, once)
- [fn_reconcile_find](rpc/fn_reconcile_find.sql) — every row of one kind whose cache differs from its true count
- [fn_reconcile_fix](rpc/fn_reconcile_fix.sql) — fixes one cached row under the business lock, with Log and developer alert, always resetting app.reconcile before returning (0434)
- [make_monthly_snapshots](rpc/make_monthly_snapshots.sql) — makes every missing finished month's snapshot
- [cleanup_request_keys](rpc/cleanup_request_keys.sql) — deletes request keys older than 2 days
- [cleanup_login_attempts](rpc/cleanup_login_attempts.sql) — deletes wrong-login rows older than 24 hours, and a shop PC's right logins older than 7 days (LOGIN TRY LIMIT RULE)
- [note_passkey_signup](rpc/note_passkey_signup.sql) — (cloud) counts one Face ID sign-up by address and refuses the 31st in an hour (SIGNUP_LIMIT); called by the customer-signup cloud function (PASSKEY SIGN-UP RULE)
- [check_staff_password](rpc/check_staff_password.sql) — the one staff and owner POS login check, called by the login servers as fasolya_login; blocks a guessing address, never the person elsewhere; on a shop PC slows a username guessed from many addresses, except on a tablet that person uses, known by its address or its own name (LOGIN TRY LIMIT RULE, point 7: 0397, 0400)
- [fn_check_password](rpc/fn_check_password.sql) — refuses a weak new password: 8+ characters, a letter in any language, a number, a special character (STAFF PASSWORD RULE)
- [fn_login_time](rpc/fn_login_time.sql) — the time a logout is dated with: now(), on the shop PC the time its program gives, corrected by the cloud's (STAFF TOKEN RULE)
- [fn_staff_token_stale](rpc/fn_staff_token_stale.sql) — a POS token from before the last login change, or without a 12-hour lifetime, is refused (STAFF TOKEN RULE)
- [fn_owner_reauth](rpc/fn_owner_reauth.sql) — (cloud) the owner's email login (an email code), at any time since 0313, never the POS login (EMAIL_LOGIN_NEEDED), for the actions that cannot be undone (OWNER REAUTH RULE)
- [run_daily_jobs](rpc/run_daily_jobs.sql) — the hourly procedure: full recount, snapshots, cleanup, per business, and closed bills printed by 7 am; clamps a future daily_job_run.last_day back after a backward clock correction (0445); one business's failure is logged and the job goes on (MISSED NIGHT RULE)
- [apply_sync_batch](rpc/apply_sync_batch.sql) — (cloud) the one gate for a local server's pushes (SYNC PUSH CHECK, triggers skip while app.sync_push is on, queue order, rows already saved skipped: 0263); refused while the business has no paid time (SUBSCRIPTION RULE)
- [get_sync_position](rpc/get_sync_position.sql) — (cloud) the active local server reads the highest queue row the cloud has applied (SYNC POSITION RULE); during a move, the online payments still on their way to a bill (0307)
- [requeue_after_cloud_restore](rpc/requeue_after_cloud_restore.sql) — (local) after a cloud restore, sends again the sent rows the cloud lost; refuses when they were already deleted here (SYNC POSITION RULE)
- [next_sync_batch](rpc/next_sync_batch.sql) — (local) the sync worker's next rows, oldest first, never skipping a row that waits for its retry (SYNC BATCH RULE)
- [count_unsent_sync_rows](rpc/count_unsent_sync_rows.sql) — (local) how many of the business's changes have not reached the cloud yet, for the sync worker's report
- [check_stale_sync_queue](rpc/check_stale_sync_queue.sql) — (local) the stale queue alert: the oldest change waiting 30 minutes writes SYNC_STUCK_ROWS once, 1 hour once more as critical
- [sync_barrier_lock](rpc/sync_barrier_lock.sql) — (local) the move back to the cloud, steps 1-2: lock once at most 100 changes wait, the oldest is not refused (0284), no photo waits and the Log is here
- [sync_barrier_progress](rpc/sync_barrier_progress.sql) — (local) the move back to the cloud, steps 3 and 5: changes left, progress, the 5-minute timeout
- [sync_barrier_end](rpc/sync_barrier_end.sql) — (local) the move back to the cloud ends: moved for good (the shop PC never refuses since 2026-12-19; refused with SYNC_CHECKSUM_MISMATCH before)
- [request_owner_pos_password](rpc/request_owner_pos_password.sql) — (cloud) the owner of a hybrid business sets a new shop PC password from the cloud, with a fresh email login
- [confirm_owner_pos_password](rpc/confirm_owner_pos_password.sql) — (cloud) the shop PC says it took the owner's new password; that request is removed
- [apply_owner_pos_password](rpc/apply_owner_pos_password.sql) — (local) the shop PC puts the owner's new password on the owner's row, once, logging the owner's devices out
- [list_unsent_changes](rpc/list_unsent_changes.sql) — (local) on a switched-off shop PC, what people did there that never reached the cloud, a bill's actions on one card (UNSENT CHANGES screen)
- [next_system_errors](rpc/next_system_errors.sql) — (local) the shop PC's error rows not yet on the cloud, oldest first, for the log worker
- [mark_system_errors_synced](rpc/mark_system_errors_synced.sql) — (local) marks the error rows the cloud accepted as sent
- [carry_on_system_errors](rpc/carry_on_system_errors.sql) — (local) a new or emptied shop PC's unsent error rows are numbered after the highest the cloud holds
- [finish_sync_rows](rpc/finish_sync_rows.sql) — (local) the rows the cloud saved are done
- [fail_sync_row](rpc/fail_sync_row.sql) — (local) a refused row waits 10 s, 30 s, 1 min, 2 min, then every 5 minutes; the rest of its batch waits as it was (RETRY RULE)
- [mark_server_replaced](rpc/mark_server_replaced.sql) — (local) the cloud said SERVER_REPLACED: this PC takes no more writes (ONE ACTIVE SERVER RULE)
- [push_system_errors](rpc/push_system_errors.sql) — (cloud) the local server pushes its own error rows; a number another row has is answered with the highest held, never skipped
- [approve_local_server](rpc/approve_local_server.sql) — (cloud) the owner approves the PC waiting to become the business's one active local server (SERVER APPROVAL RULE); an online payment the PC before took but never sent is given to the new one again (0375)
- [request_local_server](rpc/request_local_server.sql) — (cloud) any staff member asks from a new shop PC, with the PC's secret; it waits for the owner (SERVER APPROVAL RULE, SHOP PC SECRET RULE)
- [check_local_server](rpc/check_local_server.sql) — (cloud) the signing function's check that a shop PC asking for its cloud logins is a business's active server, and which one, from its secret alone (TOKEN SIGNING RULE b, SHOP PC SECRET RULE)
- [fn_shop_pc_id](rpc/fn_shop_pc_id.sql) — (cloud) a shop PC's id, the fingerprint of its secret (SHOP PC SECRET RULE)
- [get_local_server_status](rpc/get_local_server_status.sql) — (cloud) the owner's Shop PC card: the business's PC, the one waiting with who asked and when, the mode, the copy's progress, the photos' progress (0183), the changes waiting and OUT_OF_TOUCH / STUCK (worked out by fn_shop_pc_health, 0382)
- [download_rows](rpc/download_rows.sql) — (cloud) the active shop PC copies its business page by page while the cloud is frozen, the staff's password hashes too, and learns first how many rows will come (LOCAL START RULE)
- [report_local_server](rpc/report_local_server.sql) — (cloud) the active shop PC reports its copy's progress, its changes waiting and its photos fetched and sent (0183), for the owner's Shop PC card
- [report_server_version](rpc/report_server_version.sql) — (cloud) the active shop PC, in both modes, says which version of our program it runs, for the admin app (0377)
- [fn_admin_login](rpc/fn_admin_login.sql) — (cloud) internal: every admin function's first line: an admin not switched off, signed in with an email code; a change needs a code from the last 10 minutes and takes the admin lock (ADMIN LOGIN RULE, 0379)
- [fn_admin_text_ok](rpc/fn_admin_text_ok.sql) — (cloud) internal: the one check of an admin's typed email and reason (0379)
- [admin_sign_in](rpc/admin_sign_in.sql) — (cloud) the admin app after the email code: links the login to its admin the first time (0379)
- [admin_list_admins](rpc/admin_list_admins.sql) — (cloud) the admins, switched off and not signed in yet included (0379)
- [admin_add_admin](rpc/admin_add_admin.sql) — (cloud) an admin adds an admin by email, or switches one back on (0379)
- [admin_disable_admin](rpc/admin_disable_admin.sql) — (cloud) an admin switches another off, never themself; their devices are forgotten (0379); never support@fasolya.com (ADMIN_KEPT, 0391)
- [admin_delete_admin](rpc/admin_delete_admin.sql) — (cloud) an admin deletes another, never themself or support@fasolya.com: gone from the list, refused at once, devices forgotten, the row kept for the record (0391)
- [admin_list_alert_emails](rpc/admin_list_alert_emails.sql) — (cloud) the addresses that get the alert emails (0379)
- [admin_add_alert_email](rpc/admin_add_alert_email.sql) — (cloud) adds an address to the alert emails (0379)
- [admin_remove_alert_email](rpc/admin_remove_alert_email.sql) — (cloud) stops the alert emails to an address, keeping who and when (0379)
- [admin_save_push_subscription](rpc/admin_save_push_subscription.sql) — (cloud) an admin turns alert notifications on for this device (0379)
- [admin_remove_push_subscription](rpc/admin_remove_push_subscription.sql) — (cloud) an admin turns them off on this device (0379)
- [admin_add_month](rpc/admin_add_month.sql) — (cloud) an admin adds a paid month to a business that paid by hand, once per request key (SUBSCRIPTION RULE point 9, 0380)
- [admin_reverse_month](rpc/admin_reverse_month.sql) — (cloud) an admin takes back the latest month an admin added (0380)
- [fn_admin_businesses](rpc/fn_admin_businesses.sql) — (cloud) internal: the one definition of each business's status (paid, free, unpaid, closed) and activity (a Log row in 7 days) for the admin app (0381)
- [admin_list_businesses](rpc/admin_list_businesses.sql) — (cloud) the admin app's table of businesses, by type and status, searched, sorted and paged (TABLE READ RULE, 0381)
- [admin_business_counts](rpc/admin_business_counts.sql) — (cloud) the admin app's overview: businesses by status, active and signed up, in all and per type (0381)
- [fn_shop_pc_health](rpc/fn_shop_pc_health.sql) — (cloud) internal: how a business's active shop PC is doing (last reached the cloud, changes waiting, OUT_OF_TOUCH / STUCK / SWITCH_REFUSED), shared by the owner's Shop PC card and the admin app (0382)
- [admin_record_backup](rpc/admin_record_backup.sql) — (cloud) the nightly backup workflow reports a copy that reached R2; granted to no login (0383)
- [admin_list_backups](rpc/admin_list_backups.sql) — (cloud) the admin app's backup card: the last 30 copies and whether a night is missing (no copy in 26 hours) (0383)
- [fn_admin_find_alerts](rpc/fn_admin_find_alerts.sql) — (cloud) internal: the admin alert job's look: one admin_alert per problem (critical error, silent shop PC, stuck sync, missed nightly check, push no device has after 15 minutes, no backup), moved on while it lasts (ADMIN ALERT RULE, 0385)
- [check_admin_alerts](rpc/check_admin_alerts.sql) — (cloud) the alert job, pg_cron every 5 minutes: runs fn_admin_find_alerts and wakes admin-alert-sender through pg_net when an alert waits for its email or push (0385)
- [admin_alert_batch](rpc/admin_alert_batch.sql) — (cloud) the alert sender's batch: alerts of the last day not yet emailed or pushed, with the addresses and devices; granted to nobody (0385)
- [admin_alert_done](rpc/admin_alert_done.sql) — (cloud) the alert sender's report: email and push sent apart, gone devices forgotten; granted to nobody (0385)
- [admin_business_detail](rpc/admin_business_detail.sql) — (cloud) the admin app's window for one business: its months (which can be taken back), the plans, what admins did to it (0384)
- [admin_list_errors](rpc/admin_list_errors.sql) — (cloud) the admin app's error table: the developer's log grouped by code at a business, sorted, filtered, counted, paged (0384)
- [admin_error_rows](rpc/admin_error_rows.sql) — (cloud) the newest 20 rows of one error code at one business (0384)
- [admin_list_actions](rpc/admin_list_actions.sql) — (cloud) the record of what every admin did, newest first, paged (0384)
- [admin_list_alerts](rpc/admin_list_alerts.sql) — (cloud) the admin app's alerts and the bell's count (0384)
- [admin_mark_alerts_seen](rpc/admin_mark_alerts_seen.sql) — (cloud) an admin opened these alerts: off the bell for every admin (0384)
- [admin_list_shop_pcs](rpc/admin_list_shop_pcs.sql) — (cloud) the admin app's shop PC health table: version, last contact, changes waiting, problem, errors in 24 hours, PCs waiting for approval (TABLE READ RULE, 0382)
- [reject_local_server](rpc/reject_local_server.sql) — (cloud) the owner says no to the waiting PC; nothing else changes (SERVER APPROVAL RULE)
- [disconnect_local_server](rpc/disconnect_local_server.sql) — (cloud) the owner disconnects the business's active shop PC in cloud mode, cutting it off immediately (0409, SERVER APPROVAL RULE)
- [request_mode_switch](rpc/request_mode_switch.sql) — (cloud) the owner asks to switch to hybrid or to cloud
- [go_back_to_cloud](rpc/go_back_to_cloud.sql) — (cloud) the owner cancels a switch to hybrid in progress; the cloud id counters move past its ids first (0142)
- [cancel_move_to_cloud](rpc/cancel_move_to_cloud.sql) — (cloud) the owner takes back a move back to the cloud the shop PC has not finished; the business stays on its shop PC (0285)
- [switch_step](rpc/switch_step.sql) — (cloud) the local server's freeze / started / finish steps of a mode switch; the finish approves waiting orders already on a bill (0078); the finish first moves the cloud id counters past the business's ids (0142); the freeze waits for online payments already started (0307); the finish waits for any online payment on its way to a bill (0343)
- [fn_move_cloud_counters](rpc/fn_move_cloud_counters.sql) — (cloud) moves every synced table's shared id counter past one business's highest id, each table locked for a moment, before the cloud writes for it again (SYNC BARRIER step 4a, GO BACK TO CLOUD)
- [mark_lines_printed](rpc/mark_lines_printed.sql) — marks lines printed after the printer accepted them (print worker)
- [fn_print_jobs](rpc/fn_print_jobs.sql) — (internal) what the print worker prints next: bills with unprinted lines a printer prints, each line with its full quantity (split children added, 0249) and its printers (their factory number, name, paper and whether they print cancellations, 0405)
- [fn_mark_closed_bills_printed](rpc/fn_mark_closed_bills_printed.sql) — (internal) every hour from run_daily_jobs: lines of bills closed before 7:00 today are marked printed, and bills and receipts waiting since before 7:00 no longer wait (PRINTED BY 7 AM)
- [list_print_jobs](rpc/list_print_jobs.sql) — the shop PC's own role reads what to print next (hybrid)
- [list_print_jobs_cloud](rpc/list_print_jobs_cloud.sql) — (cloud) a cloud-mode business's shop PC reads what to print next
- [list_print_problems](rpc/list_print_problems.sql) — staff screens: "Printer problem: table 5's order didn't print", or its bill or receipt (BILL PRINT RULE)
- [fn_bill_prints](rpc/fn_bill_prints.sql) — (internal) what the bills printer prints next: the bills and receipts that wait, with their dishes, totals and how they were settled (BILL PRINT RULE)
- [list_bill_prints](rpc/list_bill_prints.sql) — the shop PC's own role reads the bills and receipts to print next (hybrid)
- [list_bill_prints_cloud](rpc/list_bill_prints_cloud.sql) — (cloud) a cloud-mode business's shop PC reads the bills and receipts to print next
- [mark_bill_printed](rpc/mark_bill_printed.sql) — a bill or receipt no longer waits once the bills printer took it, compare-and-set on the time it waited since (print worker)
- [mark_bill_printed_cloud](rpc/mark_bill_printed_cloud.sql) — (cloud) the same for the printer server in cloud mode
- [print_bill_again](rpc/print_bill_again.sql) — "Print" on the Bill page: the bill again while open, the receipt once closed, with a Log row (BILL PRINT RULE)
- [server_dns_name](rpc/server_dns_name.sql) — (cloud) the shop PC learns the one name the DNS cloud function writes records for (its business's link name); counts the call, at most 60 an hour for one shop PC (DNS_LIMIT, DNS CALL LIMIT RULE, 0399)
- [list_product_images](rpc/list_product_images.sql) — (local) the shop PC's photo worker reads every photo row, and whether its row has reached the cloud yet (IMAGE SYNC RULE)
- [check_photo_upload](rpc/check_photo_upload.sql) — (local) may this tablet's login put this photo's file on the shop PC (manage_menu, a photo made here and not yet sent)
- [mark_product_image_sent](rpc/mark_product_image_sent.sql) — (local) the cloud took a photo's file: marked uploaded, which reaches the cloud through sync
- [mark_product_image_lost](rpc/mark_product_image_lost.sql) — (local) a photo whose file is nowhere: local_path NULL and one IMAGE_LOST row (LOCAL START RULE step 4)
- [save_push_subscription_server](rpc/save_push_subscription_server.sql) — (cloud) a hybrid tablet's push sign-up, passed on by its shop PC for the staff member it checked (0184)
- [remove_push_subscription_server](rpc/remove_push_subscription_server.sql) — (cloud) the same, turned off (0184)
- [list_bill_requests](rpc/list_bill_requests.sql) — (cloud) the shop PC reads the customers' "Ask for the bill" it has not taken yet, kept on their seats (0184)
- [mark_bill_requests_sent](rpc/mark_bill_requests_sent.sql) — (cloud) the shop PC marks those asks taken, compare-and-set on their time (0184)
- [apply_bill_request](rpc/apply_bill_request.sql) — (local) the shop PC lights a bill "Wants bill" for a customer's ask; never a closed bill or an ask the waiter already answered (0185)
- [list_online_payments](rpc/list_online_payments.sql) — (cloud) a hybrid shop PC reads the customers' paid online payments it has not taken yet, and whose debt one pays (id_business_customer, 0319); a cloud business gets none (ONLINE PAYMENT GATEWAY RULE, 0300)
- [mark_online_payments_taken](rpc/mark_online_payments_taken.sql) — (cloud) the shop PC marks them taken, with the payment row it made on its bill or none (0300)
- [list_waiting_online_payments](rpc/list_waiting_online_payments.sql) — (cloud) the payment sweep's list: customers' online payments still waiting without an answer and due (fn_online_payment_due), at most 100, never asked first, then asked longest ago, each marked asked (asked_at) (ONLINE PAYMENT GATEWAY RULE point 9, 0302, 0316, 0360)
- [release_waiting_online_payments](rpc/release_waiting_online_payments.sql) — (cloud) the payment sweep gives back the tries its run listed but never asked about before its 25 seconds ran out: marked never asked, so the next run asks them first (ONLINE PAYMENT GATEWAY RULE point 9, 0369)
- [apply_online_payment](rpc/apply_online_payment.sql) — (local) the shop PC puts a customer's online payment on its bill as a card payment, once per cloud payment, for good (online_payment_taken, 0344); when the bill is already closed, records type = 'overpayment' on that reservation (0301, 0426)
- [apply_online_debt_payment](rpc/apply_online_debt_payment.sql) — (local) the shop PC puts a customer's online payment of a debt on that debt as a card debt payment, once per cloud payment, for good (online_payment_taken, 0344); when more than is still owed, records type = 'overpayment' on the debt's reservation (0320, 0426, 0429)
- [list_orphan_product_images](rpc/list_orphan_product_images.sql) — (cloud) the shop PC learns which files in its business's photo folder no photo row points to any more, and removes them
- [list_app_order_lines](rpc/list_app_order_lines.sql) — local only, the shop PC program's own: the app orders already on one of its bills, by pending id: for the APPROVAL CHECK (cancelled lines too, marked: 0266) and the bill an order's accepted dishes are on (the open-bills form is unused since 2026-12-07)
- [mark_lines_printed_cloud](rpc/mark_lines_printed_cloud.sql) — (cloud) the same for the printer server in cloud mode
- [cleanup_sync_queue](rpc/cleanup_sync_queue.sql) — (local) deletes sent sync_queue rows older than 30 days and keeps the highest deleted id (SYNC POSITION RULE)
- [run_cloud_hourly_jobs](rpc/run_cloud_hourly_jobs.sql) — (cloud) the hourly procedure: cloud-mode businesses erase deleted customers' delivery records; the owner's paid-time reminders are queued and sent notifications older than 7 days deleted
- [fn_queue_paid_time_reminders](rpc/fn_queue_paid_time_reminders.sql) — (cloud) queues the owner's push 7, 3 and 1 days before the paid time ends, once each (SUBSCRIPTION RULE, PUSH RULE)
- [push_batch](rpc/push_batch.sql) — (cloud) the push sender takes up to 100 waiting notifications, each with its text data and the devices of who handles that event, new ones before ones waiting for another try (PUSH RULE, 0403), and whether each was taken before (0404); selection materialized before update so Nested Loop never exceeds p_limit (0413)
- [push_done](rpc/push_done.sql) — (cloud) the push sender marks a notification sent once, and forgets devices the push service says are gone (PUSH RULE)
- [push_later](rpc/push_later.sql) — (cloud) the push sender notes the devices that already have a notification while another device must be tried later; the row stays unsent and comes again with the others only (PUSH RULE point 5, 0402)
- [wake_push_sender](rpc/wake_push_sender.sql) — (cloud) every 10 seconds, asks the push sender to send when a notification waits (pg_net; address and key in the Vault)
- [wake_payment_sweep](rpc/wake_payment_sweep.sql) — (cloud) every minute, ends each online payment try with no page over a minute old (failed, 0345), then wakes the payment sweep when an online payment waits without an answer and is due (fn_online_payment_due, marking nothing, 0360; pg_net; address and key in the Vault, 0302)
- [fn_bill_guests](rpc/fn_bill_guests.sql) — (cloud) internal: the bills an app guest of a nickname joined, and the nicknames of the guests of some bills, in the order they joined (0309)
- [list_bill_guests](rpc/list_bill_guests.sql) — (cloud) Reservation history's who joined with the app, for view_reports: the bills of a nickname and the guests of at most 50 bills (0309)
- [list_bill_guests_server](rpc/list_bill_guests_server.sql) — (cloud) the same for a hybrid shop PC's tablets, asked by the PC with its own login after it checked the tablet's (0309)
- [fn_bill_online_amounts](rpc/fn_bill_online_amounts.sql) — (cloud) internal: what a seated customer can pay online on a bill: pending (anyone's payments on their way), left (Pay full), mine (Pay mine); start_online_payment charges with it and get_my_bill shows it (0339)
- [fn_online_payments_waiting](rpc/fn_online_payments_waiting.sql) — (cloud) internal: a business's online payments still on their way to a bill (pending and holding the bill, fn_online_payment_holds; on a hybrid business, paid and not taken yet), which a move waits for (0307)
- [fn_online_payment_step](rpc/fn_online_payment_step.sql) — (cloud) internal: the smallest amount a provider can charge (whole dinars for ZainCash, FastPay and Qi Card), the one rounding an online payment has (ONLINE PAYMENT GATEWAY RULE point 7, 0342)
- [fn_online_payment_holds](rpc/fn_online_payment_holds.sql) — (cloud) internal: whether a waiting online payment still holds its bill: 15 minutes once the provider gave its page, 1 minute before (ONLINE PAYMENT GATEWAY RULE point 7, 0317)
- [fn_online_payment_due](rpc/fn_online_payment_due.sql) — (cloud) internal: whether the payment sweep asks about a waiting online payment now: 1 minute to 24 hours old, never asked, or asked over 30 seconds ago in its first hour, over 9½ minutes ago after it (ONLINE PAYMENT GATEWAY RULE point 9, 0360)
- [expire_waiting_orders](rpc/expire_waiting_orders.sql) — (cloud) every minute: app orders staff have not answered within 30 minutes become 'expired' (WAITING ORDER TIMEOUT RULE)

## Trigger functions (`triggers/`)

Add one line per trigger function: `- [fn_name](triggers/fn_name.sql) — which table, when it fires, what it does`

- [fn_add_take_money_fill_base](triggers/fn_add_take_money_fill_base.sql) — Sets a new add_take_money row's rate (today's, fn_current_rate) and base amount; the app never sends them
- [fn_add_take_money_reverse](triggers/fn_add_take_money_reverse.sql) — A cancellation row of add_take_money copies currency, rate, staff, tip flag and payment method from the original and the amounts × −1 (REVERSAL RULE, 0444)
- [fn_block_on_lockdown](triggers/fn_block_on_lockdown.sql) — Backstop of the business lock on every synced table: every row written takes the business lock and is refused on a closed, locked or replaced business, even if a function forgot to call fn_block_on_lockdown(id_business) first
- [fn_business_create_invoice_counter](triggers/fn_business_create_invoice_counter.sql) — At sign-up, creates the business's invoice counter at 0, so the row always exists before the first invoice (BUSINESS REGISTRATION RULE 1b)
- [fn_business_create_owner_staff](triggers/fn_business_create_owner_staff.sql) — At sign-up, creates the owner's staff row: is_admin = true, no username yet (BUSINESS REGISTRATION RULE 1a)
- [fn_business_create_sync_state](triggers/fn_business_create_sync_state.sql) — At sign-up, creates the business's business_sync row (BUSINESS REGISTRATION RULE 1c)
- [fn_business_customer_block_delete](triggers/fn_business_customer_block_delete.sql) — Refuses every hard DELETE on business_customer (SOFT-DELETE RULE): bills, payments and reports point to these rows
- [fn_business_customer_debt](triggers/fn_business_customer_debt.sql) — Keeps business_customer.debt (DEBT RULE): + a 'debt' row, − a 'debt_payment' or 'debt_write_off' row; a cancellation row undoes its original by its opposite sign; a debt payment with change takes off only what stays (0258)
- [fn_business_lock_type](triggers/fn_business_lock_type.sql) — A business's type never changes (tables/business.sql, RULES): it picks the screens, words and address
- [fn_business_sync_server_guard](triggers/fn_business_sync_server_guard.sql) — on the cloud, the active local server changes only to the PC waiting for approval, or to none (SERVER APPROVAL RULE)
- [fn_business_summary_no_negative_balance](triggers/fn_business_summary_no_negative_balance.sql) — The drawer can never be lowered below 0: a refund, expense or supplier payment bigger than the cash in that currency's drawer is refused
- [fn_business_summary_no_negative_tips](triggers/fn_business_summary_no_negative_tips.sql) — Nobody can hand out more tip money than customers left (TIP RULE)
- [fn_business_summary_currency_off](triggers/fn_business_summary_currency_off.sql) — no money moves in a currency turned off: a cancel into it answers CURRENCY_INACTIVE (CURRENCY OFF RULE, 0269)
- [fn_business_summary_recompute](triggers/fn_business_summary_recompute.sql) — Adds one row's own change to the business's running totals (business_summary): drawer cash (cash rows only), tips, supplier debt, and customer debt on the base row
- [fn_currency_base_only_at_signup](triggers/fn_currency_base_only_at_signup.sql) — Only the first currency of a business, saved by register_business, may be the base
- [fn_currency_create_summaries](triggers/fn_currency_create_summaries.sql) — A new currency gets its drawer row (business_summary) and one zero row per existing supplier (business_supplier_summary), so no total is ever missing for it
- [fn_currency_guard_delete](triggers/fn_currency_guard_delete.sql) — A currency may be deleted only when it is not the base and all its totals are 0; then its all-zero summary rows go with it (ON DELETE CASCADE)
- [fn_currency_guard_deactivate](triggers/fn_currency_guard_deactivate.sql) — A currency stops being offered only while its drawer cash, tips and supplier debt are all 0 (CURRENCY_HAS_MONEY, CURRENCY OFF RULE)
- [fn_currency_lock_base](triggers/fn_currency_lock_base.sql) — BASE CURRENCY CHANGE RULE: the base row always stays the base (is_base never goes false)
- [fn_currency_lock_fields](triggers/fn_currency_lock_fields.sql) — A currency's code never changes once anything uses it (decimal places are gone since 0244, MONEY IS A NUMBER RULE)
- [fn_exchange_rate_history](triggers/fn_exchange_rate_history.sql) — Every rate set is appended to exchange_rate_history (the audit trail of rates)
- [fn_expenditure_fill_base](triggers/fn_expenditure_fill_base.sql) — Sets a new expenditure row's rate (today's, fn_current_rate) and base amount; the app never sends them
- [fn_expenditure_reverse](triggers/fn_expenditure_reverse.sql) — A cancellation row of expenditure copies currency, rate, staff and the rest from the original and the amounts × −1 (REVERSAL RULE)
- [fn_invoice_apply_stock](triggers/fn_invoice_apply_stock.sql) — Adds or takes off one row's value on its invoice (tables/invoice.sql, RULES): A a batch saved (+) or deleted (−); B a return to the supplier (−; a cancelled return adds back); C correct_batch changed a batch's quantity or total (returns redone as one rounding of the net units returned)
- [fn_invoice_assign_number](triggers/fn_invoice_assign_number.sql) — The one writer of invoice numbers (INVOICE NUMBER RULE): adds 1 to the business's counter in one statement and puts the number on the new invoice, overwriting anything sent
- [fn_invoice_lock_fields](triggers/fn_invoice_lock_fields.sql) — An invoice's supplier, currency, rate and number never change: the base totals and supplier balances were made with them and nothing recalculates them
- [fn_invoice_recompute_amount_paid](triggers/fn_invoice_recompute_amount_paid.sql) — An invoice's amount_paid = what its payments, refunds and write-offs settled in the invoice's own currency, and amount_paid_base = that at the invoice's own rate
- [fn_invoice_recompute_final_total](triggers/fn_invoice_recompute_final_total.sql) — An invoice's final_total = its total after its discount, and final_total_base = that at the invoice's own rate
- [fn_invoice_set_is_paid](triggers/fn_invoice_set_is_paid.sql) — The one writer of invoice.is_paid (PAID FLAG RULE): amount_paid >= final_total, both in the invoice's currency
- [fn_invoice_transaction_fill_base](triggers/fn_invoice_transaction_fill_base.sql) — Sets a supplier money row's rate (today's, fn_current_rate), its base amount, and how much of the invoice it settles in the invoice's currency (INVOICE SETTLEMENT RULE), with the rounding cap for a payment, write-off (0433) or refund (0436) in another currency and post-conversion overflow guards
- [fn_invoice_paid_above_total](triggers/fn_invoice_paid_above_total.sql) — guard: an invoice's total never goes down below what is paid on it (a batch deleted, goods returned, a correction, a discount); OVERPAY until the supplier's refund, only the nightly recount let through (INVOICE PAID ABOVE TOTAL RULE, 0254)
- [fn_invoice_supplier_removed](triggers/fn_invoice_supplier_removed.sql) — guard: a removed supplier gets no new invoice and their invoices never change again (SUPPLIER_REMOVED); only the nightly recount let through (REMOVED SUPPLIER RULE, 0259)
- [fn_invoice_transaction_overpay](triggers/fn_invoice_transaction_overpay.sql) — Two guards on supplier money, in the invoice's currency: a row that raises what is paid may not pay more than is left (except a payment before any goods arrived, PAYING A SUPPLIER IN ADVANCE); a row that lowers it may not take total paid below 0, and a refund or cancelled payment may not take net money paid (excluding write_off, 0436) below 0
- [fn_invoice_transaction_reverse](triggers/fn_invoice_transaction_reverse.sql) — A cancellation row of a supplier money row copies type, supplier, invoice, currency, rate, method and staff from the original, and every amount × −1 (REVERSAL RULE)
- [fn_mirror_guard](triggers/fn_mirror_guard.sql) — SYNC LOCK GUARD: the cloud copy of a hybrid business is read-only
- [fn_online_payment_account](triggers/fn_online_payment_account.sql) — (cloud) each online payment try keeps a copy of the account it is paid into (settings, Vault secret, test or live), made when it is saved and never changed, and is started and asked about with it (0370)
- [fn_online_payment_not_during_move](triggers/fn_online_payment_not_during_move.sql) — (cloud) guard: no new online payment try while the business moves between the cloud and its shop PC (PAYMENTS_PAUSED, 0307)
- [fn_payment_gateway_own_secret](triggers/fn_payment_gateway_own_secret.sql) — (cloud) guard: another payment account (settings, or test and live) gets its own Vault secret; the old one stays with the old account's tries (INVALID_VALUE, 0370)
- [fn_online_payment_ref_in_time](triggers/fn_online_payment_ref_in_time.sql) — (cloud) GUARD on customer_online_payment: the provider's id (its page) only while the try holds its bill, a minute without an id, and for a bill's try only while the bill's money still covers it, under the bill's lock (PAYMENT_TRY_FAILED, point 7, 0317, 0361)
- [fn_order_status_update_cache](triggers/fn_order_status_update_cache.sql) — customer_order_tracking.status is the latest order_status step; this is its one writer
- [fn_order_status_validate_transition](triggers/fn_order_status_validate_transition.sql) — Only the next valid step of a delivery or takeaway order is accepted (CUSTOMER ORDER TRACKING STATUS RULES): preparing first, then done, then shipping → delivered (delivery) or picked_up (takeaway); cancelled only from preparing or done
- [fn_product_apply_item_left](triggers/fn_product_apply_item_left.sql) — Keeps product.item_left = the sum of its batches' item_left by adding each batch's change, so it costs the same with 3 batches or 3,000 and a product with no batch stays 0; refuses stock going back on a removed product (PRODUCT_REMOVED, 0346)
- [fn_product_finish_apply_movement](triggers/fn_product_finish_apply_movement.sql) — Keeps a batch's item_left = quantity − its movements after every movement, and refuses one that would leave the batch below zero, whichever function made it
- [fn_product_finish_block_delete](triggers/fn_product_finish_block_delete.sql) — A batch may be deleted only while nothing has moved from it (a typing mistake)
- [fn_product_finish_expiry_range](triggers/fn_product_finish_expiry_range.sql) — guard on product_finish (BEFORE INSERT / BEFORE UPDATE OF expiry_date, skipping sync pushes): expiry_date when set must be in 2000–2199 (EXPIRY_INVALID, 0446)
- [fn_product_finish_init_item_left](triggers/fn_product_finish_init_item_left.sql) — A new batch starts with all its units left; when correct_batch changes the quantity, what is left becomes the new quantity minus what already left the batch
- [fn_product_finish_lock_fields](triggers/fn_product_finish_lock_fields.sql) — A saved batch's product and invoice never change; its quantity and cost change only inside correct_batch (app.correct_batch = 'on' for that transaction), whose triggers recompute what is left, the cost in base and the invoice
- [fn_product_finish_movement_reverse](triggers/fn_product_finish_movement_reverse.sql) — A reversal gets its batch, type and quantity (× −1) from the original; a sale is reversed only by cancelling its line
- [fn_product_finish_set_cost_base](triggers/fn_product_finish_set_cost_base.sql) — derives a batch's cost of one unit, in its own and the base currency, from its total (BATCH TOTAL RULE): a batch at its invoice's saved rate, one with no invoice (made here before 0371) already base
- [fn_product_img_cap](triggers/fn_product_img_cap.sql) — At most 3 photos per product
- [fn_product_lock_fields](triggers/fn_product_lock_fields.sql) — A product's unit and prepared / finished flag never change once it has a batch, a prep cost or a sale: every quantity is in its unit, and the flag decides whether a sale takes stock
- [fn_product_price_history](triggers/fn_product_price_history.sql) — Every price set is appended to product_price_history
- [fn_reservation_discharge_joins](triggers/fn_reservation_discharge_joins.sql) — (cloud) a bill saved closed cleans its joins, wishes and waiting orders
- [fn_reservation_end_booking](triggers/fn_reservation_end_booking.sql) — a booking's deposit bill closing ends a pending booking: cancelled before its time, no-show after (BOOKING ENDS WITH ITS BILL RULE)
- [fn_reservation_transaction_debt_join](triggers/fn_reservation_transaction_debt_join.sql) — (cloud) a debt on an app customer only from the request they confirmed, for this bill and amount (DEBT CONFIRMED FIRST RULE)
- [fn_reservation_transaction_debt_join_local](triggers/fn_reservation_transaction_debt_join_local.sql) — (local) the same on the shop PC, against the requests the cloud gave for this save (app.bill_debts)
- [fn_reservation_transaction_change_cash](triggers/fn_reservation_transaction_change_cash.sql) — a new change row only for a cash payment, and worth less than it at the owner's rates (CHANGE GIVEN BACK RULE, 0096, 0230); a debt payment's change is a debt_payment row of its customer and bill (0258)
- [fn_reservation_transaction_debt_confirmation](triggers/fn_reservation_transaction_debt_confirmation.sql) — (cloud) every debt on an app customer asks them to confirm or deny it, sync pushes included (DEBT CONFIRMATION RULE)
- [fn_reservation_order_pending_push](triggers/fn_reservation_order_pending_push.sql) — (cloud) a new online order queues "new online order" for staff, once per checkout (PUSH RULE)
- [fn_push_keep_ten_devices](triggers/fn_push_keep_ten_devices.sql) — (cloud) a customer or staff member keeps at most 10 devices for notifications; one more takes the oldest one's place (PUSH RULE point 9, 0394)
- [fn_order_status_push](triggers/fn_order_status_push.sql) — (cloud) an order done or cancelled queues its notifications, sync pushes included, none when synced over 30 minutes late (PUSH RULE)
- [fn_debt_confirmation_push](triggers/fn_debt_confirmation_push.sql) — (cloud) a debt question queues the customer's notification; a denial queues the owner's and debt staff's (PUSH RULE)
- [fn_debt_request_guard](triggers/fn_debt_request_guard.sql) — (cloud) a debt request starts waiting on a seat at an open bill, only moves forward, and what was asked never changes (DEBT CONFIRMED FIRST RULE)
- [fn_debt_request_push](triggers/fn_debt_request_push.sql) — (cloud) a new debt request queues the customer's "confirm or deny" notification (PUSH RULE)
- [fn_reservation_order_cancel_ticket](triggers/fn_reservation_order_cancel_ticket.sql) — a dish cancelled after its ticket printed waits for a "cancelled" ticket, when its printers have the switch on (CANCEL TICKET RULE)
- [fn_reservation_order_guard](triggers/fn_reservation_order_guard.sql) — no new line on a closed bill (except the kept part of a return), a ready line stays ready there, a new line needs an active product (DATABASE IS THE GATE RULE)
- [fn_reservation_transaction_debt_customer_active](triggers/fn_reservation_transaction_debt_customer_active.sql) — a new debt only on an active customer (DATABASE IS THE GATE RULE)
- [fn_product_finish_not_prepared](triggers/fn_product_finish_not_prepared.sql) — no stock for a dish cooked to order (DATABASE IS THE GATE RULE), and no new batch without an invoice (BATCH_NEEDS_INVOICE, STOCK FROM AN INVOICE RULE, 0371)
- [fn_booking_guard](triggers/fn_booking_guard.sql) — only a pending booking changes; no cancel while its deposit bill is open (DATABASE IS THE GATE RULE)
- [fn_menu_guard](triggers/fn_menu_guard.sql) — a section has a name and is removed only when it holds no active product (NAME FILLED RULE, SECTION EMPTY RULE)
- [fn_product_menu_guard](triggers/fn_product_menu_guard.sql) — a product has a name and is never put in a removed section (NAME FILLED RULE, SECTION EMPTY RULE)
- [fn_product_removed_has_no_stock](triggers/fn_product_removed_has_no_stock.sql) — guard: a product is removed only with nothing left in stock (PRODUCT_HAS_STOCK; REMOVED PRODUCT RULE, 0346); nor while it is on an open bill (PRODUCT_ON_OPEN_BILL, 0352)
- [fn_reservation_place_available](triggers/fn_reservation_place_available.sql) — an open bill only on an available place (DATABASE IS THE GATE RULE)
- [fn_reservation_clear_bill_request](triggers/fn_reservation_clear_bill_request.sql) — "Wants bill" ends by itself once the bill is paid in full or closed
- [fn_reservation_print_wait](triggers/fn_reservation_print_wait.sql) — the bill waits for the bills printer when asked for, the receipt when it closes; not on the cloud copy of a hybrid business (BILL PRINT RULE)
- [fn_place_guard_open_bill](triggers/fn_place_guard_open_bill.sql) — a place with an open bill is not closed or removed (DATABASE IS THE GATE RULE)
- [fn_reservation_order_pending_available](triggers/fn_reservation_order_pending_available.sql) — (cloud) a new app order only for an open business and a product the menu shows (0085), never a dish without a kitchen cost (0306)
- [fn_reservation_order_pending_limit](triggers/fn_reservation_order_pending_limit.sql) — (cloud) one customer has at most 3 takeaway and delivery orders waiting at a business and sends it at most 10 in 30 minutes, an order sent again included (ORDER FLOOD RULE, 0395)
- [fn_reservation_order_pending_guard](triggers/fn_reservation_order_pending_guard.sql) — (cloud) an app order's final status never changes; an order sent again counts as sent now (0245); a gifter is never replaced (DATABASE IS THE GATE RULE)
- [fn_reservation_order_pending_price](triggers/fn_reservation_order_pending_price.sql) — (cloud) keeps on each app order line the price its payer was shown: when ordered, or when a wish is gifted (SHOWN PRICE RULE)
- [fn_answer_final](triggers/fn_answer_final.sql) — (cloud) a chat answer and a debt answer are final (DATABASE IS THE GATE RULE)
- [fn_raise_immutable](triggers/fn_raise_immutable.sql) — Refuses every UPDATE and DELETE on the nine append-only tables, and on the cloud admin_action (0378)
- [fn_quantity_whole_piece](triggers/fn_quantity_whole_piece.sql) — guard: a piece product's quantity is a whole number on a batch, a movement and a bill line (QUANTITY_WHOLE; UNIT RULE, 0366), and on a pending online line on the cloud (0367); kilo and litre keep fractions
- [fn_business_subscription_reversal_only](triggers/fn_business_subscription_reversal_only.sql) — (cloud) the subscription receipts: no delete, and the only change is marking a paid month reversed once (SUBSCRIPTION RULE point 8)
- [fn_require_subscription_row](triggers/fn_require_subscription_row.sql) — on the cloud, a new bill, booking, supplier, invoice, product, app order, join or chat request only for a business with paid time left (SUBSCRIPTION RULE)
- [fn_business_subscription_period](triggers/fn_business_subscription_period.sql) — (cloud) sets each new month's dates: from the end of the paid time while some is left, else from now; one calendar month
- [fn_business_subscription_apply](triggers/fn_business_subscription_apply.sql) — (cloud) copies a new month's end into business.subscribed_until
- [fn_business_subscribed_until_guard](triggers/fn_business_subscribed_until_guard.sql) — (cloud) business.subscribed_until always equals the end of the latest month (SUBSCRIPTION_LOCKED)
- [fn_reservation_apply_line](triggers/fn_reservation_apply_line.sql) — Adds a new line to its bill's total, profit, final_total and final_profit (enforcing the 10^15 limit on cumulative totals/profits, 0433), takes a cancelled line off again by exactly the same rounded amount, and fixes only the profit when correct_batch changes an active line's cost
- [fn_reservation_block_delete](triggers/fn_reservation_block_delete.sql) — Refuses every hard DELETE on reservation (SOFT-DELETE RULE): bills, payments and reports point to these rows
- [fn_reservation_block_orphan_children](triggers/fn_reservation_block_orphan_children.sql) — Second guard against deleting a bill (kept separate, so disabling one trigger does not disable both): refuses when any line or money row points to it
- [fn_reservation_check_balance](triggers/fn_reservation_check_balance.sql) — CLOSED BILL BALANCE RULE, checked once at the end of the transaction (a correction passes through unbalanced moments): a closed bill's paid equals its final_total, and no bill ends an action with paid below 0
- [fn_reservation_order_block_delete](triggers/fn_reservation_order_block_delete.sql) — Refuses every hard DELETE on reservation_order (SOFT-DELETE RULE): bills, payments and reports point to these rows
- [fn_reservation_order_block_undelete](triggers/fn_reservation_order_block_undelete.sql) — A cancelled line never changes again: not un-cancelled, and "put back" never turns into "wasted" afterwards (no stock would move)
- [fn_reservation_order_lock_fields](triggers/fn_reservation_order_lock_fields.sql) — A saved line's bill, product, quantity, prices and batch never change: totals and stock were made when it was added
- [fn_reservation_discount_guard](triggers/fn_reservation_discount_guard.sql) — a closed bill's discount changes only through refund_bill or return_items (CLOSED BILL RULE)
- [fn_reservation_order_soft_delete](triggers/fn_reservation_order_soft_delete.sql) — Cancelling a line (is_deleted false → true): locks the bill, refuses a line of a closed bill unless return_items runs (CLOSED BILL RULE), refuses a split child cancelled on its own, cancels a parent's children first, reverses the line's sold movements so the stock goes back, and for a wasted line records the same quantity as damaged on the same batch (WASTED LINE RULE)
- [fn_reservation_recompute_discount](triggers/fn_reservation_recompute_discount.sql) — When a bill's discount is added, changed or removed, recomputes final_total and final_profit from the stored total and cost
- [fn_reservation_recompute_paid](triggers/fn_reservation_recompute_paid.sql) — Keeps reservation.paid = the bill's 'payment', 'refund', 'write_off' and 'debt' rows (base currency, cancellations included)
- [fn_reservation_set_is_paid](triggers/fn_reservation_set_is_paid.sql) — The one writer of reservation.is_paid (PAID FLAG RULE): final_total − paid <= 0
- [fn_reservation_transaction_fill_base](triggers/fn_reservation_transaction_fill_base.sql) — Sets a bill money row's rate (today's, fn_current_rate) and base amount, refusing a tiny non-zero foreign amount that rounds to 0 in base (INVALID_VALUE, 0421) and checking the 10^15 limit after conversion (0433), with the rounding caps for the payment that settles a bill and the debt payment that settles a bill's debt (each plus the change given back with it, only when the raw balance/debt is > 0: 0436); a same-currency correction keeps its row's rate (0271), unless the correction asks for today's (0274); money handed back in another currency (refund or negative overpayment, 0424) counts exactly what goes back (0276) (0277: CHANGE CURRENCY RULE) (0278: debt change, CHANGE CURRENCY RULE)
- [fn_reservation_transaction_refund_cap](triggers/fn_reservation_transaction_refund_cap.sql) — guard (deferred): a bill never ends with more money refunded than came in (payments, refunds, debts paid back), including after cancelling or lowering a payment or debt payment, and overpayment refunds never exceed overpayments recorded on the bill (SUM(overpayment) >= 0, 0424), REFUND_MORE_THAN_PAID (0253, 0414; 0437: allows same-amount foreign refund copies revalued at today's rate when net money was >= 0 before the rate jump)
- [fn_reservation_transaction_overpay_debt](triggers/fn_reservation_transaction_overpay_debt.sql) — A debt payment or a forgiven debt can never be more than is still owed on its bill (BILL DEBT RULE); a debt that goes down never leaves less owed on its bill than was paid on it (PAID DEBT STAYS, 0140); a debt payment with change may be worth the debt plus that change only when open debt is > 0 (0258, 0436)
- [fn_reservation_transaction_reverse](triggers/fn_reservation_transaction_reverse.sql) — A cancellation row of a bill money row copies everything from the original (type, bill, customer, currency, rate, method, change link, staff) and both amounts × −1 (REVERSAL RULE)
- [fn_staff_admin_insert](triggers/fn_staff_admin_insert.sql) — An owner row (is_admin = true) can only be the first staff row of a business, the one registration creates (OWNER ROW RULE)
- [fn_staff_admin_update](triggers/fn_staff_admin_update.sql) — is_admin never changes, and the owner's row is never suspended or removed (OWNER ROW RULE)
- [fn_supplier_create_business_supplier_summary](triggers/fn_supplier_create_business_supplier_summary.sql) — A new supplier gets one zero summary row per currency of the business
- [fn_supplier_removed_owes_nothing](triggers/fn_supplier_removed_owes_nothing.sql) — guard: a supplier is removed only with no money open with them (SUPPLIER_OWED, SUPPLIER_OWES_US; REMOVED SUPPLIER RULE, 0259)
- [fn_supplier_removed_frozen](triggers/fn_supplier_removed_frozen.sql) — guard: a removed supplier's own row never changes again (SUPPLIER_REMOVED; REMOVED SUPPLIER RULE, 0351)
- [fn_removed_supplier_stock_frozen](triggers/fn_removed_supplier_stock_frozen.sql) — guard: a batch, a return or a discount on a removed supplier's invoice never changes, also when no money moves (SUPPLIER_REMOVED; REMOVED SUPPLIER RULE, 0348)
- [fn_supplier_summary_recompute](triggers/fn_supplier_summary_recompute.sql) — Keeps what is owed to a supplier in one currency (business_supplier_summary) equal to the sum of its invoices' final_total − amount_paid, and the same at each invoice's own rate
- [fn_business_location_near_city](triggers/fn_business_location_near_city.sql) — (cloud) a business's map point is at most 50 km from the city it chose (LOCATION_TOO_FAR, BUSINESS DIRECTORY RULE)
- [fn_sync_enqueue](triggers/fn_sync_enqueue.sql) — Hybrid mode: every change to a synced table on the local server adds a new sync_queue row with the full row, in the same transaction, so it reaches the cloud in commit order (SYNC RULES, NO COALESCING RULE); its NOTIFY wakes the sync worker and the shop PC's live updates with the business, table and change, never the row (0156)

## Migrations (`migrations/`)

Numbered update steps, run in order, never edited once run. Each starts with a comment: what it
changes, why, which `sql/` files it matches, and where it runs (`RUNS ON: both | cloud | local`).

Add one line per migration: `- [0001_what_changed](migrations/0001_what_changed.sql) — what it changes`

- [0001_roles_privileges_auth](migrations/0001_roles_privileges_auth.sql) — both: roles (the migration login is a member of the two function-owner roles), no rights for logins by default, pgcrypto, auth.uid()/auth.jwt() on the local server, schema_migration
- [0002_enum_types](migrations/0002_enum_types.sql) — both: every enum type
- [0003_shared_unsynced_tables](migrations/0003_shared_unsynced_tables.sql) — both: business_type and access_list (seeded), business, business_sync, system_error_log, daily_job_run, request_key
- [0004_synced_tables](migrations/0004_synced_tables.sql) — both: the 36 synced tables, RLS on, SELECT for logins (staff without password_hash), DELETE only on the may-be-hard-deleted tables
- [0005_cloud_only_tables](migrations/0005_cloud_only_tables.sql) — cloud: customers, contacts, locations, joins, waiting app orders, chat, blocks, push subscriptions
- [0006_local_only_tables](migrations/0006_local_only_tables.sql) — local: sync_queue
- [0007_helper_functions](migrations/0007_helper_functions.sql) — both: the internal helpers every function and trigger uses
- [0008_triggers](migrations/0008_triggers.sql) — both: every trigger function and its triggers (guards and caches)
- [0009_local_sync_enqueue](migrations/0009_local_sync_enqueue.sql) — local: the sync queue trigger on every synced table
- [0010_cloud_first_invoice_discount_delete](migrations/0010_cloud_first_invoice_discount_delete.sql) — both: every business starts in cloud mode; an invoice's discount may be removed
- [0011_base_currency_change_rule](migrations/0011_base_currency_change_rule.sql) — both: the base currency's code and decimals can be corrected until a money row uses it
- [0012_bill_functions](migrations/0012_bill_functions.sql) — both: open bill, add / cancel a line, discounts, payments, close, cancel a payment, debt payment
- [0013_staff_read_policies](migrations/0013_staff_read_policies.sql) — both: staff read only their own business, while active; no write policies
- [0014_trigger_functions_security_definer](migrations/0014_trigger_functions_security_definer.sql) — both: every trigger function runs with its owner's rights
- [0015_trigger_functions_security_definer_local](migrations/0015_trigger_functions_security_definer_local.sql) — local: the same for the sync queue trigger
- [0016_stock_and_supplier_functions](migrations/0016_stock_and_supplier_functions.sql) — both: invoices, supplier payments, batches, stock out and its undo
- [0017_settings_functions](migrations/0017_settings_functions.sql) — both: products, prices, menus, printers, places, suppliers, currencies, rates, customers, staff, permissions, photos
- [0018_extensions_execute](migrations/0018_extensions_execute.sql) — both: the function owner may use pgcrypto (password hashes); only pgcrypto's functions since the owner's exception of 2026-12-20
- [0019_money_booking_order_correction_functions](migrations/0019_money_booking_order_correction_functions.sql) — both: expenses, cash, bookings, order steps, kitchen, MONEY BACK and the corrections
- [0020_mirror_guard_and_approval](migrations/0020_mirror_guard_and_approval.sql) — both: the SYNC LOCK GUARD on every synced table, approve_online_order, the local server program's role
- [0021_cloud_functions](migrations/0021_cloud_functions.sql) — cloud: sign-up, token hook, customer account, joins, checkout, gift wishes, chat, account deletion, customer reads, cloud approval, local server steps, push
- [0022_cloud_read_policies](migrations/0022_cloud_read_policies.sql) — cloud: customers read only their own rows; staff and the local server read what they must
- [0023_erase_delivery_data](migrations/0023_erase_delivery_data.sql) — both: erase a deleted customer's finished delivery records
- [0024_nightly_jobs](migrations/0024_nightly_jobs.sql) — both: the full recount, monthly snapshots, cleanup, and the hourly procedure
- [0025_sync_functions](migrations/0025_sync_functions.sql) — cloud: apply_sync_batch, error-log push, pairing, mode-switch steps
- [0026_sync_checksum](migrations/0026_sync_checksum.sql) — both: fn_sync_checksum
- [0027_mark_lines_printed](migrations/0027_mark_lines_printed.sql) — both: mark lines printed
- [0028_mark_lines_printed_cloud](migrations/0028_mark_lines_printed_cloud.sql) — cloud: the printer server's way in cloud mode
- [0029_cleanup_sync_queue](migrations/0029_cleanup_sync_queue.sql) — local: the sync queue cleanup
- [0030_cloud_hourly_jobs_and_photo_storage](migrations/0030_cloud_hourly_jobs_and_photo_storage.sql) — cloud: hourly erase job, photo bucket policies
- [0031_mirror_guard_when_origin_unset](migrations/0031_mirror_guard_when_origin_unset.sql) — both: the SYNC LOCK GUARD also fires when app.origin is empty (hosted Supabase)
- [0032_remove_supabase_rls_auto_enable](migrations/0032_remove_supabase_rls_auto_enable.sql) — cloud: removes Supabase's own ensure_rls event trigger and rls_auto_enable (not part of sql/)
- [0033_sync_push_skips_triggers](migrations/0033_sync_push_skips_triggers.sql) — both: every group-1 trigger (but the append-only guards and the bill-closed cleanup) skips during a sync push
- [0034_apply_sync_batch_uses_sync_push_flag](migrations/0034_apply_sync_batch_uses_sync_push_flag.sql) — cloud: apply_sync_batch turns app.sync_push on instead of session_replication_role
- [0035_staff_never_use_supabase_auth](migrations/0035_staff_never_use_supabase_auth.sql) — cloud: the login hook gives staff claims to the owner's email only; staff log in through the server
- [0036_chat_only_at_restaurants](migrations/0036_chat_only_at_restaurants.sql) — cloud: the people list, chat and blocks refuse a business that is not a restaurant
- [0037_realtime_publication](migrations/0037_realtime_publication.sql) — cloud: the live tables join the supabase_realtime publication (REALTIME RULE)
- [0038_finance_read_needs_permission](migrations/0038_finance_read_needs_permission.sql) — both: the money tables need a money permission to read (FINANCE READ RULE)
- [0039_numbers_must_be_real](migrations/0039_numbers_must_be_real.sql) — both: no NaN or ±Infinity in any number column, refused first by every function that takes one
- [0040_cloud_numbers_must_be_real](migrations/0040_cloud_numbers_must_be_real.sql) — cloud: the same for app orders (reservation_order_pending, checkout_order)
- [0041_photos_need_manage_menu](migrations/0041_photos_need_manage_menu.sql) — cloud: the photo bucket is created; only the owner or manage_menu staff write photos
- [0042_deleted_customer_does_nothing](migrations/0042_deleted_customer_does_nothing.sql) — both: a deleted customer account is refused by every customer function
- [0043_hybrid_started_after_freeze](migrations/0043_hybrid_started_after_freeze.sql) — cloud: "hybrid started" only after the cloud was frozen
- [0044_deleted_wisher_gift_expires](migrations/0044_deleted_wisher_gift_expires.sql) — cloud: deleting an account also expires its gifted, not yet approved wishes
- [0045_waiting_orders_expire](migrations/0045_waiting_orders_expire.sql) — cloud: app orders nobody answers expire after 30 minutes; the cloud jobs are scheduled with pg_cron
- [0046_line_done_needs_open_bill](migrations/0046_line_done_needs_open_bill.sql) — both: set_line_done refuses a closed bill (BILL_CLOSED)
- [0047_owner_actions_recorded_fields](migrations/0047_owner_actions_recorded_fields.sql) — both: business_sync.server_approved_at and switch_requested_at
- [0048_owner_actions_recorded](migrations/0048_owner_actions_recorded.sql) — cloud: pairing a server, mode-switch requests, going back to cloud and closing the business leave a record
- [0049_old_owner_email_logged_out](migrations/0049_old_owner_email_logged_out.sql) — both: an owner login with an email that is no longer the business's is refused and reads nothing (cloud)
- [0050_owner_email_change](migrations/0050_owner_email_change.sql) — cloud: business_email_change, request_email_change, confirm_email_change; the hourly job expires old requests
- [0051_booking_read_needs_permission](migrations/0051_booking_read_needs_permission.sql) — both: staff read bookings only with take_orders (BOOKING READ RULE)
- [0052_delivery_read_needs_permission](migrations/0052_delivery_read_needs_permission.sql) — both: staff read delivery orders only with online_orders (DELIVERY READ RULE)
- [0053_waiting_order_read_needs_permission](migrations/0053_waiting_order_read_needs_permission.sql) — cloud: staff read waiting app orders only with online_orders (DELIVERY READ RULE)
- [0054_customer_name_hidden_from_staff](migrations/0054_customer_name_hidden_from_staff.sql) — cloud: no login reads customers' names or emails from the table; get_my_profile for the customer's own
- [0055_debt_customer_read_needs_permission](migrations/0055_debt_customer_read_needs_permission.sql) — both: staff read the customer list only with take_payment, manage_customers or corrections (DEBT CUSTOMER READ RULE)
- [0056_booking_overlap_refused](migrations/0056_booking_overlap_refused.sql) — both: a booking overlapping another of the same place is refused (BOOKING OVERLAP RULE)
- [0057_look_alike_names_refused](migrations/0057_look_alike_names_refused.sql) — both: usernames and supplier emails that differ only by capitals are refused (LOOK-ALIKE NAME RULE)
- [0058_closed_business_read_by_nobody](migrations/0058_closed_business_read_by_nobody.sql) — both: staff and owner logins read nothing of a closed business
- [0059_closed_business_server_read_by_nobody](migrations/0059_closed_business_server_read_by_nobody.sql) — cloud: a closed business's local server reads nothing
- [0060_function_owners_read_the_login](migrations/0060_function_owners_read_the_login.sql) — cloud: the function-owner roles may read the login (auth.jwt, auth.uid) on Supabase
- [0061_staff_login_try_limit](migrations/0061_staff_login_try_limit.sql) — both: fasolya_login, login_attempt, check_staff_password (LOGIN TRY LIMIT RULE); strong passwords only (STAFF PASSWORD RULE)
- [0062_owner_actions_need_email_login](migrations/0062_owner_actions_need_email_login.sql) — cloud: closing, pairing a server and switching modes need the owner's email login with the password just typed (OWNER REAUTH RULE)
- [0063_password_change_logs_out](migrations/0063_password_change_logs_out.sql) — both: staff.login_valid_from; a new password, username, suspension or removal logs out old POS tokens; POS tokens last 12 hours at most (STAFF TOKEN RULE)
- [0064_auth_role_reads_no_hashes](migrations/0064_auth_role_reads_no_hashes.sql) — cloud: Supabase's login role no longer reads business or staff (password hashes); it only runs the token hook (PASSWORD HASH RULE)
- [0065_photo_size_and_type_limit](migrations/0065_photo_size_and_type_limit.sql) — cloud: the photo bucket accepts only WebP images of at most 1 MB (PHOTO PATH RULE)
- [0066_debt_confirmation](migrations/0066_debt_confirmation.sql) — cloud: debt_confirmation, its trigger, answer_debt and list_my_debts; the customer confirms or denies every debt on their account (DEBT CONFIRMATION RULE)
- [0067_overlap_and_email_rules_in_tables](migrations/0067_overlap_and_email_rules_in_tables.sql) — both: the booking table refuses overlapping bookings and the supplier table look-alike emails itself (DATABASE IS THE GATE RULE)
- [0068_rules_held_by_the_tables](migrations/0068_rules_held_by_the_tables.sql) — both: ten rules the functions checked are held by the tables too (closed bills, removed customers, debts, notes, prepared dishes, change, bookings, places, lowercase names) (DATABASE IS THE GATE RULE)
- [0069_cloud_rules_held_by_the_tables](migrations/0069_cloud_rules_held_by_the_tables.sql) — cloud: app orders, chat and debt answers are final in the tables; sign-up saves the email in lowercase (DATABASE IS THE GATE RULE)
- [0070_sync_position_fields](migrations/0070_sync_position_fields.sql) — both: business_sync keeps the cloud's last applied queue row and the local last deleted one (SYNC POSITION RULE)
- [0071_cloud_sync_position](migrations/0071_cloud_sync_position.sql) — cloud: apply_sync_batch saves its position with the rows; get_sync_position; pairing and the freeze for hybrid start it again
- [0072_local_requeue_after_cloud_restore](migrations/0072_local_requeue_after_cloud_restore.sql) — local: requeue_after_cloud_restore; cleanup_sync_queue keeps the highest deleted id
- [0073_price_shown_on_app_orders](migrations/0073_price_shown_on_app_orders.sql) — cloud: app order lines keep the price their payer was shown (trigger), and cloud approval passes it (SHOWN PRICE RULE)
- [0074_approval_checks_price_shown](migrations/0074_approval_checks_price_shown.sql) — both: approval refuses an app order whose price changed after it was placed (PRICE_CHANGED)
- [0075_one_owner_per_business](migrations/0075_one_owner_per_business.sql) — both: one owner row per business, held by the staff table (OWNER ROW RULE)
- [0076_place_number_taken](migrations/0076_place_number_taken.sql) — both: create_place and update_place refuse a second place with the same number and label (PLACE NUMBER RULE, step 1; step 2 is 0084)
- [0077_rls_reads_login_once](migrations/0077_rls_reads_login_once.sql) — cloud: 13 read policies read the login once per query, not once per row (RLS SPEED RULE)
- [0078_pending_status_only_hybrid](migrations/0078_pending_status_only_hybrid.sql) — cloud: set_pending_order_status refuses a business that is not hybrid (SYNC_NOT_HYBRID); the switch to cloud approves waiting orders already on a bill
- [0079_owner_login_is_also_a_customer](migrations/0079_owner_login_is_also_a_customer.sql) — both: an owner's email login is also a customer (ONE LOGIN TWO APPS RULE)
- [0080_push_and_deletion_know_the_app](migrations/0080_push_and_deletion_know_the_app.sql) — cloud: push on/off takes the app; deleting the customer account keeps a login that owns a business
- [0081_customer_login_check_in_one_place](migrations/0081_customer_login_check_in_one_place.sql) — both: the customer login check moves into fn_customer_uid
- [0082_deleted_customer_opens_new_account](migrations/0082_deleted_customer_opens_new_account.sql) — cloud: a deleted customer account opens again empty; its old history never shows
- [0083_input_size_limits](migrations/0083_input_size_limits.sql) — cloud: an app order's note at most 500 characters, a push subscription's fields limited (INPUT SIZE RULE)
- [0084_place_number_unique](migrations/0084_place_number_unique.sql) — both: the place table refuses a second place in use with the same number and label (PLACE NUMBER RULE, step 2); duplicates renamed first
- [0085_order_only_what_the_menu_shows](migrations/0085_order_only_what_the_menu_shows.sql) — cloud: an app order only for an open business and a product the menu shows; get_menu refuses a closed business
- [0086_return_shrinks_fixed_discount](migrations/0086_return_shrinks_fixed_discount.sql) — both: return_items shrinks a fixed discount by the same share as the bill, so a return pays back what was paid, not the menu price (RETURN DISCOUNT RULE)
- [0087_batch_saved_at_supplier_total](migrations/0087_batch_saved_at_supplier_total.sql) — both: a batch is saved at what the supplier charged for it (total_cost), so the invoice matches the paper; the cost of one is derived; receive_stock and correct_batch take p_total_cost (BATCH TOTAL RULE)
- [0088_cash_back_only_cash_paid](migrations/0088_cash_back_only_cash_paid.sql) — both: close_bill gives the extra back in cash only up to the cash paid on the bill; card money goes back to the card (CASH BACK RULE)
- [0089_closed_bill_never_changes](migrations/0089_closed_bill_never_changes.sql) — both: a closed bill's lines and discount change only through return_items and refund_bill, also when the total would not move (CLOSED BILL RULE)
- [0090_return_share_of_the_net](migrations/0090_return_share_of_the_net.sql) — both: a supplier return comes off the invoice as the change in one rounding of the net units returned, so returns in parts add up to the paper total (BATCH TOTAL RULE)
- [0091_undo_waste_and_lock_the_product](migrations/0091_undo_waste_and_lock_the_product.sql) — both: a wasted or broken line's damage can be undone (the line stays cancelled); every stock change locks the product before its batches so two sales cannot abort each other
- [0092_open_bill_return_gives_no_money](migrations/0092_open_bill_return_gives_no_money.sql) — both: return_items gives money back only when the bill is already closed; on an open bill reservation.paid stays and close_bill settles it (OPEN BILL RULE)
- [0093_owner_reauth_accepts_email_code](migrations/0093_owner_reauth_accepts_email_code.sql) — cloud: the owner's dangerous actions accept a fresh email login made with the password or with an email code (OWNER REAUTH RULE)
- [0094_waiting_server_fields](migrations/0094_waiting_server_fields.sql) — both: business_sync holds the one PC waiting for approval, who asked and when; the cloud's active server changes only to it (SERVER APPROVAL RULE)
- [0095_waiting_server_approval](migrations/0095_waiting_server_approval.sql) — cloud: request_local_server, reject_local_server; approve_local_server approves only the waiting PC (SERVER APPROVAL RULE)
- [0096_change_only_for_cash](migrations/0096_change_only_for_cash.sql) — both: change is given back only for a cash payment, in the function and in the table (CHANGE GIVEN BACK RULE, CHANGE_NEEDS_CASH)
- [0097_log_read_own_or_reports](migrations/0097_log_read_own_or_reports.sql) — both: the change history is read in full by the owner and view_reports, by other staff only for their own actions (LOG READ RULE)
- [0098_leaving_expires_waiting_orders](migrations/0098_leaving_expires_waiting_orders.sql) — cloud: a customer who leaves a table (or joins another) has their app orders still waiting on it expired (LEAVING RULE)
- [0099_line_note_size_limit](migrations/0099_line_note_size_limit.sql) — both: place_order_line refuses a line note above 500 characters (INPUT SIZE RULE, step 1)
- [0100_line_note_size_check](migrations/0100_line_note_size_check.sql) — both: the order line table refuses a note above 500 characters, longer saved notes cut first (INPUT SIZE RULE, step 2)
- [0101_erase_only_closed_bill_orders](migrations/0101_erase_only_closed_bill_orders.sql) — both: a deleted customer's delivery record is erased only once its bill is closed (CUSTOMER ACCOUNT DELETION RULE)
- [0102_delete_account_waits_for_closed_bill](migrations/0102_delete_account_waits_for_closed_bill.sql) — cloud: account deletion waits until every order's bill is closed; the erase lists use the same meaning (CUSTOMER ACCOUNT DELETION RULE)
- [0103_gifter_leaving_reopens_gift](migrations/0103_gifter_leaving_reopens_gift.sql) — cloud: a gifter who leaves a table gives back the gifts staff have not approved yet (GIFT WISH RULE, LEAVING RULE)
- [0104_costs_read_needs_permission](migrations/0104_costs_read_needs_permission.sql) — both: logins no longer read cost and profit columns from batches, order lines and bills, product_prep needs view_reports or manage_menu; read_costs for the owner and those permissions (COST READ RULE)
- [0105_one_place_at_a_time](migrations/0105_one_place_at_a_time.sql) — cloud: a customer has one open join anywhere: join_reservation locks the customer first, and the join table refuses a second one; extra open joins ended first (ONE PLACE RULE)
- [0106_open_bill_request_key](migrations/0106_open_bill_request_key.sql) — both: open_bill takes the tap's request key, so "Try again" on a takeaway bill returns the first bill (REQUEST KEY RULE)
- [0107_send_order](migrations/0107_send_order.sql) — both: send_order puts every item of the waiter's "Send" on the bill in one transaction; place_order_line (one item per call) dropped (SEND ORDER RULE, PRINT TICKET RULE)
- [0108_deleted_gifter_keeps_billed_gift](migrations/0108_deleted_gifter_keeps_billed_gift.sql) — cloud: deleting an account gives back only the gifts not on a bill yet; one already on a bill keeps its gifter (GIFT WISH RULE)
- [0109_chat_sees_who_left](migrations/0109_chat_sees_who_left.sql) — cloud: request_chat locks both people before reading their seats, leave_table locks the leaver first, so no chat is saved with someone who just left (CUSTOMER CHAT RULE, LOCK BEFORE READ RULE)
- [0110_bill_close_keeps_gift_gifter](migrations/0110_bill_close_keeps_gift_gifter.sql) — cloud: a bill closing keeps the gifter of a gift already on the gifter's bill: approved with its gifter, never expired or left with no gifter (GIFT WISH RULE)
- [0111_bill_close_locks_its_people](migrations/0111_bill_close_locks_its_people.sql) — cloud: a bill close locks the accounts of everyone seated at it first, so it never deadlocks with a scan at another business (LOCK BEFORE READ RULE)
- [0112_send_order_item_limit](migrations/0112_send_order_item_limit.sql) — both: send_order refuses more than 1,000 different items in one send, so one request cannot freeze the shop (INPUT SIZE RULE)
- [0113_subscription_gate](migrations/0113_subscription_gate.sql) — both: business.subscribed_until, fn_require_subscription and the triggers on reservation, booking, supplier, invoice and product (SUBSCRIPTION RULE)
- [0114_subscriptions](migrations/0114_subscriptions.sql) — cloud: subscription_plan (placeholder price, replaced by 0115), business_subscription, record_subscription_payment, the free month at sign-up and for every existing business, the triggers on app orders, joins and chat requests; unpaid sync pushes and approvals refused (SUBSCRIPTION RULE)
- [0115_subscription_price](migrations/0115_subscription_price.sql) — cloud: the plan 'regular' costs 15 US dollars a month (fee 1500 cents), the owner's real price (SUBSCRIPTION RULE)
- [0116_country_city_list](migrations/0116_country_city_list.sql) — cloud: the country and city lists (Iraq, Saudi Arabia, Canada; 1,996 towns) from GeoNames, read by every signed-in login (CITY LIST RULE)
- [0117_business_location](migrations/0117_business_location.sql) — cloud: business_location, set_business_location (owner only, both modes), get_business shows where the business is (BUSINESS DIRECTORY RULE)
- [0118_customer_address_city_list](migrations/0118_customer_address_city_list.sql) — cloud: a customer's delivery address picks its city from the list (customer_location.id_city, required on new addresses), add_location takes it, checkout copies the city and country names (CITY LIST RULE)
- [0119_business_search_favourites](migrations/0119_business_search_favourites.sql) — cloud: search_businesses (name, type, city, near me; pinned first), customer_favourite_business with add / remove, pins deleted with the account, and get_business / get_menu open to visitors who are not signed in (BUSINESS DIRECTORY RULE)
- [0120_business_location_near_city](migrations/0120_business_location_near_city.sql) — cloud: a business's map point is at most 50 km from the city it chose, held by the table (trigger) and set_business_location; one distance formula, fn_distance_km, also for search (BUSINESS DIRECTORY RULE)
- [0121_chargeback_ends_month](migrations/0121_chargeback_ends_month.sql) — cloud: a lost chargeback marks its month reversed (business_subscription.reversed_at, reversal_ref), the paid time moves back, the next payment starts at once; reverse_subscription_payment for the billing role (SUBSCRIPTION RULE point 8)
- [0122_register_business_on_localhost](migrations/0122_register_business_on_localhost.sql) — cloud: sign-up also takes the business type from http://<type>.localhost, so the email-code sign-up can be tried on a developer's computer
- [0123_menu_section_and_name_guards](migrations/0123_menu_section_and_name_guards.sql) — both: names filled in one language and sections removed only when empty, held by the tables and checked first by the functions
- [0124_list_stock](migrations/0124_list_stock.sql) — both: list_stock, the Inventory table sorted, counted and paged in the database (TABLE READ RULE)
- [0125_bill_request_and_move](migrations/0125_bill_request_and_move.sql) — both: reservation.bill_requested_at, set_bill_request, the clear trigger, move_bill, and the SYNC LOCK GUARD exception for that one field
- [0126_ask_for_bill](migrations/0126_ask_for_bill.sql) — cloud: ask_for_bill, the customer's "Wants bill"
- [0127_nightly_job_one_failure_stays_one](migrations/0127_nightly_job_one_failure_stays_one.sql) — both: run_daily_jobs logs one business's failure and goes on with the next (MISSED NIGHT RULE)
- [0128_local_server_functions_own_rights](migrations/0128_local_server_functions_own_rights.sql) — both: the four functions the shop PC's role calls run with their own rights; the nightly job runs as the database owner only
- [0130_debt_refusal_codes](migrations/0130_debt_refusal_codes.sql) — both: cancel_transaction and correct_transaction refuse a partly paid or removed customer's debt with DEBT_ALREADY_PAID / CUSTOMER_REMOVED
- [0131_list_customers](migrations/0131_list_customers.sql) — both: list_customers, the Customers table sorted, counted and paged in the database (TABLE READ RULE)
- [0132_list_suppliers](migrations/0132_list_suppliers.sql) — both: list_suppliers, the Suppliers table sorted, counted and paged in the database (TABLE READ RULE)
- [0133_list_expenses](migrations/0133_list_expenses.sql) — both: list_expenses, the Expenses table sorted, counted and paged in the database (TABLE READ RULE)
- [0134_list_logs](migrations/0134_list_logs.sql) — both: list_logs, the Change history table sorted, counted and paged in the database (TABLE READ RULE)
- [0135_list_month_ends](migrations/0135_list_month_ends.sql) — both: list_month_ends, the Reports month-end table sorted, counted and paged in the database (TABLE READ RULE)
- [0136_list_currencies](migrations/0136_list_currencies.sql) — both: list_currencies, the Settings currency table sorted, counted and paged in the database (TABLE READ RULE)
- [0137_list_printers](migrations/0137_list_printers.sql) — both: list_printers, the Printers table sorted, counted and paged in the database (TABLE READ RULE)
- [0138_list_bookings](migrations/0138_list_bookings.sql) — both: list_bookings, the Bookings table sorted, counted and paged in the database (TABLE READ RULE)
- [0139_list_closed_bills](migrations/0139_list_closed_bills.sql) — both: list_closed_bills, the Corrections table sorted, counted and paged in the database (TABLE READ RULE)
- [0140_paid_debt_stays](migrations/0140_paid_debt_stays.sql) — both: a debt moved or cancelled after part of it was paid on its bill is refused (DEBT_ALREADY_PAID, PAID DEBT STAYS)
- [0141_list_app_orders](migrations/0141_list_app_orders.sql) — both: list_app_orders, the approved app orders on their way, sorted, counted and paged in the database (TABLE READ RULE)
- [0142_move_cloud_counters](migrations/0142_move_cloud_counters.sql) — cloud: fn_move_cloud_counters; switch_step('finish_to_cloud') and go_back_to_cloud move the shared id counters past the business's ids first
- [0143_checkout_item_limit](migrations/0143_checkout_item_limit.sql) — cloud: checkout_order refuses more than 1,000 different items (TOO_MANY_ITEMS, INPUT SIZE RULE)
- [0144_clear_number_errors](migrations/0144_clear_number_errors.sql) — both: fn_check_quantity and fn_check_amount; every function and money trigger that takes a quantity or an amount refuses odd ones with a clear code (NUMBER LIMIT RULE)
- [0145_checkout_quantity_errors](migrations/0145_checkout_quantity_errors.sql) — cloud: checkout_order checks each quantity the same way (NUMBER LIMIT RULE)
- [0146_product_description](migrations/0146_product_description.sql) — product.description, its table rule, set_product_description, list_menu_products returns it (both)
- [0147_customer_reads](migrations/0147_customer_reads.sql) — cloud: currency in get_business, description in get_menu, table in get_my_bill, dishes in list_my_orders; get_my_seat, list_my_visits
- [0148_customer_photo](migrations/0148_customer_photo.sql) — cloud: the customer's picture (photo_choice, photo_path), its private bucket, set_my_photo
- [0149_list_my_chats](migrations/0149_list_my_chats.sql) — cloud: list_my_chats, each chat with the other person as the people list shows them
- [0150_push_outbox](migrations/0150_push_outbox.sql) — cloud: the push queue (push_outbox), its event triggers, push_batch / push_done for the sender, the paid-time reminders and wake_push_sender every 10 seconds; pg_net turned on
- [0151_chat_asker_nickname](migrations/0151_chat_asker_nickname.sql) — cloud: request_chat refuses an asker with no nickname (NICKNAME_REQUIRED), whose request the other person could never see
- [0152_wisher_sees_gift](migrations/0152_wisher_sees_gift.sql) — cloud: list_my_orders tells the wisher their wish was gifted, and from which table
- [0153_customer_chat_switch](migrations/0153_customer_chat_switch.sql) — cloud: customer.enable_chat and set_enable_chat; people list and chat requests leave out who turned chat off
- [0154_log_system_error_definer](migrations/0154_log_system_error_definer.sql) — both: log_system_error runs as its owner (SECURITY DEFINER), like every function another role may call
- [0155_local_server_writes_error_log](migrations/0155_local_server_writes_error_log.sql) — local: the local server program's role (fasolya_local_server) may call log_system_error, so every failed staff call on a shop PC is logged (WHO LOGS A FAILED ACTION)
- [0156_live_updates_wakeup](migrations/0156_live_updates_wakeup.sql) — local: the sync wake-up NOTIFY names the business, the table and the change (never the row), for the shop PC's live updates
- [0157_server_reads_customer_nickname](migrations/0157_server_reads_customer_nickname.sql) — cloud: the business's active local server reads the customers who joined or ordered there (customer_server_read), nickname only, as staff do
- [0158_list_app_order_lines](migrations/0158_list_app_order_lines.sql) — local: list_app_order_lines, for the shop PC's hybrid online orders (APPROVAL CHECK, the reject check)
- [0159_pairing_checks](migrations/0159_pairing_checks.sql) — cloud: check_local_server (the signing function hands an approved PC its logins) and get_local_server_status (the owner's Shop PC card)
- [0160_download_rows](migrations/0160_download_rows.sql) — cloud: download_rows, the shop PC's first copy of its business
- [0161_sync_worker_functions](migrations/0161_sync_worker_functions.sql) — local: next_sync_batch, finish_sync_rows, fail_sync_row, mark_server_replaced for the sync worker
- [0162_download_rows_total](migrations/0162_download_rows_total.sql) — cloud: download_rows' list also says how many rows the copy brings (total_rows), for the setup page's percentage
- [0163_shop_pc_report_fields](migrations/0163_shop_pc_report_fields.sql) — both: business_sync keeps when the cloud last received the shop PC's changes and what the PC last reported (its copy's progress, its changes waiting)
- [0164_shop_pc_report](migrations/0164_shop_pc_report.sql) — cloud: report_local_server; the owner's Shop PC status shows the copy's progress, the changes waiting and OUT_OF_TOUCH / STUCK; apply_sync_batch records last_synced_at
- [0165_count_unsent_sync_rows](migrations/0165_count_unsent_sync_rows.sql) — local: count_unsent_sync_rows, the shop PC's changes not yet on the cloud, for its report
- [0166_stale_sync_alert_and_log_push](migrations/0166_stale_sync_alert_and_log_push.sql) — local: check_stale_sync_queue (the stale queue alert, SYNC_STUCK_ROWS), next_system_errors and mark_system_errors_synced (the shop PC's error log goes to the cloud)
- [0167_business_sync_last_compared_day](migrations/0167_business_sync_last_compared_day.sql) — both: business_sync.last_compared_day (the day of the shop PC's last daily comparison)
- [0168_get_sync_checksum](migrations/0168_get_sync_checksum.sql) — cloud: get_sync_checksum (the cloud's side of the daily comparison)
- [0169_daily_sync_comparison](migrations/0169_daily_sync_comparison.sql) — local: fn_sync_compare_columns, start_sync_comparison, finish_sync_comparison (the shop PC's side of the daily comparison, SYNC_CHECKSUM_MISMATCH)
- [0170_checksum_trims_numbers](migrations/0170_checksum_trims_numbers.sql) — both: fn_jsonb_trim_scale, fn_sync_checksum writes every number without trailing zeros (no false mismatch)
- [0171_move_to_cloud_cloud_side](migrations/0171_move_to_cloud_cloud_side.sql) — cloud: get_sync_position answers the switch request; get_local_server_status follows the move back to the cloud (move, SWITCH_REFUSED)
- [0172_move_to_cloud_shop_pc_side](migrations/0172_move_to_cloud_shop_pc_side.sql) — local: sync_barrier_lock, _progress, _compare, _requeue, _end (SYNC BARRIER)
- [0173_owner_pos_reset_fields](migrations/0173_owner_pos_reset_fields.sql) — both: business_sync.pos_reset_hash, pos_reset_at
- [0174_owner_pos_reset_cloud](migrations/0174_owner_pos_reset_cloud.sql) — cloud: request_owner_pos_password, confirm_owner_pos_password; get_sync_position and get_local_server_status answer the waiting password
- [0175_owner_pos_reset_shop_pc](migrations/0175_owner_pos_reset_shop_pc.sql) — local: apply_owner_pos_password
- [0176_list_unsent_changes](migrations/0176_list_unsent_changes.sql) — local: list_unsent_changes (UNSENT CHANGES screen)
- [0177_print_jobs](migrations/0177_print_jobs.sql) — both: fn_print_jobs, list_print_jobs, list_print_problems (printing)
- [0178_print_jobs_cloud](migrations/0178_print_jobs_cloud.sql) — cloud: list_print_jobs_cloud (printing in cloud mode)
- [0179_server_dns_name](migrations/0179_server_dns_name.sql) — cloud: server_dns_name (the shop PC's DNS name, for HTTPS)
- [0180_photos_on_the_shop_pc](migrations/0180_photos_on_the_shop_pc.sql) — local: list_product_images, check_photo_upload, mark_product_image_sent, mark_product_image_lost (a hybrid business's photos)
- [0181_orphan_product_images](migrations/0181_orphan_product_images.sql) — cloud: list_orphan_product_images (photo files left in the cloud after a delete on the shop PC)
- [0182_photo_progress_fields](migrations/0182_photo_progress_fields.sql) — both: business_sync.photos_fetched, photos_to_fetch, photos_sent, photos_to_send, photos_reported_at (the photos' bar)
- [0183_photo_progress_report](migrations/0183_photo_progress_report.sql) — cloud: report_local_server takes the photo counts; get_local_server_status answers "photos"
- [0184_hybrid_push_and_bill_requests](migrations/0184_hybrid_push_and_bill_requests.sql) — cloud: join_table.bill_requested_at and bill_request_sent_at; ask_for_bill keeps the ask on the seat; list_bill_requests, mark_bill_requests_sent, save_push_subscription_server, remove_push_subscription_server
- [0185_apply_bill_request](migrations/0185_apply_bill_request.sql) — local: apply_bill_request
- [0129_list_menu_products](migrations/0129_list_menu_products.sql) — both: list_menu_products, the Menu table sorted, counted and paged in the database (TABLE READ RULE)
- [0186_no_password_logins](migrations/0186_no_password_logins.sql) — cloud: a password login gets no owner claims and is no fresh owner login (EMAIL CODE LOGIN RULE)
- [0187_no_password_customers](migrations/0187_no_password_customers.sql) — both: fn_customer_uid refuses a password login (EMAIL CODE LOGIN RULE)
- [0188_releases_bucket](migrations/0188_releases_bucket.sql) — cloud: the storage bucket 'releases' (public to read, written only by the release workflow): the shop PCs' signed updates
- [0189_my_orders_keep_notes](migrations/0189_my_orders_keep_notes.sql) — cloud: list_my_orders keeps each accepted dish's note for the kitchen, so the customer still sees "no onions"
- [0190_menu_photos_for_visitors](migrations/0190_menu_photos_for_visitors.sql) — cloud: a visitor who is not signed in sees the dish photos of a menu (fn_menu_photo, storage policy products_read_menu), nothing else in the bucket
- [0191_debts_with_currency](migrations/0191_debts_with_currency.sql) — cloud: list_my_debts gives each debt's currency as code, symbol and decimal places, so the customer app shows "15,000 IQD" and "$12.50"
- [0192_app_order_lists_checked](migrations/0192_app_order_lists_checked.sql) — cloud: approve_online_order_cloud refuses an unticked line that is not in the order; checkout_order checks each item's shape (REQUEST VALIDATION RULE)
- [0193_lists_and_names_checked](migrations/0193_lists_and_names_checked.sql) — both: fn_name_valid for section and product names (four languages, 120 characters each); return_items checks each item's shape
- [0194_base_currency_delete_reason](migrations/0194_base_currency_delete_reason.sql) — both: delete_currency answers BASE_CURRENCY_DELETE for the base, before "in use"
- [0195_send_refusal_names_the_dish](migrations/0195_send_refusal_names_the_dish.sql) — both: send_order's refusal of a note over 500 characters names the dish (its product), not the bill
- [0196_staff_theme_id_removed](migrations/0196_staff_theme_id_removed.sql) — both: staff.theme_id removed (owner); the look is color_mode only; add_staff and set_my_theme keep p_theme_id, not saved
- [0197_customer_theme_id_removed](migrations/0197_customer_theme_id_removed.sql) — cloud: customer.theme_id removed (owner); get_my_profile answers color_mode only; update_my_profile keeps p_theme_id, not saved
- [0198_staff_language](migrations/0198_staff_language.sql) — both: staff.language (the app language a staff member chose, NULL = none) and set_my_language
- [0199_customer_language](migrations/0199_customer_language.sql) — cloud: customer.language and set_my_customer_language; get_my_profile answers it, a reopened account starts with none
- [0200_staff_language_readable](migrations/0200_staff_language_readable.sql) — both: logins may read staff.language (the column grant 0198 missed)
- [0201_print_skip_no_printer](migrations/0201_print_skip_no_printer.sql) — both: the print list skips lines no printer prints; closed bills' lines are marked printed after 7:00 (PRINT TICKET RULE)
- [0202_push_system_errors_clash](migrations/0202_push_system_errors_clash.sql) — cloud: push_system_errors never skips a new shop PC's error because the old PC had its number
- [0203_carry_on_system_errors](migrations/0203_carry_on_system_errors.sql) — local: carry_on_system_errors (a new shop PC's error numbers carry on after the old PC's)
- [0204_switch_live](migrations/0204_switch_live.sql) — cloud: the shop PC hears live that the owner asked to switch to it (business_sync: two columns, only its own active PC)
- [0205_report_period_sales](migrations/0205_report_period_sales.sql) — both: report_period_sales, the Reports sales of a period counted in the database
- [0206_customer_restores_cancelled_order](migrations/0206_customer_restores_cancelled_order.sql) — cloud: the customer who cancelled may set that order back to pending; staff and a direct write cannot
- [0207_remove_app_line_after_cancel](migrations/0207_remove_app_line_after_cancel.sql) — local: the shop PC takes that dish off the bill and the page reads the removed lines from the database
- [0208_printers](migrations/0208_printers.sql) — both: printer (a shop's printers by their factory number, with a name and paper width), set_printer, remove_printer; set_menu_printer, list_printers and fn_print_jobs use it; sections set on an address are set again (PRINTER RULE)
- [0209_printer_sync_enqueue](migrations/0209_printer_sync_enqueue.sql) — local: printer rows reach the cloud like every synced table's
- [0210_debt_join_local](migrations/0210_debt_join_local.sql) — local: the shop PC too refuses a debt on an app customer who did not join the bill (DEBT FROM JOIN RULE; replaced by 0237)
- [0211_server_login_closed_business](migrations/0211_server_login_closed_business.sql) — cloud: a closed business's shop PC is refused everywhere (CLOSED BUSINESS RULE)
- [0212_one_business_per_shop_pc](migrations/0212_one_business_per_shop_pc.sql) — both: one shop PC is the active server of at most one business (SHOP PC SECRET RULE)
- [0213_shop_pc_secret](migrations/0213_shop_pc_secret.sql) — cloud: fn_shop_pc_id; request_local_server and check_local_server take the PC's secret, never its id; approve_local_server: SERVER_ELSEWHERE (SHOP PC SECRET RULE)
- [0214_search_finds_cities](migrations/0214_search_finds_cities.sql) — cloud: search_businesses also finds a business by its city's name in any language, and أ إ آ / ا, ة / ه, ى / ي count as the same letter (BUSINESS DIRECTORY RULE)
- [0215_my_orders_keep_group](migrations/0215_my_orders_keep_group.sql) — cloud: list_my_orders says which waiting order each accepted one was (order_group), so the customer app keeps it open
- [0216_customer_table_letters](migrations/0216_customer_table_letters.sql) — cloud: list_people_here, list_my_chats, list_gift_wishes and list_my_orders give a table with its letters ("A5"), not its number alone
- [0217_print_list_no_limit](migrations/0217_print_list_no_limit.sql) — both: the print list holds every bill still to print, so one dead printer never holds the others back (PRINT TICKET RULE)
- [0218_order_sent_again](migrations/0218_order_sent_again.sql) — both: an app order cancelled, taken off its bill and sent again goes on a bill again: cancelled lines no longer count in reservation_order_pending_key, fn_place_order_line and approve_online_order (ORDER SENT AGAIN RULE)
- [0219_cancelled_line_on_no_bill](migrations/0219_cancelled_line_on_no_bill.sql) — cloud: a cancelled line is on no bill, also when a bill closes, a customer leaves or deletes their account, and at the move back to the cloud (ORDER SENT AGAIN RULE)
- [0220_checksum_takes_longer](migrations/0220_checksum_takes_longer.sql) — cloud: get_sync_checksum may take up to 55 seconds, so a big business can still be compared and moved back (SYNC HEALTH RULE)
- [0221_logout_time_from_shop_pc](migrations/0221_logout_time_from_shop_pc.sql) — both: fn_login_time; update_staff dates a logout with the shop PC's corrected time (STAFF TOKEN RULE)
- [0222_owner_password_logout_time](migrations/0222_owner_password_logout_time.sql) — local: apply_owner_pos_password the same (STAFF TOKEN RULE)
- [0223_answer_each_waiting_dish](migrations/0223_answer_each_waiting_dish.sql) — cloud: approve_online_order_cloud answers each line still waiting, whatever happened to the rest of its order; an accepted takeaway line joins the order's bill
- [0224_product_photos_public](migrations/0224_product_photos_public.sql) — cloud: the dish photo bucket 'products' is public to read (a plain address that never ends); writing stays the owner's and manage_menu staff's, in their own folder
- [0225_waiting_dish_after_paid_bill](migrations/0225_waiting_dish_after_paid_bill.sql) — cloud: an accepted takeaway or delivery line joins the bill of its order's accepted lines only while that bill is open; a paid, closed one gives it a bill of its own
- [0226_late_dish_only_while_preparing](migrations/0226_late_dish_only_while_preparing.sql) — both: approve_online_order puts a delivery or takeaway line on the bill it is given (its order's accepted lines) only while that order is still 'preparing'; done or on the road, it gets a bill of its own
- [0227_future_logout_counts_as_now](migrations/0227_future_logout_counts_as_now.sql) — both: fn_staff_token_stale counts a login_valid_from later than the right time now as now, so a password changed while a shop PC's clock was fast does not refuse the new logins once the clock is right
- [0228_fast_clock_login_after_change](migrations/0228_fast_clock_login_after_change.sql) — both: fn_staff_token_stale refuses a login signed while a shop PC's clock was fast when the login changed in the hour before its time, so it never outlives a password change made once the clock is right
- [0229_split_close_and_change_with_tip](migrations/0229_split_close_and_change_with_tip.sql) — both: close_bill settles what is left with any mix of debt and write-off (settle way split, BILL_UNPAID unless exact); keep the change may come with change given back; the payment cap aims at left + change
- [0230_change_worth_less_than_paid](migrations/0230_change_worth_less_than_paid.sql) — both: change in another currency must be worth less than the money handed over at the owner's rates (fn_take_payment and trg_reservation_transaction_change_cash), CHANGE GIVEN BACK RULE
- [0231_cancel_payment_request_key](migrations/0231_cancel_payment_request_key.sql) — both: cancel_transaction takes a request key (last, default NULL), so Try again after a lost reply returns the first result instead of ALREADY_CANCELLED (REQUEST KEY RULE)
- [0232_payment_pays_for_a_share](migrations/0232_payment_pays_for_a_share.sql) — both: record_payment and fn_take_payment take what the money pays for (last, default NULL), so keep the change splits against the share left after a debt or write-off; more than is left now is BILL_CHANGED (TIP RULE)
- [0233_customer_name_unique](migrations/0233_customer_name_unique.sql) — both: two customers of one business never share a name, capitals ignored: the table's unique index, and find_or_create_business_customer and update_business_customer answer CUSTOMER_NAME_TAKEN (CUSTOMER NAME RULE)
- [0234_app_customer_full_name](migrations/0234_app_customer_full_name.sql) — cloud: find_or_create_app_business_customer takes the full name staff type (last, default NULL) when the account's name is another customer's (CUSTOMER NAME RULE)
- [0235_debt_request_on_the_bill](migrations/0235_debt_request_on_the_bill.sql) — both: a debt on a customer with the app names the request they confirmed (reservation_transaction.id_debt_request, one debt per request); close_bill takes the request and reads it through fn_debt_request_read (DEBT CONFIRMED FIRST RULE)
- [0236_debt_requests](migrations/0236_debt_requests.sql) — cloud: debt_request with its guard and push, the staff and customer functions, the debt guard checks the confirmed request instead of the join
- [0237_debt_requests_shop_pc](migrations/0237_debt_requests_shop_pc.sql) — local: the shop PC reads the cloud's requests from app.bill_debts (read_bill_debts) and checks a debt on a customer with the app as the cloud does
- [0238_owner_lock_first](migrations/0238_owner_lock_first.sql) — both: update_staff refuses switching off or removing the owner (ADMIN_LOCKED) before it checks the username, so an owner with no username yet hears the real cause
- [0239_name_table_rule](migrations/0239_name_table_rule.sql) — both: menu and product hold the name rule themselves (fn_name_valid, NOT VALID), every older name that breaks it repaired first
- [0240_sync_compares_counts](migrations/0240_sync_compares_counts.sql) — both: the daily comparison and the move back to the cloud compare each table's row count, no longer a hash of every row (no size limit for a big shop)
- [0241_bill_printing](migrations/0241_bill_printing.sql) — both: one printer prints bills and receipts; the bill when asked for, the receipt when it closes, "Print" on the Bill page (BILL PRINT RULE)
- [0242_money_is_a_number_cloud](migrations/0242_money_is_a_number_cloud.sql) — cloud: the cloud-only money (debt_request.amount, reservation_order_pending.price_shown) becomes numeric(19,3), converted from the smallest unit, and the cloud functions stop reading decimal places (MONEY IS A NUMBER RULE)
- [0243_money_is_a_number_local](migrations/0243_money_is_a_number_local.sql) — local: list_unsent_changes and the local debt join trigger without decimal places (MONEY IS A NUMBER RULE)
- [0244_money_is_a_number](migrations/0244_money_is_a_number.sql) — both: every money column becomes numeric(19,3), its rows converted from the smallest unit; currency.decimal_places is removed; more than 3 decimals is refused (AMOUNT_DECIMALS); conversions round to 3 decimals and the keep-the-change split steps by 0.01 (MONEY IS A NUMBER RULE, CENT STEP RULE)
- [0245_order_sent_again_waits_afresh](migrations/0245_order_sent_again_waits_afresh.sql) — cloud: an app order the customer sends again counts as sent now (created_at set by the guard), so it waits a fresh 30 minutes instead of expiring at once (SENT AGAIN IS SENT NOW)
- [0246_money_functions_unused_variables](migrations/0246_money_functions_unused_variables.sql) — both: the four cash in / out and expense functions lose a variable they never used; their LOCKS lines say what they really lock
- [0247_recount_compares_numbers](migrations/0247_recount_compares_numbers.sql) — both: the nightly recount compares a closed bill's true total and paid amount as numbers, so a bill balanced at 0 ('0' against '0.000') is repaired instead of reported as unbalanced
- [0248_cancel_request_keys](migrations/0248_cancel_request_keys.sql) — both: cancel_movement, cancel_invoice_transaction, cancel_expenditure and cancel_add_take_money take a request key (last, default NULL), so Try again after a lost reply returns the first result instead of ALREADY_CANCELLED (REQUEST KEY RULE)
- [0249_split_line_full_quantity](migrations/0249_split_line_full_quantity.sql) — both: fn_print_jobs gives a split line's full quantity (the parent's own plus its children's), so a sale taken from two batches prints with what the bill charges (SPLIT-PRINTING RULE)
- [0250_currency_off_only_when_empty](migrations/0250_currency_off_only_when_empty.sql) — both: a currency is turned off only while its drawer cash, tips and supplier debt are all 0 (trg_currency_guard_deactivate, CURRENCY_HAS_MONEY, CURRENCY OFF RULE)
- [0251_three_cancels_request_keys](migrations/0251_three_cancels_request_keys.sql) — both: cancel_order_line, cancel_online_order and remove_discount take a request key (last, default NULL), so Try again after a lost reply returns the first result; cancel_online_order answers an order already cancelled with ALREADY_CANCELLED (REQUEST KEY RULE)
- [0252_money_back_removed_customer](migrations/0252_money_back_removed_customer.sql) — both: fn_money_back answers CUSTOMER_REMOVED instead of a raw error when what goes back comes off a removed customer's forgiven debt (refund_bill, return_items, correct_transaction)
- [0253_several_on_the_tab](migrations/0253_several_on_the_tab.sql) — both: close_bill puts a bill on several people's tabs at once (p_debts, fn_close_debts, fn_close_debt); money back comes off everyone on the tab or whom staff chose (p_debts of refund_bill, return_items, correct_transaction); never more money back than came in (trg_reservation_transaction_refund_cap)
- [0254_invoice_paid_above_total](migrations/0254_invoice_paid_above_total.sql) — both: a supplier invoice's total never goes down below what is paid on it; delete_unused_batch, record_return_to_supplier, correct_batch, set_discount and direct writes refused with OVERPAY until the supplier's refund (trg_invoice_paid_above_total)
- [0255_close_debts_each_person_once](migrations/0255_close_debts_each_person_once.sql) — both: fn_close_debts refuses the same debt request or customer twice in close_bill's p_debts with INVALID_VALUE before anything is saved, instead of a raw unique-index error
- [0256_paid_too_much](migrations/0256_paid_too_much.sql) — both: close_bill refuses a bill paid more than its total with PAID_TOO_MUCH (type the change, or keep it as a tip) instead of BILL_UNPAID
- [0257_bill_already_paid](migrations/0257_bill_already_paid.sql) — both: close_bill refuses money typed when nothing is left to pay with BILL_ALREADY_PAID and saves nothing, instead of dropping the money and closing the bill
- [0258_debt_payment_change](migrations/0258_debt_payment_change.sql) — both: a debt payment gives cash change back like a bill payment (record_debt_payment's change inputs; the change a negative cash debt_payment row; the table rules, the change, overpay, base and debt triggers and correct_transaction follow)
- [0259_removed_supplier_owes_nothing](migrations/0259_removed_supplier_owes_nothing.sql) — both: a supplier is removed only with no money open with them (update_supplier and a supplier guard: SUPPLIER_OWED, SUPPLIER_OWES_US), and a removed supplier's invoices never change again (an invoice guard: SUPPLIER_REMOVED)
- [0260_correct_currency_inactive](migrations/0260_correct_currency_inactive.sql) — both: correct_transaction answers CURRENCY_INACTIVE (not "currency not found") when the row's currency is turned off (CURRENCY OFF RULE)
- [0261_one_write_off_permission](migrations/0261_one_write_off_permission.sql) — both: one permission writes off, 'corrections' ("Write-offs, corrections and refunds"): close_bill and correct_transaction ask for it instead of 'write_off_bill' (ONE WRITE-OFF PERMISSION RULE)
- [0262_discount_in_one_permission](migrations/0262_discount_in_one_permission.sql) — both: a bill's discount needs 'corrections' ("Discounts, write-offs, corrections and refunds") instead of 'give_discount' (ONE WRITE-OFF PERMISSION RULE)
- [0263_sync_skips_rows_saved_before](migrations/0263_sync_skips_rows_saved_before.sql) — cloud: apply_sync_batch skips rows at or below the cloud's position, so a batch sent again after a lost reply never clashes with newer rows (SYNC POSITION RULE point 3)
- [0264_share_payment_cap](migrations/0264_share_payment_cap.sql) — both: keep the change for one part of the bill counts as exactly that part, so the debt or write-off for the rest still fits (TIP RULE)
- [0265_one_line_per_app_dish](migrations/0265_one_line_per_app_dish.sql) — both: an app dish with a line already, even one staff cancelled, gets nothing more from fn_place_order_line and approve_online_order (ONE LINE PER APP DISH)
- [0266_app_lines_with_cancelled](migrations/0266_app_lines_with_cancelled.sql) — local: list_app_order_lines lists the dishes' cancelled lines too, marked, for the APPROVAL CHECK
- [0267_ask_for_bill_business_lock](migrations/0267_ask_for_bill_business_lock.sql) — cloud: ask_for_bill takes the business lock before the seat and the bill (LOCK BEFORE READ RULE)
- [0268_write_off_cancel_needs_corrections](migrations/0268_write_off_cancel_needs_corrections.sql) — both: cancelling a write-off row needs 'corrections' too (WRITE-OFF PERMISSION RULE)
- [0269_no_money_in_a_currency_off](migrations/0269_no_money_in_a_currency_off.sql) — both: trg_business_summary_currency_off, no money moves in a currency turned off (CURRENCY OFF RULE)
- [0270_correction_checked_at_the_end](migrations/0270_correction_checked_at_the_end.sql) — both: correct_transaction checks the drawer and the tips once, at its end (CORRECTION CHECKED AT THE END RULE)
- [0271_correction_keeps_its_rate](migrations/0271_correction_keeps_its_rate.sql) — both: a same-currency correction keeps its row's rate (CORRECTION RATE RULE)
- [0272_refund_counts_on_its_own_day](migrations/0272_refund_counts_on_its_own_day.sql) — both: report_period_sales counts a later change to a closed bill on its own day; index reservation_order_deleted_idx (REFUND DAY RULE)
- [0273_keep_the_change_in_one_step](migrations/0273_keep_the_change_in_one_step.sql) — both: fn_take_payment finds keep the change's payment in one step (CENT STEP RULE)
- [0274_correct_at_todays_rate](migrations/0274_correct_at_todays_rate.sql) — both: correct_transaction takes p_revalue, a row saved at a mistyped rate counted again at today's rate (WRONG RATE CORRECTION RULE)
- [0275_correction_change_cap](migrations/0275_correction_change_cap.sql) — both: a corrected bill payment's rounding cap counts its change (CORRECTION CHANGE CAP RULE)
- [0276_refund_in_any_currency](migrations/0276_refund_in_any_currency.sql) — both: money handed back to a customer is saved in the currency staff chose (fn_refund_money; refund_bill, return_items, correct_transaction, close_bill take p_refund_id_currency; REFUND CURRENCY RULE)
- [0277_change_in_any_currency](migrations/0277_change_in_any_currency.sql) — both: change in another currency with all the extra back counts exactly what the bill got above what was left, within one cent (CHANGE CURRENCY RULE); correct_transaction's cap counts each change at its own base
- [0278_debt_change_in_any_currency](migrations/0278_debt_change_in_any_currency.sql) — both: a debt payment's change in another currency counts exactly what the debt got above what was owed, within one cent (CHANGE CURRENCY RULE)
- [0279_close_bill_money_only_with_payment](migrations/0279_close_bill_money_only_with_payment.sql) — both: close_bill refuses money sent with debt, write_off or split (MONEY ONLY WITH A PAYMENT)
- [0280_debt_change_counted_once](migrations/0280_debt_change_counted_once.sql) — both: the debt payment row takes off the same change value as its change row, so the customer's debt ends at exactly 0 and a one-cent-lower change is not refused (CHANGE CURRENCY RULE)
- [0281_share_with_change_back](migrations/0281_share_with_change_back.sql) — both: a payment for one share takes what it pays for also with all the change back, so change in another currency counts against the share and the debt or write-off typed still closes the bill (CHANGE CURRENCY RULE)
- [0282_booking_ends_with_its_bill](migrations/0282_booking_ends_with_its_bill.sql) — both: a booking's deposit bill closing ends the booking (cancelled before its time, no-show after), and ends those already left pending (BOOKING ENDS WITH ITS BILL RULE)
- [0283_recount_without_dead_alarms](migrations/0283_recount_without_dead_alarms.sql) — both: the nightly recount (fn_reconcile_fix) loses six "IF false" copies of the closed bill's CLOSED_BILL_UNBALANCED alarm that could never run; nothing it does changes
- [0284_move_waits_for_a_refused_change](migrations/0284_move_waits_for_a_refused_change.sql) — local: sync_barrier_lock waits (REFUSED) while the oldest change waiting was refused by the cloud, so a move that cannot send never locks the shop
- [0285_cancel_move_to_cloud](migrations/0285_cancel_move_to_cloud.sql) — cloud: cancel_move_to_cloud, the owner takes back a move back to the cloud
- [0286_list_stock_outs](migrations/0286_list_stock_outs.sql) — both: list_stock_outs, one product's stock outs 50 a page on Inventory (TABLE READ RULE)
- [0287_ask_debt_refuses_inactive_customer](migrations/0287_ask_debt_refuses_inactive_customer.sql) — cloud: fn_ask_debt refuses a guest who is an inactive customer (CUSTOMER_INACTIVE) before their phone is asked (DEBT CONFIRMED FIRST RULE)
- [0288_passkey_accounts](migrations/0288_passkey_accounts.sql) — cloud: passkey_signup and note_passkey_signup (30 Face ID sign-ups an hour per address), fn_customer_email, register_customer saves no stand-in email, customer_email_real_check, set_my_customer_email (PASSKEY SIGN-UP RULE)
- [0289_debt_needs_customer_name](migrations/0289_debt_needs_customer_name.sql) — cloud: answer_debt_request and the debt_request guard confirm a debt only with the customer's own name (NAME_REQUIRED; a Face ID account starts with none: DEBT CONFIRMED FIRST RULE, PASSKEY SIGN-UP RULE)
- [0290_search_listing](migrations/0290_search_listing.sql) — cloud: business_search_listing, set_search_listing (owner only, both modes), list_search_listings (visitors, the sitemap), get_business says in_search (SEARCH LISTING RULE)
- [0291_customer_name_required](migrations/0291_customer_name_required.sql) — cloud: every customer account has a name and a nickname (register_customer NAME_REQUIRED, NICKNAME_REQUIRED; update_my_profile never takes them away; customer_complete_check NOT VALID; PASSKEY SIGN-UP RULE point 3)
- [0292_my_bill_lines](migrations/0292_my_bill_lines.sql) — cloud: get_my_bill marks the caller's own lines (mine) and adds my_total, for the Bill tab's "Only mine" filter
- [0293_my_bill_discount](migrations/0293_my_bill_discount.sql) — cloud: get_my_bill's my_total takes the caller's share of the bill's discount, in proportion to what they ordered
- [0294_search_listing_on_by_default](migrations/0294_search_listing_on_by_default.sql) — cloud: every open business is shown to search engines unless its owner turned it off; never chosen counts as shown (SEARCH LISTING RULE)
- [0295_payment_gateways](migrations/0295_payment_gateways.sql) — cloud: fasolya_payments, business_payment_gateway, customer_online_payment, the owner's check, save, test, switch and read (ONLINE PAYMENT GATEWAY RULE)
- [0296_pay_online](migrations/0296_pay_online.sql) — cloud: the customer's Pay online (full, mine, custom), ZainCash's id, its answer on the bill as card, get_my_bill's pay_online and online payments (ONLINE PAYMENT GATEWAY RULE)
- [0297_switch_waits_for_cleanup](migrations/0297_switch_waits_for_cleanup.sql) — cloud: fn_move_cloud_counters waits up to 2 seconds per table, above deadlock_timeout, so Postgres's cleanup (autovacuum) steps aside instead of the move back to the cloud failing with SWITCH_BUSY
- [0298_chat_encryption](migrations/0298_chat_encryption.sql) — cloud: customer chats locked on the phones: each phone's public key on the chat (set_chat_key), messages saved only locked, plain text refused and the old plain messages deleted (CHAT ENCRYPTION RULE)
- [0299_fastpay](migrations/0299_fastpay.sql) — cloud: FastPay as a provider ({store_id}); the customer picks among the ways switched on (start_online_payment's p_provider, get_my_bill's pay_methods), Qi Card included; my_online_payment says the provider (ONLINE PAYMENT GATEWAY RULE)
- [0300_online_payments_shop_pc_cloud](migrations/0300_online_payments_shop_pc_cloud.sql) — cloud: customer_online_payment.taken_at; list_online_payments, mark_online_payments_taken: a hybrid shop PC takes the online payments (ONLINE PAYMENT GATEWAY RULE point 8)
- [0301_online_payments_shop_pc_local](migrations/0301_online_payments_shop_pc_local.sql) — local: apply_online_payment
- [0305_why_not_on_sale](migrations/0305_why_not_on_sale.sql) — both: fn_sale_reasons, list_menu_products filters on sale and gives the reasons, list_products_on_sale for the Bill
- [0306_order_only_what_can_be_sold](migrations/0306_order_only_what_can_be_sold.sql) — cloud: get_menu leaves out a dish with no kitchen cost, and an app order for one is refused (COST_MISSING)
- [0302_payment_sweep](migrations/0302_payment_sweep.sql) — cloud: the payment sweep (list_waiting_online_payments, wake_payment_sweep every minute, the waiting index); finish_online_payment notes each payment with its own provider
- [0303_late_online_payments](migrations/0303_late_online_payments.sql) — cloud: online payments on no bill listed on Corrections and given back (list_late_online_payments, give_back_online_payment and their _server versions, fn_late_online_payments, fn_give_back_online_payment); a given-back payment is on no bill (CHECK, NOT VALID); finish_online_payment keeps a paid try with no bill row only when the bill was closed
- [0304_late_online_payments_local](migrations/0304_late_online_payments_local.sql) — local: record_online_payment_given_back
- [0307_no_online_payment_during_a_move](migrations/0307_no_online_payment_during_a_move.sql) — cloud: no new online payment while the business moves between the cloud and its shop PC (start_online_payment and a table guard: PAYMENTS_PAUSED); the move waits for those already started (fn_online_payments_waiting; get_sync_position's online_payments_waiting, switch_step('freeze_for_hybrid'): PAYMENTS_IN_PROGRESS)
- [0308_bill_history](migrations/0308_bill_history.sql) — both: list_bill_history, the Reservation history page's bills
- [0309_bill_history_guests](migrations/0309_bill_history_guests.sql) — cloud: fn_bill_guests, list_bill_guests, list_bill_guests_server: who joined a bill with the app
- [0310_payment_accounts_any_time](migrations/0310_payment_accounts_any_time.sql) — cloud: payment_gateway_owner takes the owner's email login at any time (no longer one made in the last 10 minutes); the POS login is refused with EMAIL_LOGIN_NEEDED
- [0311_history_closed_bills](migrations/0311_history_closed_bills.sql) — both: list_bill_history lists closed bills only, and one bill by its number (a customer's QR code)
- [0312_my_history_filters](migrations/0312_my_history_filters.sql) — cloud: list_my_visits filtered all / paid / unpaid (the customer's own debt) and by days, with their own debt per bill
- [0313_owner_actions_any_time](migrations/0313_owner_actions_any_time.sql) — cloud: fn_owner_reauth takes the owner's email login at any time (no longer one made in the last 10 minutes) for approving a shop PC, switching or moving back, going back to the cloud, a new shop PC password, changing the email and closing the business; the POS login is refused with EMAIL_LOGIN_NEEDED (was REAUTH_NEEDED); the five callers' and request_email_change's comment on that check corrected (OWNER REAUTH RULE)
- [0314_pay_online_same_tap](migrations/0314_pay_online_same_tap.sql) — cloud: start_online_payment checks a tap's request key with its inputs (fn_request_key_begin): the same key with another place, choice, amount or provider is refused (REQUEST_KEY_REUSED), so a "Try again" with another provider never gets the first provider's try back (ONLINE PAYMENT GATEWAY RULE point 7)
- [0315_qicard_plain_characters](migrations/0315_qicard_plain_characters.sql) — cloud: Qi Card's terminal and username in plain English letters, digits and signs only (fn_payment_gateway_settings_ok); saved Arabic or Persian digits turned into 0-9 first (ONLINE PAYMENT GATEWAY RULE point 1)
- [0316_payment_sweep_a_day](migrations/0316_payment_sweep_a_day.sql) — cloud: list_waiting_online_payments asks a try for 24 hours (every minute the first hour, then every 10 minutes) and says when its "failed" is final (over an hour old), so the payment sweep records it; before, a try not answered within 60 minutes was never asked again
- [0317_unstarted_payment_holds_a_minute](migrations/0317_unstarted_payment_holds_a_minute.sql) — cloud: an online payment try without the provider's page holds its bill 1 minute instead of 15 (fn_online_payment_holds, in start_online_payment and fn_online_payments_waiting), and gets no page after it (set_online_payment_ref, trg_online_payment_ref_in_time: PAYMENT_TRY_FAILED)
- [0318_online_debt_payment_both](migrations/0318_online_debt_payment_both.sql) — both: fn_take_online_debt_payment, the one step that puts a paid online payment on a customer's debt (ONLINE PAYMENT GATEWAY RULE point 12)
- [0319_online_debt_payment_cloud](migrations/0319_online_debt_payment_cloud.sql) — cloud: a customer pays a confirmed debt online: customer_online_payment.id_business_customer (its foreign key NOT VALID), start_debt_payment, finish_online_payment's debt branch, list_online_payments' id_business_customer, list_my_debts' pay_methods
- [0320_online_debt_payment_local](migrations/0320_online_debt_payment_local.sql) — local: apply_online_debt_payment, the shop PC's step for a debt paid online
- [0321_late_online_debt_payment_cloud](migrations/0321_late_online_debt_payment_cloud.sql) — cloud: Corrections names a debt's online payment that came after the debt was paid (fn_late_online_payments)
- [0322_invoice_due_date](migrations/0322_invoice_due_date.sql) — both: invoice.due_date, create_invoice's p_due_date, set_invoice_due_date and list_supplier_invoices (a supplier's own page)
- [0323_invoice_lines_and_barcode](migrations/0323_invoice_lines_and_barcode.sql) — both: product.barcode, create_invoice_with_stock, receive_stock_lines, fn_receive_lines and set_product_barcode (INVOICE LINES RULE)
- [0324_menu_product_barcode](migrations/0324_menu_product_barcode.sql) — both: list_menu_products returns the barcode and finds a product by it (INVOICE LINES RULE)
- [0325_barrier_repair_parents_first](migrations/0325_barrier_repair_parents_first.sql) — local: sync_barrier_compare answers the tables that differ parents first, so the repair on the move back never sends a child table before its parent
- [0326_refusal_names_its_request](migrations/0326_refusal_names_its_request.sql) — local: a refused move names the request it refuses (sync_barrier_end), and sync_barrier_lock matches it by that value, never by the PC's clock
- [0327_refusal_names_its_request_cloud](migrations/0327_refusal_names_its_request_cloud.sql) — cloud: the owner's card shows SWITCH_REFUSED by the request the refusal names, never by the PC's clock
- [0328_sync_batch_key_in_column_order](migrations/0328_sync_batch_key_in_column_order.sql) — cloud: apply_sync_batch lists the primary key's columns in column order everywhere, so a row sent again is never a false id collision
- [0329_download_rows_big_business](migrations/0329_download_rows_big_business.sql) — cloud: download_rows takes up to 55 seconds, pages after the last id, counts one table a call, and gives the list without counting
- [0330_requeue_never_holds_up_orders](migrations/0330_requeue_never_holds_up_orders.sql) — local: the look before every batch and the hourly cleanup never take the business lock; an index for the sent rows by id
- [0331_no_daily_check_while_log_copies](migrations/0331_no_daily_check_while_log_copies.sql) — local: no daily comparison while the old Log rows are still copied, so the copy never ends in the middle of one
- [0332_unsent_changes_each_log_once](migrations/0332_unsent_changes_each_log_once.sql) — local: the UNSENT CHANGES list shows each Log row once, even when it waits in the queue twice
- [0333_business_sync_lockdown_repaired_at](migrations/0333_business_sync_lockdown_repaired_at.sql) — both: business_sync.lockdown_repaired_at, when the move's repair was queued
- [0334_move_repair_survives_restart](migrations/0334_move_repair_survives_restart.sql) — local: the move back to the cloud repairs once per lock, even across a restart (sync_barrier_requeue p_last, compare's repaired, every unlock clears it)
- [0335_push_on_the_pcs_clock](migrations/0335_push_on_the_pcs_clock.sql) — cloud: apply_sync_batch reads the shop PC's clock (sent_at), and a synced step is judged late for its push on that clock
- [0336_daily_check_while_log_copies](migrations/0336_daily_check_while_log_copies.sql) — local: the daily check runs without the Log while it is copied again (replaces 0331's none); a copy ending during it is a quiet retry
- [0337_cancel_ticket](migrations/0337_cancel_ticket.sql) — both: printer.print_cancelled and reservation_order.is_cancel_printed; a dish cancelled after it printed prints a "cancelled" ticket; set_print_cancelled (CANCEL TICKET RULE)
- [0338_paid_online_try_holds_hybrid_bill](migrations/0338_paid_online_try_holds_hybrid_bill.sql) — cloud: start_online_payment counts a hybrid bill's tries already paid that the cloud's bill does not show yet, so the bill is never paid twice online (ONLINE PAYMENT GATEWAY RULE point 7)
- [0339_pay_online_window_shows_pending](migrations/0339_pay_online_window_shows_pending.sql) — cloud: fn_bill_online_amounts; the Pay online window shows what is pending and exactly what Pay charges (get_my_bill's pay_amounts); a payment the cloud put on a bill or debt before a move to the shop PC no longer counts as on its way (start_online_payment, start_debt_payment)
- [0340_give_back_cloud_first](migrations/0340_give_back_cloud_first.sql) — cloud: give_back_online_payment_server answers the payment's amount, currency and provider, so the shop PC marks the cloud first and records the drawer after it (audit #8)
- [0341_invoice_fix_up_when_paid_in_advance](migrations/0341_invoice_fix_up_when_paid_in_advance.sql) — both: correct_batch and set_discount no longer refuse a fix that raises an invoice paid above its total; the table rule (trg_invoice_paid_above_total) is the only check (audit #20)
- [0342_online_payment_provider_step](migrations/0342_online_payment_provider_step.sql) — cloud: fn_online_payment_step; an online payment rounds only the amount charged, down to the provider's step; my_total and Pay mine are exact (get_my_bill, fn_bill_online_amounts, start_online_payment, start_debt_payment)
- [0343_move_waits_for_late_online_payment](migrations/0343_move_waits_for_late_online_payment.sql) — cloud: switch_step('finish_to_cloud') refuses with PAYMENTS_IN_PROGRESS while an online payment is on its way to a bill, its waiting tries locked first, so a payment the sweep confirms during the move still reaches its bill (audit #21)
- [0344_online_payment_taken_for_good](migrations/0344_online_payment_taken_for_good.sql) — local: online_payment_taken keeps every online payment the shop PC took, for good, and apply_online_payment and apply_online_debt_payment answer from it, so a payment listed again after an outage longer than the 2-day request key is never taken twice (audit #7)
- [0345_end_pageless_online_payment](migrations/0345_end_pageless_online_payment.sql) — cloud: wake_payment_sweep marks failed every online payment try with no page over a minute old, which can never get one, so the customer's bill no longer shows it waiting for ever and its Try again never asks the provider (after audit #1)
- [0346_removed_product_has_no_stock](migrations/0346_removed_product_has_no_stock.sql) — REMOVED PRODUCT RULE: a product is removed only with nothing left in stock (PRODUCT_HAS_STOCK, a guard on the product table), and nothing puts stock back on a removed one (PRODUCT_REMOVED, fn_product_apply_item_left; inventory audit #7)
- [0347_recount_batch_and_product_together](migrations/0347_recount_batch_and_product_together.sql) — both: the nightly recount fixes a batch and its product's total in one step, never by the batch's change (inventory audit #3)
- [0348_removed_supplier_fully_frozen](migrations/0348_removed_supplier_fully_frozen.sql) — both: nothing on a removed supplier's invoice changes, also when no money moves (SUPPLIER_REMOVED), and stock or an invoice past the number limit answers NUMBER_TOO_BIG (inventory audit #8)
- [0349_unit_cost_six_decimals](migrations/0349_unit_cost_six_decimals.sql) — both: UNIT COST RULE: the cost of one unit (product_finish.cost, cost_base, reservation_order.price_buy) keeps 6 decimals, every total still 3 (inventory audit #5)
- [0350_expired_stock_shown](migrations/0350_expired_stock_shown.sql) — both: list_stock says how many of a product's units left are expired (EXPIRED STOCK RULE, inventory audit #4)
- [0351_removed_supplier_row_frozen](migrations/0351_removed_supplier_row_frozen.sql) — both: a removed supplier's own row (name, email) never changes again (SUPPLIER_REMOVED, REMOVED SUPPLIER RULE)
- [0352_product_on_open_bill_stays](migrations/0352_product_on_open_bill_stays.sql) — both: a product sold from stock is not removed while it is on an open bill (PRODUCT_ON_OPEN_BILL, REMOVED PRODUCT RULE)
- [0353_low_stock_limit](migrations/0353_low_stock_limit.sql) — both: LOW STOCK RULE: product.low_stock_limit, set per product by set_low_stock_limit, marks it Low at that many left
- [0354_read_owed](migrations/0354_read_owed.sql) — both: read_owed, what the business owes its suppliers (and how much is late) and what customers owe it, for the Dashboard
- [0355_insights](migrations/0355_insights.sql) — both: the advanced_reports permission (access_list 23), fn_occasions and the five Insights reads: insight_forecast, insight_suppliers, insight_waste, insight_profit, insight_busy_hours (ADVANCED REPORTS RULE, INSIGHT FORECAST RULE, INSIGHT OCCASION RULE)
- [0356_insights_shopping_list](migrations/0356_insights_shopping_list.sql) — both: insight_shopping_list, the Insights shopping list grouped by cheapest supplier (ADVANCED REPORTS RULE)
- [0357_menu_makes_prepared](migrations/0357_menu_makes_prepared.sql) — both: MENU MAKES PREPARED RULE: create_product has no p_is_prepared; every product the Menu adds is made by the business, a bought one comes in on a supplier's paper
- [0358_owed_suppliers_never_below_zero](migrations/0358_owed_suppliers_never_below_zero.sql) — both: what is owed to suppliers in all (read_owed, list_suppliers) counts a supplier who owes the business as 0, never taken off the others
- [0359_no_account_change_while_paying](migrations/0359_no_account_change_while_paying.sql) — cloud: another payment account (settings, or test to live) is refused while a customer still pays into the old one (save_payment_gateway takes the business lock; trg_payment_gateway_not_while_paying: PAYMENTS_IN_PROGRESS) (ONLINE PAYMENT GATEWAY RULE point 2)
- [0360_sweep_asks_fairly](migrations/0360_sweep_asks_fairly.sql) — cloud: customer_online_payment.asked_at; the payment sweep's list takes the tries never asked first, then the ones asked longest ago, and marks them asked; every 10 minutes after the first hour counted from the last ask (fn_online_payment_due); no "final": the sweep records "failed" at once (ONLINE PAYMENT GATEWAY RULE point 9)
- [0361_payment_page_under_bill_lock](migrations/0361_payment_page_under_bill_lock.sql) — cloud: set_online_payment_ref locks the try, then its bill; trg_online_payment_ref_in_time refuses a bill's try its page once the bill's money no longer covers it (PAYMENT_TRY_FAILED), so two people at one table never both pay the same money (ONLINE PAYMENT GATEWAY RULE point 7)
- [0362_stock_left_from_batches](migrations/0362_stock_left_from_batches.sql) — both: list_stock reads what is left and Low from the batches, never the product.item_left cache, so a drifted cache cannot make the Inventory row disagree with itself (replaced by 0368)
- [0363_delete_batch_checks_first](migrations/0363_delete_batch_checks_first.sql) — both: delete_unused_batch checks first and refuses a batch stock already moved from with BATCH_HAS_MOVEMENTS before the delete; a batch nothing was taken from deletes as before
- [0364_return_same_line_twice](migrations/0364_return_same_line_twice.sql) — both: return_items adds the same line twice in one return into one quantity first, so typing the phone once per unit returns both instead of refusing the whole return NOT_FOUND
- [0365_unit_pending_cloud](migrations/0365_unit_pending_cloud.sql) — cloud: waiting online lines of gram/millilitre products scaled to kilo/litre (quantity /1000, shown price ×1000) before the products change unit (UNIT RULE)
- [0366_unit_piece_kilo_litre](migrations/0366_unit_piece_kilo_litre.sql) — both: UNIT RULE: the units are piece, kilo and litre only; portion/tray products become piece, gram/millilitre become kilo/litre with quantities and prices scaled; create_product, update_product and fn_receive_lines refuse the dead units; piece quantities are whole numbers in the database (fn_quantity_whole_piece)
- [0367_unit_pending_whole_cloud](migrations/0367_unit_pending_whole_cloud.sql) — cloud: a pending online line of a piece product refuses a fractional quantity (UNIT RULE)
- [0368_stock_left_from_product](migrations/0368_stock_left_from_product.sql) — both: list_stock reads what is left and Low from product.item_left again; its trigger keeps it equal to the batches' sum, so adding them up again (0362) was for nothing
- [0369_sweep_gives_back_unasked](migrations/0369_sweep_gives_back_unasked.sql) — cloud: release_waiting_online_payments; the payment sweep gives back the tries its run never reached, so the next run asks them first (ONLINE PAYMENT GATEWAY RULE point 9)
- [0370_payment_keeps_its_account](migrations/0370_payment_keeps_its_account.sql) — cloud: customer_online_payment keeps the account each try is paid into (gateway_settings, gateway_secret_id, gateway_is_test_mode; fn_online_payment_account); another account gets its own Vault secret (fn_payment_gateway_own_secret); the hour's block on another account (fn_payment_gateway_not_while_paying, 0359) removed
- [0371_stock_only_from_an_invoice](migrations/0371_stock_only_from_an_invoice.sql) — both: no new batch is made here ('production'); receive_stock and the batch guard (fn_product_finish_not_prepared) refuse it with BATCH_NEEDS_INVOICE; older 'production' batches stay (STOCK FROM AN INVOICE RULE)
- [0372_batch_source_removed](migrations/0372_batch_source_removed.sql) — both: product_finish.source, its CHECK and its type, and receive_stock's p_source are removed (owner, 2026-12-19); whether a batch was bought is whether it has its invoice, and every function and trigger that read source reads id_invoice
- [0373_sync_runs_name_checks](migrations/0373_sync_runs_name_checks.sql) — both: the sync account may run fn_name_valid and fn_description_ok, so the cloud's table rules accept a hybrid shop PC's pushed menu and product rows (SYNC PUSH SESSION RULE)
- [0374_same_new_product_one_product](migrations/0374_same_new_product_one_product.sql) — both: fn_receive_lines saves the same new product typed on two lines of one paper (the same name, section and unit) as one product with two batches (INVOICE LINES RULE)
- [0375_new_shop_pc_takes_payments_again](migrations/0375_new_shop_pc_takes_payments_again.sql) — cloud: approve_local_server empties the taken mark of every paid online payment whose payment row never reached the cloud, so the PC approved now takes it again (ONLINE PAYMENT GATEWAY RULE point 8, NEW SHOP PC TAKES AGAIN)
- [0376_shop_pc_version_fields](migrations/0376_shop_pc_version_fields.sql) — both: business_sync.server_version and server_version_at, the version the active shop PC runs (only the cloud copy uses them)
- [0377_report_server_version](migrations/0377_report_server_version.sql) — cloud: report_server_version, the active shop PC reports its version in both modes
- [0378_admin_tables](migrations/0378_admin_tables.sql) — cloud: the admin app's six tables (admin_user, admin_action, admin_backup_run, admin_alert, admin_alert_email, admin_push_subscription), RLS on and no right for any login (ADMIN TABLE RULE)
- [0379_admin_login](migrations/0379_admin_login.sql) — cloud: the admin login (ADMIN LOGIN RULE): the first admin support@fasolya.com, fn_admin_login, and the admin functions for admins, alert addresses and devices
- [0380_admin_months](migrations/0380_admin_months.sql) — cloud: admin_add_month and admin_reverse_month, a month paid by hand (SUBSCRIPTION RULE point 9)
- [0381_admin_business_list](migrations/0381_admin_business_list.sql) — cloud: fn_admin_businesses, admin_list_businesses and admin_business_counts, the admin app's business list and overview
- [0382_admin_shop_pcs](migrations/0382_admin_shop_pcs.sql) — cloud: fn_shop_pc_health (moved out of get_local_server_status, unchanged) and admin_list_shop_pcs, the admin app's shop PC health table
- [0383_admin_backup_report](migrations/0383_admin_backup_report.sql) — cloud: admin_record_backup (the backup workflow's report) and admin_list_backups, the admin app's backup card
- [0384_admin_readouts](migrations/0384_admin_readouts.sql) — cloud: admin_business_detail, admin_list_errors, admin_error_rows, admin_list_actions, admin_list_alerts, admin_mark_alerts_seen: the admin app's other readouts
- [0385_admin_alert_job](migrations/0385_admin_alert_job.sql) — cloud: the admin alert job (fn_admin_find_alerts, check_admin_alerts every 5 minutes), the sender's admin_alert_batch and admin_alert_done; admin_alert's business rule lets a critical error be of no business (ADMIN ALERT RULE)
- [0386_admin_add_month_key_first](migrations/0386_admin_add_month_key_first.sql) — cloud: admin_add_month looks its request key up before it refuses anything, so a Try again whose month landed is never refused (REQUEST KEY RULE)
- [0387_error_log_received_at](migrations/0387_error_log_received_at.sql) — both: system_error_log.received_at, the moment a row reached this database (a shop PC's row on the cloud: when its push arrived); saved rows get their created_at
- [0388_admin_alerts_by_arrival](migrations/0388_admin_alerts_by_arrival.sql) — cloud: fn_admin_find_alerts finds critical errors by received_at, so a shop PC's error sent a day late is still alerted (ADMIN ALERT RULE point 6)
- [0389_error_log_time_indexes](migrations/0389_error_log_time_indexes.sql) — both: system_error_log's indexes on created_at, (id_business, created_at) and the critical rows' received_at, so the admin pages and the alert job never read the whole log
- [0390_admin_lists_twenty](migrations/0390_admin_lists_twenty.sql) — cloud: the admin app's five paged lists answer 20 rows a page (owner, 2026-12-20; TABLE READ RULE)
- [0391_admin_delete_admin](migrations/0391_admin_delete_admin.sql) — cloud: admin_user.deleted_at and admin_delete_admin; support@fasolya.com never switched off or deleted (admin_user_kept_check, ADMIN_KEPT); admin_list_admins says which admin is kept
- [0392_business_email_is_real](migrations/0392_business_email_is_real.sql) — both: business refuses a Face ID account's stand-in address as its email (business_email_real_check, NOT VALID)
- [0393_business_needs_a_mailbox](migrations/0393_business_needs_a_mailbox.sql) — cloud: register_business and request_email_change refuse a Face ID account's stand-in address: an owner always has an email of their own
- [0394_push_addresses](migrations/0394_push_addresses.sql) — cloud: notifications go only to a real push service's address (fn_push_address_ok; the three save functions and the three push tables), at most 10 devices a person (PUSH RULE point 9)
- [0395_order_flood](migrations/0395_order_flood.sql) — cloud: at most 3 takeaway and delivery orders of one customer waiting at a business, 10 sent in 30 minutes (TOO_MANY_ORDERS, ORDER FLOOD RULE); restore_cancelled_order takes the business lock
- [0396_error_flood](migrations/0396_error_flood.sql) — both: log_system_error keeps at most 20 errors of one customer in an hour, then one CUSTOMER_ERRORS_LIMIT row (ERROR FLOOD RULE); an index on a customer's errors by time
- [0397_login_guessing_on_the_shop_network](migrations/0397_login_guessing_on_the_shop_network.sql) — both: on a shop PC a username guessed 20 times in 15 minutes gets one try a minute except on a tablet that same person logged in on in the last 7 days (LOGIN_SLOWED, LOGIN TRY LIMIT RULE point 7); login_attempt.succeeded
- [0398_dns_call_count_fields](migrations/0398_dns_call_count_fields.sql) — both: business_sync.dns_calls and dns_calls_since, how many times the active shop PC asked for its DNS records this hour (at most 60: DNS CALL LIMIT RULE)
- [0399_dns_call_limit](migrations/0399_dns_call_limit.sql) — cloud: server_dns_name counts each call and refuses the 61st of one shop PC within an hour (DNS_LIMIT)
- [0400_login_knows_the_tablet](migrations/0400_login_knows_the_tablet.sql) — both: check_staff_password takes the tablet's own name (p_device, optional) and a shop PC keeps its fingerprint with a right login (login_attempt.device), so a tablet the router gave a new address is not slowed while its username is guessed (LOGIN TRY LIMIT RULE point 7)
- [0401_forecast_counts_once](migrations/0401_forecast_counts_once.sql) — both: fn_stock_forecast, the stock forecast counted once with work in step with the products; insight_forecast and insight_shopping_list read it, same answers (INSIGHT FORECAST RULE point 5)
- [0402_push_later](migrations/0402_push_later.sql) — cloud: a notification with a device to try later is not marked sent: push_outbox.sent_to and push_later note the devices that have it, and push_batch brings the row again with the others only
- [0403_push_new_first](migrations/0403_push_new_first.sql) — cloud: push_batch takes a notification never tried before one waiting for another try; push_later and push_outbox.sent_to take any number of devices; the admin's "push not sent" alert only for a row no device has yet
- [0404_push_no_answer_once_more](migrations/0404_push_no_answer_once_more.sql) — cloud: push_batch says whether a notification was taken before, so a device that gave no answer gets it once more only
- [0405_print_jobs_say_cancel_switch](migrations/0405_print_jobs_say_cancel_switch.sql) — both: fn_print_jobs says for each printer whether it prints cancellations, so the worker's own "Cancelled" ticket (a dish cancelled after its ticket printed but before it was marked) respects the switch
- [0406_sync_clock_back](migrations/0406_sync_clock_back.sql) — local: next_sync_batch, check_stale_sync_queue, sync_barrier_progress and sync_barrier_lock pull impossible future timestamps back to now() after a backward clock jump (w32tm /resync), so sync, stale alerts and SYNC BARRIER auto-unlock/cooldown never freeze
- [0407_finish_online_payment_lock](migrations/0407_finish_online_payment_lock.sql) — cloud: finish_online_payment acquires pg_advisory_xact_lock(p_id_business) before locking customer_online_payment, matching bill/debt writers and switch_step so concurrent payments cannot deadlock (40P01) or race with freeze_for_hybrid
- [0408_product_lock_sync_bypass](migrations/0408_product_lock_sync_bypass.sql) — both: restores the app.sync_push / fasolya_sync_apply bypass on trg_product_lock_fields (dropped in 0366) so synced product rows are never blocked by PRODUCT_LOCKED
- [0409_disconnect_local_server](migrations/0409_disconnect_local_server.sql) — cloud: disconnect_local_server, the owner disconnects the active shop PC in cloud mode (email login, Log row)
- [0410_log_download_until](migrations/0410_log_download_until.sql) — both: business_sync.log_download_until, saves the pre-hybrid cloud log_max_id when a shop PC starts its first copy so background Log download never skips old rows after new local Log rows sync up to the cloud (LOCAL START RULE step 5)
- [0411_move_cloud_counters_is_called](migrations/0411_move_cloud_counters_is_called.sql) — cloud: fn_move_cloud_counters also checks is_called so an unused sequence (e.g. fresh table at last_value = 1, is_called = false after a shop PC pushed id 1) advances instead of colliding with 23505 on the next cloud insert
- [0412_close_bill_pay_for](migrations/0412_close_bill_pay_for.sql) — both: close_bill takes p_pay_for (last, default NULL) and hands it to fn_take_payment so a closing payment typed on a stale balance is refused with BILL_CHANGED instead of turning the extra into a tip (TIP RULE, MONEY ONLY WITH A PAYMENT)
- [0413_push_batch_materialized](migrations/0413_push_batch_materialized.sql) — cloud: push_batch materializes its LIMIT p_limit FOR UPDATE SKIP LOCKED selection in WITH w AS MATERIALIZED before updating push_outbox.claimed_at so Nested Loop plans never claim more than p_limit rows
- [0414_refund_cap_debt_payment](migrations/0414_refund_cap_debt_payment.sql) — both: trg_reservation_transaction_refund_cap becomes a deferred AFTER INSERT constraint trigger covering negative payment, refund and debt_payment rows, so cancelling or lowering a debt payment or payment after a refund is refused with REFUND_MORE_THAN_PAID
- [0415_correction_same_currency_change](migrations/0415_correction_same_currency_change.sql) — both: correct_transaction keeps any change row in the copy's new currency cancelled instead of re-inserting same-currency change, and trg_reservation_transaction_change_cash refuses same-currency change rows (CHANGE GIVEN BACK RULE)
- [0416_close_bill_settled_extras](migrations/0416_close_bill_settled_extras.sql) — both: close_bill refuses with BILL_ALREADY_PAID when v_left <= 0 and p_settle_way = 'payment' or any tip / change / payment field is sent without p_amount > 0
- [0417_rounding_cap_guards](migrations/0417_rounding_cap_guards.sql) — both: cent-step rounding caps skip the base currency (rate = 1) and require left > 0 and amount >= 0.01 (fill_base triggers, record_debt_payment); fn_take_payment keep-the-change keeps exact 3-decimal base totals (CENT STEP RULE)
- [0418_exact_cent_conversion](migrations/0418_exact_cent_conversion.sql) — both: fn_refund_money and fn_take_payment remove the -0.0005 base offset and compute ceil(round(target / rate, 8) * 100) / 100 so strong-base refunds and keep-the-change in weak currencies never underpay or shift sales into tips (CENT STEP RULE)
- [0419_exchange_rate_upper_bound](migrations/0419_exchange_rate_upper_bound.sql) — both: set_exchange_rate refuses rates above 10^12 with NUMBER_TOO_BIG instead of overflowing NUMERIC(30,15) with raw 22003
- [0420_cent_step_rounded_down](migrations/0420_cent_step_rounded_down.sql) — both: fn_refund_money and fn_take_payment step down by 0.01 when fn_to_base overshoots the target and one cent less already rounds to the target, keeping strong/medium-currency conversions aligned with fill_base rounding caps without shifting weak currencies (CENT STEP RULE)
- [0421_zero_base_money_guard](migrations/0421_zero_base_money_guard.sql) — both: makes base_sign_check symmetric on all four money tables so legacy zero-base rows can be reversed, and refuses any new non-zero money entry that converts to 0.000 in base (or invoice) currency with INVALID_VALUE (ROUNDING RULE)
- [0422_negative_tips_guard](migrations/0422_negative_tips_guard.sql) — both: trg_business_summary_no_negative_tips and correct_transaction block any drop further below 0 (NEW.tips < OLD.tips) and fn_business_summary_no_negative_tips lets app.reconcile = 'on' write negative true tips (TIP RULE)
- [0423_overpayment_type](migrations/0423_overpayment_type.sql) — both: adds 'overpayment' to public.reservation_transaction_type enum
- [0424_overpayment_on_reservation](migrations/0424_overpayment_on_reservation.sql) — both: supports type = 'overpayment' on reservation_transaction (amount_sign_check, cash balance in triggers/reconcile/snapshots, fill_base refund snap, refund_cap overpayment guard, correct/cancel guards) and adds list_overpaid_bills + refund_overpayment RPCs
- [0425_overpayment_online_cloud](migrations/0425_overpayment_online_cloud.sql) — cloud: finish_online_payment records late online bill and debt payments directly on reservation_transaction as type = 'overpayment'
- [0426_overpayment_online_local](migrations/0426_overpayment_online_local.sql) — local: apply_online_payment and apply_online_debt_payment record late online bill and debt payments directly on local reservation_transaction as type = 'overpayment'
- [0427_overpaid_bills_ignore_reversals](migrations/0427_overpaid_bills_ignore_reversals.sql) — both: list_overpaid_bills excludes cancellation reversal rows when choosing paid_at and note
- [0428_debt_overpayment_customer_check_cloud](migrations/0428_debt_overpayment_customer_check_cloud.sql) — cloud: finish_online_payment verifies business_customer exists before inserting a debt overpayment and includes customer name in its note
- [0429_debt_overpayment_customer_check_local](migrations/0429_debt_overpayment_customer_check_local.sql) — local: apply_online_debt_payment verifies business_customer exists before inserting a debt overpayment and includes customer name in its note
- [0430_refund_one_to_one_currency](migrations/0430_refund_one_to_one_currency.sql) — both: fn_refund_money and refund_overpayment keep the exact base amount for 1:1 non-base currencies (exchange_rate = 1), matching fn_take_payment and fill_base (CENT STEP RULE, REFUND CURRENCY RULE)
- [0431_close_bill_settled_debt_write_off](migrations/0431_close_bill_settled_debt_write_off.sql) — both: close_bill refuses stale 'debt', 'write_off', 'split' or debt customer/request inputs when nothing is left to pay (v_left <= 0) with BILL_ALREADY_PAID, preventing silent drops or unconfirmed cash refunds on overpaid bills (CLOSED BILL BALANCE RULE)
- [0432_cancelled_debt_hidden_customer](migrations/0432_cancelled_debt_hidden_customer.sql) — cloud: list_my_debts, list_my_visits, answer_debt and start_debt_payment exclude reversed/moved debt rows (id_reversed_transaction = t.id) so cancelled debts never appear or remain answerable/payable in the customer app (DEBT CONFIRMATION RULE)
- [0433_invoice_write_off_cent_step_and_overflow_guards](migrations/0433_invoice_write_off_cent_step_and_overflow_guards.sql) — both: extends the foreign-currency cent-step cap in fn_invoice_transaction_fill_base to write_off (skipping equal-rate pairs), guards post-conversion amounts with fn_check_amount in all four fill_base triggers, and caps cumulative reservation totals/profits in fn_reservation_apply_line (CENT STEP RULE, NUMBER LIMIT RULE)
- [0434_reconcile_fix_reset_flag](migrations/0434_reconcile_fix_reset_flag.sql) — both: fn_reconcile_fix always resets app.reconcile before returning so negative-balance, negative-tips and other trigger guards stay enforced for the rest of the transaction (RECOUNT UNDER LOCK RULE)
- [0435_online_payment_ref_lock_and_overpaid_status](migrations/0435_online_payment_ref_lock_and_overpaid_status.sql) — cloud: set_online_payment_ref acquires pg_advisory_xact_lock(p_id_business) first (matching finish_online_payment, 0407), and finish_online_payment / my_online_payment return overpaid (boolean) so the customer app warns when a paid try landed as an overpayment (ONLINE PAYMENT GATEWAY RULE)
- [0436_money_rounding_and_supplier_refund_guards](migrations/0436_money_rounding_and_supplier_refund_guards.sql) — both: skips cross-currency rounding snaps when nothing is left to pay on a bill or debt (fn_take_payment, record_debt_payment, fn_reservation_transaction_fill_base, fn_reservation_transaction_overpay_debt), caps supplier refunds and cancelled payments against actual money paid excluding write_off (fn_invoice_transaction_overpay), and adds the symmetric foreign-currency 1-cent rounding cap for supplier refunds (fn_invoice_transaction_fill_base) (CENT STEP RULE, CHANGE CURRENCY RULE, INVOICE SETTLEMENT RULE)
- [0437_wrong_rate_debt_payment_and_refund_revalue](migrations/0437_wrong_rate_debt_payment_and_refund_revalue.sql) — both: correct_transaction(..., p_revalue => true) splits overpaid debt_payment revaluations into an immediate refunded overpayment and writes off cash-change loss (or shortfall with 'write_off') as debt_write_off so debt never inflates above what was owed; fn_reservation_transaction_refund_cap allows same-amount foreign refund copies revalued at today's rate when net money was >= 0 before the rate jump (WRONG RATE CORRECTION RULE)
- [0438_remove_legacy_late_online_payments_cloud](migrations/0438_remove_legacy_late_online_payments_cloud.sql) — cloud: migrates any stranded pre-0424 paid online payments onto reservation_transaction (type = 'overpayment') or clears hybrid taken_at for local apply, then drops the legacy cloud RPCs (list_late_online_payments, list_late_online_payments_server, give_back_online_payment, give_back_online_payment_server, fn_late_online_payments, fn_give_back_online_payment) (ONLINE PAYMENT GATEWAY RULE)
- [0439_remove_legacy_late_online_payments_local](migrations/0439_remove_legacy_late_online_payments_local.sql) — local: clears any unapplied pre-0426 online_payment_taken / request_key rows and drops legacy record_online_payment_given_back (ONLINE PAYMENT GATEWAY RULE)
- [0440_remove_dead_legacy_rpcs_cloud](migrations/0440_remove_dead_legacy_rpcs_cloud.sql) — cloud: drops dead legacy RPCs (read_bill_joins, find_or_create_app_business_customer, fn_menu_photo, get_sync_checksum), drops legacy storage policy products_read_menu, and generalizes set_online_payment_ref error wording
- [0441_remove_dead_legacy_rpcs_local](migrations/0441_remove_dead_legacy_rpcs_local.sql) — local: drops dead legacy local RPCs (remove_app_line_after_cancel, list_removed_app_order_lines, start_sync_comparison, finish_sync_comparison, sync_barrier_compare, sync_barrier_requeue, fn_sync_compare_columns) and stops sync_barrier_progress from returning unused tables
- [0442_remove_dead_legacy_rpcs_both](migrations/0442_remove_dead_legacy_rpcs_both.sql) — both: drops dead shared helpers (fn_business_has_records, fn_jsonb_trim_scale, fn_sync_checksum) and revokes unused fasolya_local_server EXECUTE grants on nightly-job helpers (fn_reconcile_find, fn_reconcile_fix, make_monthly_snapshots, cleanup_request_keys, cleanup_login_attempts)
- [0443_no_approve_online_order_during_move](migrations/0443_no_approve_online_order_during_move.sql) — cloud: set_pending_order_status refuses 'approved' items with SYNC_LOCKDOWN while business_sync.switch_requested_to is set (SYNC BARRIER, Approval order step 2)
- [0444_tip_payout_payment_method](migrations/0444_tip_payout_payment_method.sql) — both: adds payment_method (NOT NULL DEFAULT 'cash') and add_take_money_method_check to add_take_money, copies payment_method on reversal, limits business_summary.balance (trigger, reconcile, snapshots) to cash rows only, and accepts p_payment_method on record_add_take_money (last, DEFAULT 'cash') so card/transfer tip payouts lower tips without touching the cash drawer (PAYMENT METHOD RULE, TIP RULE)
- [0445_daily_job_clock_back](migrations/0445_daily_job_clock_back.sql) — both: run_daily_jobs clamps a future daily_job_run.last_day back to v_yesterday - 1 after a backward clock jump so nightly recounts and monthly snapshots never stall until real time catches up (MISSED NIGHT RULE)
- [0446_correct_batch_expiry_date](migrations/0446_correct_batch_expiry_date.sql) — both: adds fn_product_finish_expiry_range guard triggers (2000–2199, skipping sync pushes and unchanged expiry_date), extends correct_batch to set/clear expiry_date (p_expiry_date, p_set_expiry, default false) and validates expiry_date in correct_batch, receive_stock and fn_receive_lines (EXPIRY_INVALID), and blocks expiry-only edits on removed suppliers' invoices (trg_product_finish_supplier_removed_update)
- [0447_correct_transaction_change](migrations/0447_correct_transaction_change.sql) — both: extends correct_transaction with optional p_change_amount and p_change_id_currency (DEFAULT NULL) so cash change linked to a payment or debt_payment can be edited, added, replaced or cleared (0 = drop change, allowing cash → card/transfer) in the same correction; aligns fn_reservation_transaction_change_cash (same-currency edited change keeps its original rate, CORRECTION RATE RULE) and fn_reservation_transaction_fill_base (1-cent CHANGE CURRENCY RULE snapping on edited change copies)
