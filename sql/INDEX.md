# SQL index

`sql/` is the source of truth for the database. Rules and change order: see [CLAUDE.md](../CLAUDE.md) section 4.

Start a new file by copying the `_template.sql` in the same folder.

## Tables (`tables/`)

Add one line per table under its group (the groups of the design notes list WHERE EACH TABLE
EXISTS), the same group as its `EXISTS ON` line: `- [table_name](tables/table_name.sql) — what it stores`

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
- [product_finish](tables/product_finish.sql) — stock batches (bought or made), with what is left
- [reservation](tables/reservation.sql) — bills; totals, paid and closed are caches
- [reservation_discount](tables/reservation_discount.sql) — the one discount on a bill
- [business_customer](tables/business_customer.sql) — people the business gives credit to, and what they owe
- [reservation_order](tables/reservation_order.sql) — bill lines; prices set by the database; cancelled lines stay
- [product_finish_movement](tables/product_finish_movement.sql) — every unit that leaves a batch, and why (append-only)
- [reservation_transaction](tables/reservation_transaction.sql) — every money event on a bill (append-only)
- [expenditure](tables/expenditure.sql) — expenses that are not supplier invoices (append-only)
- [add_take_money](tables/add_take_money.sql) — cash put into or taken out of the drawer (append-only)
- [customer_order_tracking](tables/customer_order_tracking.sql) — approved delivery / takeaway orders and their current step
- [order_status](tables/order_status.sql) — each step of a delivery / takeaway order (append-only)
- [log](tables/log.sql) — the change history the owner sees (append-only, the audit log)

### Both, not synced

- [schema_migration](tables/schema_migration.sql) — the migrations this server has run or recorded as not for it
- [business_type](tables/business_type.sql) — the fixed list of business types (restaurant, hotel, retailer, clinic)
- [access_list](tables/access_list.sql) — the fixed list of staff permissions, with their codes
- [business](tables/business.sql) — one row per business: slug, owner email, type, mode, time zone, closed
- [business_sync](tables/business_sync.sql) — a business's sync and mode-switch state on this server
- [system_error_log](tables/system_error_log.sql) — the developer's error log (no login can read it)
- [daily_job_run](tables/daily_job_run.sql) — the last day the nightly check ran for a business on this server
- [request_key](tables/request_key.sql) — the random key of each saved tap, so "Try again" never saves twice

### Cloud only

- [customer](tables/customer.sql) — customer app accounts, shared by every business; erased on account deletion
- [customer_contact](tables/customer_contact.sql) — phones a customer saved (staff never read them)
- [customer_location](tables/customer_location.sql) — addresses a customer saved (staff never read them)
- [join_table](tables/join_table.sql) — customers who joined a bill by its QR code; kept forever as debt proof
- [reservation_order_pending](tables/reservation_order_pending.sql) — app orders and gift wishes waiting for staff
- [customer_chat](tables/customer_chat.sql) — one-to-one chats between seated customers; deleted when either leaves
- [customer_chat_message](tables/customer_chat_message.sql) — the messages of a chat
- [customer_block](tables/customer_block.sql) — who blocked whom from chat, in every restaurant
- [staff_push_subscription](tables/staff_push_subscription.sql) — where to send push notifications to staff devices
- [customer_push_subscription](tables/customer_push_subscription.sql) — where to send push notifications to customer devices

### Local only

- [sync_queue](tables/sync_queue.sql) — hybrid: every change to a synced table, in order, waiting to be pushed to the cloud

## RPC / stored functions (`rpc/`)

Add one line per function: `- [function_name](rpc/function_name.sql) — what it does`

- [fn_raise](rpc/fn_raise.sql) — raises a coded business error (DETAIL {code, table, id})
- [fn_block_on_lockdown](rpc/fn_block_on_lockdown.sql) — the business lock, then refuses writes on a closed, locked or replaced business
- [fn_staff_login](rpc/fn_staff_login.sql) — first step of every staff function: login, business lock, still active, permission
- [fn_customer_login](rpc/fn_customer_login.sql) — first step of every customer function: the customer is auth.uid()
- [fn_business_today](rpc/fn_business_today.sql) — today in the business's own time zone
- [fn_to_base](rpc/fn_to_base.sql) — another currency → base, exact decimals, half away from zero
- [fn_from_base](rpc/fn_from_base.sql) — base → another currency
- [fn_current_rate](rpc/fn_current_rate.sql) — the one rate lookup (1 for the base currency)
- [discount_applied](rpc/discount_applied.sql) — a total after its one discount
- [fn_log](rpc/fn_log.sql) — writes one change-history row
- [fn_request_key_begin](rpc/fn_request_key_begin.sql) — records a tap's request key, or returns the first try's result
- [fn_request_key_finish](rpc/fn_request_key_finish.sql) — saves a function's result on its request key
- [fn_bill_open_debt](rpc/fn_bill_open_debt.sql) — what a customer still owes on one bill
- [log_system_error](rpc/log_system_error.sql) — writes one developer error-log row, numbered without gaps

## Trigger functions (`triggers/`)

_None yet._ Add one line per trigger function: `- [fn_name](triggers/fn_name.sql) — which table, when it fires, what it does`

## Migrations (`migrations/`)

Numbered update steps, run in order, never edited once run. Each starts with a comment: what it
changes, why, which `sql/` files it matches, and where it runs (`RUNS ON: both | cloud | local`).

Add one line per migration: `- [0001_what_changed](migrations/0001_what_changed.sql) — what it changes`

- [0001_roles_privileges_auth](migrations/0001_roles_privileges_auth.sql) — both: roles, no rights for logins by default, pgcrypto, auth.uid()/auth.jwt() on the local server, schema_migration
- [0002_enum_types](migrations/0002_enum_types.sql) — both: every enum type
- [0003_shared_unsynced_tables](migrations/0003_shared_unsynced_tables.sql) — both: business_type and access_list (seeded), business, business_sync, system_error_log, daily_job_run, request_key
- [0004_synced_tables](migrations/0004_synced_tables.sql) — both: the 36 synced tables, RLS on, SELECT for logins (staff without password_hash), DELETE only on the may-be-hard-deleted tables
- [0005_cloud_only_tables](migrations/0005_cloud_only_tables.sql) — cloud: customers, contacts, locations, joins, waiting app orders, chat, blocks, push subscriptions
- [0006_local_only_tables](migrations/0006_local_only_tables.sql) — local: sync_queue
- [0007_helper_functions](migrations/0007_helper_functions.sql) — both: the internal helpers every function and trigger uses
