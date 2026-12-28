# The shop PC's server program (`shop-pc/server/`)

The program on the shop's computer (CLAUDE.md section 2, Local server jobs). It is Node.js beside PostgreSQL; the
installer (`shop-pc/installer/`, built 2026-12-01) puts both into one file the owner runs once, and new versions then
arrive by themselves (Updates, below).

## Where each file is (owner, 2026-12-06)

`src/` is grouped by job; each test sits beside the file it tests.

| Folder | What is in it |
|---|---|
| `main.ts` | starts the program. It never moves: the launcher on every installed PC starts exactly `src/main.ts` in each version's folder (`shop-pc/installer/run.mjs`), and the launcher is never replaced by an update |
| `start/` | from install to work: config, lifecycle, pairing, the first copy (download), starting again (fresh), the database login (setup) |
| `database/` | the local PostgreSQL: connections (db), the catalog (schema), migrations, the hourly jobs, keeping PostgreSQL running and up to date on Windows |
| `tablets/` | what the tablets talk to: the web server, table reads (rest), function calls (rpc), cloud mode (proxy), the app's files (static), live updates, logins (jwt, key, staff-now), the guard, the calls passed to the cloud |
| `cloud/` | talking to the cloud: the connection, sync, the error log, app orders, bill requests, online payments, debts, push, photos |
| `printing/` | the print worker, the printers, the ticket, the bill and receipt (bill.ts), the business's time zone |
| `network/` | the secure address (https), the network card, emergency mode, the program's port |
| `computer/` | the PC itself: never asleep (awake), the right time (clock) |
| `updates/` | new versions: checking, downloading, the signed list (releases) |
| `business-types/` | what differs by business type, one file per type (`restaurant.ts`: the words on its tickets); nothing else in the program names a type |
| `tests/` | tests of the whole program (server, a new shop PC, hybrid) and their helper |

Why: about 40 files side by side made it slow to find where a job lives. Example: the printing code was spread between
`print.ts`, `printers.ts`, `ticket.ts` and `zone.ts` among 36 others; now it is one folder.

## What it does today (hybrid mode)

(Built: 2026-11-29 reads, calls, logins and live updates; 2026-11-30 app orders, pairing, the first copy and the sync
worker.)

It answers the same paths a Supabase project answers, so the staff app's Supabase adapter works unchanged on the shop
PC. Only the address changes (`apps/staff/services.container.ts`, `apps/staff/app/local-address.ts`).
Why: one adapter for the cloud and the shop PC means a screen never behaves differently in the shop. Example: a new
filter on the Bills screen works on both at once, with no second adapter to forget.

| Path | What it does | File |
|---|---|---|
| `POST /functions/v1/staff-login` | The POS login. `check_staff_password` runs as `fasolya_login` with the tablet's own address (LOGIN TRY LIMIT RULE; a username guessed from many addresses is slowed down too, except on tablets that person uses, known by their address or by the name their browser sends as `device`: point 7, 0397, 0400). The answer is a 12-hour login signed with the local key (LOCAL LOGIN RULE, TOKEN SIGNING RULE). Only this PC's own business may log in; a login with no link name is for it (the staff app on this PC's address sends none, owner 2026-12-05), and a cloud business's PC puts its own in before passing the login on to the cloud. | `server.ts`, `proxy.ts`, `key.ts` |
| `GET /rest/v1/<table>` | A table read: columns, a column as text (`rate::text`, the only cast: an exchange rate keeps every digit, where a JSON number loses them past about 16, and the Close window rounds a payment as the database does), joined rows by foreign key, the filters `eq neq gt gte lt lte like ilike is in not or`, `order`, `limit`, `offset`, a count and a single row. At most 100 rows. A limit above 100 is refused, and a read with no limit is refused when the table holds more, so nothing is shortened in silence. The rows joined to them are held too: at most 100 in a joined list (more are refused), no list inside a list, 2 lists and 50 things asked for in one read. Why: the business is one row, so a login asking for it with all its bills and all their lines filled the PC's memory and stopped every tablet. It runs as the staff member's login, so RLS limits it to their business. Refused with `SHOP_PC_NOT_READY` (409) before the PC finishes its copy, along with `/storage/v1/*` and `/orders/v1/conflicts`. | `rest.ts`, `schema.ts`, `server.ts` |
| `POST /rest/v1/rpc/<function>` | A function call, for every function the database grants to staff logins (`authenticated`), run as the staff member's login. Inputs are named and cast to the catalog's types; the answer is shaped like Supabase's. A failed call is written to the developer's error log afterwards, in its own transaction, without passwords, tokens, chat text, phones, emails, addresses or what was typed in a search (WHO LOGS A FAILED ACTION). | `rpc.ts`, `schema.ts`, `errorlog.ts` |
| `/realtime/v1/websocket` | Live updates: Supabase Realtime's protocol (2.0.0), so the app's `postgres_changes` subscriptions work unchanged. One LISTEN connection hears the database's wake-up, which names the business, table and change of every write (`fn_sync_enqueue`, 0156). Each change goes only to tablets logged in to that business, and carries no row: the screen reads again through RLS. A channel may join before its login arrives; it hears nothing until then and is closed after 10 seconds without one. After the LISTEN connection is lost, every screen reads again; so does a tablet whose own connection was lost and came back (`shared/services/supabase/live.ts`). A person switched off or removed is cut off at once (below). | `live.ts` |
| `GET /rest/v1/reservation_order_pending`, `GET /rest/v1/customer` | The two tables the staff app reads that exist only on the cloud (the waiting app orders, the customers' nicknames). Passed on to the cloud with this PC's device token, for this business only, with the cloud staff policies' own limits: no `online_orders` permission → no rows; a wish nobody gifted stays hidden; only the dish, the bill and its table may be joined. | `orders.ts`, `cloud.ts` |
| `POST /rest/v1/rpc/approve_online_order_cloud` | Approving or rejecting an app order, as the tablet asks in cloud mode. The PC does the hybrid steps itself (sql/RULES.md, Approval order), the cloud first (owner, 2026-12-07): it reads the order from the cloud, holds a per-product in-process lock (`withProducts`, sorted by product id so unrelated products never wait and multi-item calls never deadlock) across steps 1–3 so local `send_order`, `set_product_price`, `update_product`, and concurrent approvals on the same product(s) cannot steal the last unit mid-approval, tries `approve_online_order` here and undoes it (every check of the bill, nothing saved), tells the cloud with `set_pending_order_status` (refuses `'approved'` with `SYNC_LOCKDOWN` while a mode switch is in progress, 0443; rejecting/expiring stays allowed), and only then puts the dishes the cloud approved on a bill here. With no internet nothing goes on a bill (CLOUD_UNREACHABLE) and the order keeps waiting. A dish the customer cancelled at that same second never reaches the bill (CUSTOMER_CANCELLED), nor one that ran out of time (ORDER_EXPIRED). A reply the cloud gave but the PC never got is finished by the APPROVAL CHECK; a dish permanently refused by the bill (e.g. `INSUFFICIENT_STOCK` or `BILL_CLOSED`, never `SYNC_LOCKDOWN` or transient DB timeouts/deadlocks) stays as a conflict card for 12 hours without being retried, so returning stock never silently resurrects an old handled order. Only the lines still waiting are answered, whatever happened to the rest of the order; a takeaway's joins the bill its order's accepted lines are on while that bill is open and that order still "preparing", else a bill of its own (0225: a paid, closed bill takes no line; 0226: an order done or on the road never gets one more dish). One answer per order at a time. | `orders.ts`, `server.ts` |
| (no path) | One Realtime subscription on the cloud for the waiting orders: each change reaches this business's screens as a live update. After each reconnection the screens read again and the APPROVAL CHECK runs, as it does every 5 minutes. | `orders.ts` (`keepOrdersLive`) |
| `GET /setup/v1/status`, `POST /setup/v1/ask`, `POST /setup/v1/start-over` | Pairing, for the staff app's setup page (`apps/staff/app/setup/`): where this PC stands, a staff member asking for it with their own login (checked by the cloud's signing function, then `request_local_server` as that person; the password is never kept), and asking again after the owner said no. The status, and asking again, from another device need the login of a staff member still active (LOGIN_AGAIN otherwise): it names who asked, the network cards and how many changes never reached the cloud. On this computer it stays open, so the installer page works before anyone has logged in; every setup call is refused (OTHER_PAGE) unless it was sent to one of this PC's own names (localhost, 127.0.0.1, [::1], `*.localhost`, `<slug>.local.fasolya.com`, the announced `.local` name or the PC's address; each also with the one dot a name may end with, as the staff app takes it: a waiter's old bookmark `riva.local.fasolya.com.` got OTHER_PAGE on every button), and every one that changes something also when a browser says another page asks (its Origin is not the address it was sent to); "on this computer" means only a request from this computer sent to localhost. Why: any web page open on this PC asks from this computer too, and a page can point its own name at this PC after it loaded (DNS rebinding), so its Origin and address match; an ad on a news page could read the PC's network cards, pick its hidden WSL card and stop every tablet. On the plain emergency door, while that door is open, it stays open too. | `lifecycle.ts`, `pairing.ts`, `server.ts` |
| `POST /setup/v1/check` | **Check now** on the setup page: the PC asks the cloud whether the owner switched to it, and answers its status after that. Away from the PC, a staff login, as the status: it answers the status (who asked, the network cards, the unsent changes). Taps while one check runs share the next one. | `lifecycle.ts` (`check`) |
| `POST /setup/v1/sign-out` | **Sign out this PC** on the setup page: verifies the owner's username and password (locally via `check_staff_password` when `local_ready` so hybrid works offline; skipped on localhost when the business is already closed, refused `OWNER_ONLY` from tablets when closed), checks unsent changes (`UNSENT_CHANGES` unless `confirm: true`), stops all workers, wipes the local database, photos and `<data>/tls`, closes emergency and HTTPS listeners, and leaves the PC cleanly unpaired. | `lifecycle.ts`, `pairing.ts`, `server.ts`, `main.ts` |
| any other path | The staff app's built files. The PWA manifest and icons come from the business type's folder. Every file carries the security headers `<type>.fasolya.com` sends (CLAUDE.md section 2, SECURITY HEADERS RULE). Before the PC is ready, a page opens the setup page instead. | `static.ts` |

On start it runs the missing migrations meant for this server (`migrate.ts`), reads the catalog: every table, and every function
granted to staff logins.

## From install to work (`lifecycle.ts`)

1. **Its own secret.** Made from its key file and the moment its database was built, whenever it is needed, never saved; the
   cloud keeps only its fingerprint, which is the PC's id (`pairing.ts`, sql/RULES.md: SHOP PC SECRET RULE). Another computer
   with a staff login, with the id from the Log, or with a copy of the database, is another PC and gets nothing.
   **No file about the business:** at every start the PC reads its own database (a whole copy: hybrid, ready, also without
   internet; a half one; one that moved back to the cloud; one switched off), and the cloud says the rest. A cloud-mode PC
   started without internet shows the login and "no internet" until the cloud answers. (Replaced 2026-12-03, owner:
   `pairing.json`, `cloud-token` and `sync-token` in the data folder; left-over ones are deleted at start.)
2. **A staff member asks** on the setup page. The PC only waits; the business's current PC keeps working (SERVER APPROVAL RULE).
   A request whose answer never came may have been saved: the PC asks the cloud where it stands at once and then every minute until
   the cloud names it (`pairing.ts`). Why: the owner may have approved it already, while the PC still shows the login form.
3. **The owner approves** it from anywhere: Settings → General → Shop PC. From then on the cloud's signing function gives the
   PC its device token (reads and answers on the cloud) and its sync token (sends its changes), each for 24 hours, kept in
   memory only; the PC asks at every start and when fewer than 12 are left (`pairing.ts`, `check_local_server`). A try that fails is made again within a
   minute (`lifecycle.ts`); until then the cloud answers CLOUD_LOGIN_REFUSED ("reconnecting"). If the cloud refuses a
   token early (HTTP 401 / `PGRST301` / `PGRST303`, e.g. key rotation or expiry after sleep), `cloud.ts` (`createCloudReauth`)
   forces `pairing.renew(true)` right away (at most once per 30 seconds, shared across concurrent calls) and retries the
   refused call once so sync never stalls up to 12 hours. Why: after Monday off, Riva's
   PC was ready before her router; it waited 30 minutes, and Sara's 11:05 takeaway reached no tablet until 11:30. A PC
   switched off gets nothing more.
4. **The owner switches to the shop PC** (Settings → General → Shop PC), or the business is already hybrid (a replaced PC). The PC
   hears the switch live (owner, 2026-12-02): the cloud tells the business's own PC that its `business_sync` row changed (0204),
   and the PC asks once whether it is so. It asks again whenever its live connection comes back, when someone taps Check now,
   and every 30 minutes. Why: it asked every 15 seconds before, 173,000 requests a month per shop for a switch that happens
   once. Example: the owner taps Switch and the copy starts seconds later, as before, with nothing asked in between. The PC
   freezes the cloud, copies the whole business into its database with the triggers off, each page of 1000 rows saved on its
   own, moves every id counter past the copied rows, records itself as the server, tells the cloud, and only then takes logins
   (`download.ts`, `download_rows`, LOCAL START RULE). The old change history follows in the background, tried again every 5 minutes, from where
   it stopped, up to the pre-hybrid cutoff saved in `business_sync.log_download_until` (0410) so new local Log rows synced up meanwhile never make it skip old history, until it is done (then cleared to NULL): the business cannot move back to the cloud before. The copy runs as the
   database's owner, the installer's login, the only one that may turn the triggers off; a copy cut off (internet, restart)
   goes on where it stopped, asking each table only from the rows it already holds: after the last id it holds for a table keyed by
   its id (0329), so the last page of a big table is as fast as the first. The rows to bring are counted one table a call, each call
   may take up to 55 seconds on the cloud, and a start after the old change history is here asks the cloud nothing (2026-12-14). A field the cloud has and this PC's table
   does not, or a whole table it lacks, stops the copy (PC_OLDER) and saves that page nothing: the insert would drop it and still
   say the copy worked. The PC looks for the new version at once, its setup page offers Update now (Updates, below), and the copy goes on after it. A PC holding another business, or an
   older copy under another PC id, is refused (LOCAL_NOT_EMPTY): the owner empties it with "Start again on this PC". Its progress ("46% · 1,380 of 3,000 records") shows on the setup page and, through report_local_server every
   2 seconds, on the owner's Shop PC card on the cloud.
5. **Ready.** Logins and orders on the PC; the sync worker sends every change to the cloud in order, 200 at a time (halved
   only while the cloud, or this PC's 60-second wait on a weak line, runs out of time for a batch, then 200 again: SYNC BATCH RULE, TOO HEAVY FOR THE CLOUD'S TIME), woken by
   the database's own wake-up (`sync.ts`, SYNC BATCH RULE, RETRY RULE), also one that comes while it is busy (its report):
   the next round starts right after, never after the 30 seconds' sleep; app orders as above. A call that carries many rows (a
   batch, a page of the copy, the error rows) waits up to 60 seconds for the cloud, a call a tablet waits for 8 (`cloud.ts`:
   `bulk`; `cloud.test.ts` refuses one without it), so weak internet is slow, never stuck; stopping the PC drops a batch or
   error rows under way at once, and they go again at the next start. A batch the cloud saved but this PC could not mark sent
   (its database slow a moment) counts no row as refused: it goes again next round (SAVED THERE, NOT MARKED HERE), and the cloud
   skips the rows it already has, so a batch whose reply was lost never clashes with newer rows (SYNC POSITION RULE point 3, 0263). About every 30 seconds it tells
   the cloud how many changes still wait (count_unsent_sync_rows, report_local_server), so the owner's card shows them and
   warns when the PC falls silent or its changes stop arriving. With it, the oldest change is checked
   (check_stale_sync_queue): waiting 30 minutes writes the developer's SYNC_STUCK_ROWS warning, 1 hour a critical one, once
   each. A separate log worker (`logs.ts`) sends this PC's error rows to the cloud, oldest first, 200 at a time
   (next_system_errors, push_system_errors, mark_system_errors_synced: SYSTEM ERROR LOG SYNC RULE), so the developer sees
   them without logging into the PC; its own loop, so a stuck sync never holds back the rows that say why. It runs on
   a cloud business's shop PC too (owner, 2026-12-02), which has no sync but the same certificate. Once per start it also
   tells the cloud which version of our program it runs (report_server_version, 0377), so the admin app sees which shops are
   on an old version (owner, 2026-12-20); a PC run while developing has no version and reports none. A new or emptied PC's error
   numbers carry on after the old PC's (carry_on_system_errors, `errorlog.int.test.ts`), else the cloud would take its first
   errors for the old PC's.
   Nothing is counted against the cloud, daily or before the move (owner, 2026-12-19; SYNC HEALTH RULE): every change
   enters the queue in its own transaction (SYNC QUEUE GUARD, refused on every commit), so an empty queue means the cloud has
   everything. Why: a count that differed could only stop the move for a person to look, and sending the rows again never
   fixed it. (Replaced: once a day the row counts of every synced table, and before the move a count and a resend of a
   table that differed.)
   **Moving back to the cloud** (SYNC BARRIER): when the cloud says the owner asked (get_sync_position, within 30 seconds),
   the worker sends what waits while the restaurant works, locks the business once at most 100 changes wait and the oldest
   was never refused by the cloud (sync_barrier_lock, 0284: unpaid or refused, the restaurant keeps working and the move
   waits; the staff app shows "Orders pause…" once locked), sends the rest, and once nothing waits lets the cloud take over
   (switch_step 'finish_to_cloud'; refused with PAYMENTS_IN_PROGRESS while an online payment is on its way to a bill, 0343:
   the next round waits for it) and locks this PC's own copy for good (sync_barrier_end); no progress for 5 minutes unlocks
   (sync_barrier_progress), also without internet (only once the cloud may have taken over, its answer lost, does it stay
   locked). If the PC's clock was corrected backward (e.g. `w32tm /resync`), `next_sync_batch`, `check_stale_sync_queue`,
   `sync_barrier_progress` and `sync_barrier_lock` clamp impossible future timestamps back to `now()` (0406), and the sync,
   photo and copy-progress timers use `performance.now()`, so sync and lockdown never freeze. A move refused before 2026-12-19, when the copies were still counted, stays refused
   until the owner asks again (sync_barrier_lock). The owner's "Cancel the move" (cancel_move_to_cloud, 0285) reaches it
   with the position: it locks no more, and a lock already on comes off by its 5 minutes. Its
   progress goes to the owner's card (report_local_server) and to the staff screens here (the setup status's `move`).
   Moved, the PC carries on by itself in cloud mode (`lifecycle.ts`: carryOnForTheCloud; `pairing.ts`: `moved`): the work
   on its own copy stops first, then it prints from the cloud and passes requests on, at the same address. A ticket the
   printer took while the business was locked is remembered, so the cloud's worker only marks it, never prints it twice. A
   restart stays in cloud mode, and the old copy is never opened again, also when a new switch is asked for (then: step 7).
   Why: before, the PC stopped printing after the move; the next day's dishes were on the bills and never cooked.
   **The owner's new password from the cloud** (OWNER PASSWORD FROM THE CLOUD RULE): get_sync_position also answers a new
   shop PC password the owner set on the cloud; the worker puts it on the owner's row (apply_owner_pos_password: that row
   only, once, every owner device logged out) and tells the cloud (confirm_owner_pos_password). During the first copy
   (`download.ts`), local `business_sync.pos_reset_hash` and `pos_reset_at` are cleared so a reset waiting on the cloud
   before the copy is never mistaken for already applied.
6. **Switched off** (SERVER_REPLACED from any cloud call, or SERVER_NOT_ACTIVE when its login is renewed): the PC marks itself
   replaced in its database (mark_server_replaced, again at every look, so a database not up yet is closed a
   minute later), takes no more writes (ONE ACTIVE SERVER RULE), and stops asking the cloud for app orders, bill requests and
   online payments (`onStopWork`, also immediately when sync hears `SERVER_REPLACED`, when the business is closed, or when it is emptied to start again / sign out; 2026-12-14). It still takes staff logins and serves the app (`main.ts`: identity), only so staff read the UNSENT CHANGES
   screen: what people did here that never reached the cloud (list_unsent_changes), one card per bill, with Print list.
   Every save is refused by the database (SERVER_REPLACED).
**The hourly jobs** (hourly.ts; hybrid only, the cloud does its own): at every start and then every hour, as the cloud's own
   timer does for its businesses: `run_daily_jobs` (the nightly recount, the monthly figures, closed bills' tickets marked
   printed after 7 am; it knows what is due, so a night the PC was off is made up: MISSED NIGHT RULE, and a future
   `daily_job_run.last_day` is clamped back after a backward clock correction, 0445), `cleanup_sync_queue`
   (changes the cloud has had for 30 days), then the customers who deleted their account (`list_deleted_customers` from the
   cloud, `erase_customer_delivery_data` here: CUSTOMER ACCOUNT DELETION RULE). The first two steps use PostgreSQL's OS clock,
   so they wait until `clock.trusted()` is true (the cloud securely confirmed this PC's clock is within 5 minutes of real time,
   and `clock` wakes `hourly` as soon as it becomes trusted): a PC that boots ahead of real time before `w32tm /resync`
   finishes never freezes wrong or future monthly snapshots, stamps a future `last_day`, or wipes 30-day sync history early.
   Each step fails alone: without internet only the last one waits for the next hour (and once the clock was verified at start,
   recount and cleanup still run offline via `steady()` unless the OS clock drifts). Why: the functions were written and nothing
   called them. Example: Riva works in hybrid all October; on 1 November October's figures were never saved, so her year misses
   October. `hourly.test.ts` refuses a database function whose header says the local server calls it and that this program never calls.

**Printing** (print.ts, PRINT TICKET RULE): at once when an order line changes (also one that changes during a round), and every
   5 seconds (a PC that asks the cloud: every minute, and 5 seconds after a look that found something), the worker reads
   what waits (list_print_jobs: only dishes a printer prints, so a section with no printer never holds the others back;
   a closed bill's dishes are marked printed after 7 am, PRINTED BY 7 AM, 0201), draws one ticket per bill and per printer as a picture (ticket.ts: Arabic words, each dish's
   Arabic name, notes, customer numbers, gifts; as wide as that printer's paper, 80 or 58 mm, PRINTER RULE), as tall as its dishes need
   (drawn a band at a time, so a table's 80 dishes all print; a word wider than the paper, such as a note typed without spaces, goes on on the next line), and sends it as ESC/POS raster blocks of at most 256 rows,
   which every receipt printer takes (printers.ts: a network printer on port 9100, or a USB printer: /dev/usb/lp0 on Linux, usb-windows.ts on Windows), then marks the
   lines. The time on a ticket is in the business's own time zone (`zone.ts`: this PC's copy of the
   business, else the cloud), never the computer's setting: a mini-PC set to US time printed 09:05 on an order sent at 20:05.
   Each printer has 10 seconds for each piece of a ticket (a USB device is written without blocking: a printer out of paper
   once held a write forever; and it counts as printed only once the last piece was really taken, since closing earlier cut off
   the last dish's note). A network printer is asked first whether it is ready (DLE EOT 1; up to half a second): out of paper
   or its cover open, nothing is sent, since a ticket waiting on its way came out once for every try when the paper was
   refilled. After the ticket it is asked to answer once it got that far (GS r 1), and its answer counts as printed, as does
   closing the connection: some printers never close it, and printed the same order again every round.
   Each printer works through its own 20 oldest tickets a round at the same time as the others, and one that fails is not tried
   again until the next round; a bill is marked as soon as its own printers took it, never at the end of the round. Why: one after another, the kitchen's tickets waited behind a broken bar
   printer's, 10 seconds a ticket. A printer is known by its factory number (`net:00:11:62:aa:bb:cc`, `usb:04b8:0202:X5ZK001`; a USB printer without a serial
   number by its port, `usb:0416:5011-1-1.3`, always, so a second identical one changes nothing), never by its address: the
   number is checked at the address before every ticket, and a printer that moved is looked for on the whole network again, at
   most every 30 seconds. The Printers page (a staff member still active; Print test needs `manage_printers`) asks this PC which printers it reaches (`GET
   /printers/v1/found`: its own networks scanned on port 9100, /dev/usb/lp0-9 on Linux, Windows' own answer there, with the brand and model a printer
   tells) and makes one print its name in big letters (`POST /printers/v1/test` with `id`, `name`, `text`, `paper_mm`;
   PRINTER_NOT_REACHED, 502, when it does not take it). The bills printer (sql/RULES.md: BILL PRINT RULE, 0241) is
   worked in the same round: list_bill_prints (list_bill_prints_cloud in cloud mode) gives the bills asked for and the
   receipts of bills just closed, `bill.ts` draws each (the dishes with what they come to, the total, the discount, how it was
   paid, the debt with the customer's name, tips, what is left), and mark_bill_printed clears it after the printer took it. Their names, paper and sections are in the database, so nothing of it
   is on this PC.
**Push on the tablets** (push.ts, PUSH RULE point 8; hybrid): a tablet's "Notifications on this device" asks this PC
   save_push_subscription / remove_push_subscription as it would ask the cloud; the PC checks the login on its own
   database and passes it on for that staff member (save_push_subscription_server). The tablets get the push key too
   (apps/staff/services.container.ts).
**Ask for the bill** (bill-requests.ts, 0184, 0185; hybrid): a customer's ask in the app is kept on their seat on the
   cloud; the PC takes the asks (list_bill_requests: on a seat change, after each reconnection and every minute), lights
   each bill here (apply_bill_request) and marks them taken (mark_bill_requests_sent).
**Online payments** (online-payments.ts, 0300, 0301, 0426; hybrid; sql/RULES.md: ONLINE PAYMENT GATEWAY RULE points 8, 10, 12): a customer's
   payment confirmed on the cloud (ZainCash, FastPay, Qi Card) is taken by the PC (list_online_payments: when it starts and
   every 20 seconds; the payments table cannot be watched live), put on the bill here as a card payment with no staff member
   (apply_online_payment, once per cloud payment, so a payment listed again after a lost "taken" adds nothing, also weeks later:
   online_payment_taken, 0344; if the bill is already closed, recorded directly on reservation_transaction as
   type = 'overpayment', 0426), and marked
   taken with the row it made (mark_online_payments_taken). Example: Sara pays
   18,000 IQD with ZainCash at table 4; within 20 seconds the cashier's tablet shows it paid.
   A payment of a debt (it names id_business_customer, 0319) goes on that debt instead, as a card debt payment
   (apply_online_debt_payment, 0320, once per cloud payment, for good: online_payment_taken, 0344), or directly on the debt's
   reservation as type = 'overpayment' (0426, 0429) when less is still owed. Unreturned overpayments show locally in
   Corrections (list_overpaid_bills) and are returned locally via refund_overpayment with no cloud relay (0424, 0438–0439).
   Example: Ahmed pays 10,000 of his 25,000 debt from home; the PC's Customers page shows 15,000 owed.

**Reservation history's app guests** (cloud/history.ts, 0309; hybrid): who joined a bill with the app is the cloud's
   (join_table), so a tablet's list_bill_guests is checked here first (an active staff member of this business with
   `view_reports`; only a name of 1 to 60 characters and at most 50 bill ids, nothing else) and passed on as
   list_bill_guests_server with this PC's login. No internet, or a PC not paired yet: the page shows the bills without the app
   guests and says it needs the internet for them. Example: Riva's internet is down; the bills of the night still show, with
   "Needs an internet connection to show who joined with the app".
**Online payments during a move** (sync.ts, start/download.ts; 0307; ONLINE PAYMENT GATEWAY RULE point 11): from the owner's request
   until the move ends, the cloud starts no new online payment (PAYMENTS_PAUSED). The move back to the cloud locks only once
   get_sync_position says no payment is on its way to a bill (still on the provider's page, or paid and not taken here yet);
   one that appears after the lock (confirmed paid late) waits out the lock's own 5 minutes instead, so it never keeps the
   restaurant locked, and the move is tried again once it is on its bill (2026-12-14);
   the copy for a switch to this PC waits the same way (switch_step('freeze_for_hybrid') refuses PAYMENTS_IN_PROGRESS, shown on
   the setup page, tried again every 15 seconds). Example: Sara is on ZainCash's page when Riva taps Move back to the cloud;
   the PC takes her payment onto table 4's bill first, then locks.
**Approved on the cloud, not on a bill yet** (orders.ts; hybrid): a reply lost on the way back, or
   a power cut before the dishes are on a bill, is finished by the APPROVAL CHECK: every 5 minutes and after each reconnection
   it compares the dishes the cloud approved in the last 12 hours with this PC's lines, and puts each dish with no line on the
   bill; a line staff cancelled counts, so it never comes back (ONE LINE PER APP DISH, 0265). Nothing is remembered outside
   the two databases (owner, 2026-12-09; replaced: `<data>/app-order-accepting.json`). A dish the bill then refuses (the
   table paid meanwhile) shows on the Online orders page for 12 hours (GET /orders/v1/conflicts, staff with online_orders):
   staff add it by hand or call the customer. The move back to the cloud waits for such an order before it locks
   (sync.ts, appOrdersWaiting), and while a mode switch is requested `set_pending_order_status` refuses new approvals with
   `SYNC_LOCKDOWN` (0443); `SYNC_LOCKDOWN` on a newly-seen approved dish also holds the move instead of marking it stuck,
   while dishes already permanently refused while unlocked stay stuck and never hold the move. (Replaced 2026-12-07: app-order-refusals.json, and the check taking a dish off the bill
   when the cloud said cancelled, rejected or expired.)
**Photos** (photos.ts, IMAGE SYNC RULE; hybrid): the tablets send a new photo's file to the PC as they would to Supabase
   Storage, and see the PC's own copy at the same public address as on the cloud (`/storage/v1/object/public/products/…`, no login, no
   link that ends), so photos work without internet; a photo the PC has not fetched yet is sent to the cloud's public address. The PC keeps a file only
   for a login that may add photos, where the database put its row (check_photo_upload), and only a WebP of 1 MB at most,
   in its data folder (`photos/`); it removes a file only for the owner or staff with manage_menu, once its row is gone. A photo is forced to the disk before it gets its name, so a power cut never leaves an empty one. The photo worker starts once the tables are in (the business works first). Every 30
   seconds it sends each new photo to the cloud once its row is there, then marks it sent; fetches the photos it does not
   have (a new or emptied PC: 4 at a time, round after round until done); marks a photo lost whose file never came (10
   minutes); removes files whose photo was removed, here and, once an hour, in the cloud, and here the half-saved ones a power cut or a full disk left (after 10 minutes, counted from before the
   round read its rows: a photo added while a long round runs is not among them, and was once deleted). Its progress (one bar, both ways,
   with the time left) shows on the setup page and, every 5 seconds, on the owner's card (report_local_server).
**Cloud mode with a shop PC** (proxy.ts; lifecycle.ts: cloudMode): approved for a business that works on the cloud, the PC
   serves at once. The staff app on its address sends its database reads and calls, the owner's email login, photos and
   the staff login to the PC, which passes them on to the cloud as they came (the cloud's publishable key in place of the
   app's "shop-pc"; another business's staff login is a wrong login here). The cloud checks every login and right itself.
   Nothing larger than 2 MB is taken in (a photo is at most 1 MB), and the cloud's answer is passed on as it arrives, never
   gathered here: ten tablets asking for a long list at once would each have held all of it in the PC's memory.
   The cloud has 30 seconds to begin its answer, then a minute for each next part, however long the whole takes (proxy.ts).
   Why: 30 seconds for the whole cut a slow line while the answer still came; on a café's weak mobile internet a 1 MB dish
   photo takes 35 seconds and never showed. An upload gets that wait plus the time its body takes at 16 KB a second (a 1 MB photo:
   about 94 seconds), since the answer can only begin once the body went up. Why: a new 1 MB dish photo on the same line took 35
   seconds to go up, was cut at 30 every time, and the tablet said "no connection".
   The PC checks the cloud's staff logins with the cloud's public keys (jwt.ts: createCloudVerifier) for its live updates
   and pages — only in cloud mode (in hybrid mode only logins signed with this PC's own local key are accepted) — (keys read at start, every minute while it has none, every hour, and on a login with a key it does not know), and takes only its own business's: the cloud signs every business's staff logins, so a waiter of another
   business on the shop's Wi-Fi is refused (a PC not paired yet takes none); one cloud subscription per table (bills, order lines, app orders) feeds every tablet, each joined with the PC's own login (cloud.ts: `watch` gives the login before it subscribes; joined in the same instant, the cloud kept the PC as a stranger and sent it an empty message for every business's change); the print worker reads
   list_print_jobs_cloud when the cloud says an order line changed, when that live connection comes back, and once a minute in
   case a message was lost (every 5 seconds only while something waits to print: a ticket that failed, or more than the 20 tickets each printer takes at a time), and marks with mark_lines_printed_cloud. Why not every 5
   seconds always: a shop closed all night still sent 518,000 requests a month for nothing. What only the owner may do on the PC (Update now, the
   network card from a tablet) asks the cloud, with the person's own login, whether they are the owner (proxy.ts:
   ownerOnCloud): LOGIN_AGAIN when the cloud does not take the login, CLOUD_UNREACHABLE without internet. Why not this PC's
   staff table: it is empty for a business on the cloud, so Riva, the owner, was told "only the owner can do this". When the owner switches to the shop PC, this stops and the
   copy starts.
**The secure address** (https.ts; CLAUDE.md section 2, Local address and HTTPS): once paired, the PC gets a real
   certificate for `<slug>.local.fasolya.com` from Let's Encrypt (DNS proof: the cloud's `shop-pc-dns` function writes the
   one-time record for it, only for its own name, only one at a time, and at most 60 calls an hour for one PC: sql/RULES.md, DNS CALL LIMIT RULE), keeps the key in `<data>/tls/` (owner-only), renews it 30 days before it
   ends (tried every hour, each try at most 10 minutes; with no certificate yet every 15 minutes, since no tablet can open the app until
   it comes, and not sooner, since Let's Encrypt refuses a name for a while after 5 failed tries in an hour; the one it holds is served first and meanwhile, unless it is for another name, as on a PC another
   business had before: that one is never served, and a new one is got at once; still failing with fewer than 20 days left, or with
   no certificate at all, it writes CERTIFICATE_NOT_RENEWED to the developer's error log once a day, critical in the last week:
   `errorlog.ts`), points its name to the address of the network card the tablets are on (Which network, below; on start, when it
   changes, looked at every 5 minutes, and at once when a card is chosen or the route is known). With several cards and no
   saved choice, nothing is published until the route is known: the first card is often a hidden one. It serves the app and live updates over HTTPS on FASOLYA_HTTPS_PORT (443; 0 turns it off, as while
   developing; FASOLYA_ACME=staging tries Let's Encrypt's test service). A port another program holds (an old IIS, a VPN
   tool) is tried again every minute until it is free, with the reason in the PC's log; before, one failed start left the
   secure address off until a restart. The plain http port stays for the setup page on this PC, and only there (127.0.0.1, port.ts).
**Which network** (network.ts; owner, 2026-12-02): the PC's cards with a shop-network address (private IPv4). One: that one,
   nothing asked. Several (Windows' Linux tools, VirtualBox, Docker, a VPN add hidden ones that lead only inside the PC): the
   setup page lists them and the owner chooses; the card that leads to the router (the system's route toward the
   internet, looked at every minute, nothing sent) is shown as recommended and used until then, so tablets work meanwhile.
   Until that route is known, no card is used and the name is not pointed: a restart would otherwise publish the first
   card (often a hidden one) for up to five minutes. When the route arrives, the name is pointed at once.
   The card's name is saved in `<data>/network.json`, never its address, so a new address from the router is followed; the
   chosen card gone, one card left is used, several and the question comes back. Choosing (`POST /setup/v1/network`) needs
   the PC itself (the installer's localhost page, no login) or the owner's login (OWNER_ONLY for a waiter, LOGIN_AGAIN
   with no login; who the owner is: Cloud mode, below); a card the PC does not have is INVALID_VALUE. Why not a waiter: Sara picks the laptop's
   virtual card, the name points at an address no tablet can reach, and the kitchen tickets stop. Why the card and not its
   address: the router may give the PC a new address any day, and the PC follows its card. Example: Riva's laptop listed
   its Linux tools' 172.20.48.1 first, and every tablet showed "server offline"; now the page asks, recommending Wi-Fi.
**Emergency mode** (emergency.ts; hybrid PCs at work only; CLAUDE.md section 2, Local address and HTTPS, step 5): the PC
   announces `<slug>-fasolya.local` on the Wi-Fi (multicast DNS; the next free `-2`, `-3` when taken; if another program holds the name port, it logs it and tries again every minute, never stopping the program) and asks the router
   for its own normal name every minute: the router the PC uses now, also after the shop changed it (else the plain door
   stayed open on normal days until a restart). A missing address (several cards, the route not known yet) is not that failure:
   the door stays shut until a card is known. Once that name could not be found (or pointed elsewhere) 3 looks in a row
   (about 3 minutes; one answer the router dropped on a normal day opened it before, owner 2026-12-05), its plain door on
   FASOLYA_EMERGENCY_PORT (80; 0 turns emergency mode off, as while developing; a port another program holds is tried again
   every minute) serves the staff app at the announced name
   and at its address; logins made there carry `door: "emergency"` and work only there, and only while it is open
   (jwt.ts: fitsDoor, for the web handler and the live updates alike: once the door shuts, an emergency login's live
   channel closes too). Once the name works again the door stays open 5 minutes ("Internet is back"), then shuts and sends pages
   to the https address. The setup page shows the https address and its QR code, and while the door is open the PC's number and its code instead; tablets keep the link while the PC answers.
   Every data door here is `/<word>/v1/…`: the app's offline worker leaves exactly those to the network, and keeps the rest (the
   app's files) for when this PC is off (`apps/staff/app/sw.test.ts` reads the doors from server.ts). Why: a door with another
   shape would be kept on the tablets, which then show old tables as if they were now.
   The door has everything the normal address has, the owner's Update now too (main.ts makes both from one whole list; nothing is
   added to it later). Why: the updates were added after the door took its copy. Example: Adam's router always blocks the normal name,
   so his shop works on the emergency page every day; he was never told of version 1.9, and Update now said there was none.
7. **Started again** (TRYING HYBRID AGAIN, a PC switched off, or whose business moved back to the cloud and wants to work
   without internet again): the setup page's
   "Start again on this PC" takes the owner's own username and password (checked by the cloud; OWNER_ONLY otherwise),
   warns first when changes never reached the cloud (UNSENT_CHANGES until "Start anyway"), then rebuilds this
   PC's database from migration 0001 (`fresh.ts`: the new one is made beside the old one, in UTF8 as the installer makes it (never the PC's default, which on some
   Windows PCs cannot hold an Arabic dish name), they swap names in one step, and the old one is
   deleted last, at the next start if it could not be. Why: deleted first, a power cut at that moment left a PC that never started again), forgets its pairing and cloud logins, and asks again as a new PC
   (`pairing.ts`: startAgain). The owner approves it and switches; the copy follows as on the first day.
   **Given to another business** (asked for with that business's login, then approved by its owner): before anything else the
   program starts once more by itself, in seconds (`lifecycle.ts`: onOtherBusiness; exit code 75 with no next version, so the
   launcher starts the same one). Why: its address, certificate and time zone are set up once per start. Example: Adam took
   over Riva's PC; it went on answering as `riva.local.fasolya.com`, and none of his tablets could open it.
8. **Signed out** (owner, 2026-12-25; `POST /setup/v1/sign-out`, `lifecycle.ts`: `signOut`, `pairing.ts`: `signOut`):
   available on a paired PC (cloud or hybrid), a switched-off PC, a closed business (on localhost without login, since closed
   businesses refuse logins), or `LOCAL_NOT_EMPTY`. Unlike **Start again**, signing out leaves the PC cleanly **unpaired**
   with no new pairing request: it stops every worker, rebuilds an empty database (`fresh.ts` + `migrate`), clears photos,
   removes `<data>/tls`, and stops the emergency door and HTTPS server (`main.ts`: `onSignOut`). If paired later to a
   different business, `onOtherBusiness` restarts the process cleanly for it.

## Safety, and why

- **Its database login can do nothing alone.** `fasolya_server` is NOINHERIT and a member of `authenticated`,
  `fasolya_login` and `fasolya_local_server` only (`setup.ts`). Every request switches to one of those roles inside its own transaction, with
  the login's claims set as Supabase sets them (`db.ts`, the JWT claims shim).
  - Why: a mistake in this program can never act with more than the logged-in person's rights.
  - Example: a bug that read the wrong table still meets RLS and the column grants, so it cannot read a password hash.
- **Nothing stops the program** (NOTHING STOPS THE PROGRAM, CLAUDE.md section 9; `guard.ts`). Every door (requests, live
  connections and their messages, the emergency door, names on the Wi-Fi, changes from the cloud) goes through `guarded()`:
  a failure nobody foresaw refuses that one caller, is logged for the developer (PROGRAM_ERROR, once an hour per cause), and
  everyone else goes on. A background job that fails goes through `jobFailed()`: it is logged too, and its next round still comes.
  - Only what waits by itself stays in the PC's text log: the internet or the cloud away, this PC not paired or switched off, the
    business closed or not paid, a move between the cloud and this PC under way. The people it concerns see it on their screens.
    Why: each job wrote its failures to a file nobody opens. Example: a fault left every photo of a new menu unsent for a month.
    `guard.test.ts` refuses a job that only says its failure.
  - The error log goes to the cloud from the first copy on (`lifecycle.ts`), not only once the PC works. Why: a copy that failed at
    every try told nobody why. On the setup page a full disk is DISK_FULL and a database that does not answer DATABASE_AWAY.
  - Logged means `system_error_log`, which the log worker sends to the cloud, never a file on the PC (owner, 2026-12-03). The PC's own
    text log gets a failure only when that table cannot: no business known yet, or a database that does not answer; the last is
    kept and written once it answers (tried every 30 seconds), with the moment it happened.
  - A request's failure is told unless it has its own code, is in the log already as a refused call, or is the request's own mistake
    (`server.ts`: unforeseen); a tablet that went away while it was sending is none.
  - A database that does not answer is DATABASE_AWAY ("wait a few seconds and try again"), never "Something went wrong" (`db.ts`).
    A request waits at most 5 seconds for a connection (`db.ts`: CONNECT_MS); every connection still at work then is DATABASE_BUSY
    ("busy right now, try again in a moment"), else DATABASE_AWAY (owner, 2026-12-05). Why: with no limit, a firewall that dropped
    the database's packets left every tablet spinning up to 2 minutes; and "not answering" for a PC that was only busy printing
    and syncing on a Friday night made the owner restart it.
  - A database that stopped is started again (`database-watch.ts`, Windows; Linux: systemd): looked at every 10 seconds, and
    DATABASE_RESTARTED in the developer's log each time. Why: nothing else starts it. Example: an antivirus ended
    PostgreSQL on a Friday at 8 pm, and no tablet could send an order until someone restarted the PC.
  - Why: in Node one failure nobody catches ends the whole program.
  - Example: a login whose first part was empty, or the address `//`, sent by any phone on the Wi-Fi without a login, took
    every tablet down until 2026-12-03.
  - An upload still coming once its answer is sent is read at most 8 MB more, then the connection is cut (`cutUnread()`, at every
    request door: this address, its HTTPS twin and the emergency door), also when nobody read it. Why: Node reads the rest of a
    body nobody read, and throws it away, for up to 5 minutes. Example: a never-ending upload to `send_order` with no login was
    answered "log in" at once and kept the PC reading 50 MB a second; twenty of them slowed every order.
  - `guard.test.ts` sends garbage to every door and then logs a real tablet in, and refuses a door opened without
    `guarded()`, or a request door without `cutUnread()`.
- **A lost database connection never stops the program.** Every connection is opened by `db.ts` (`openClient`,
  `openDatabase`), which listens for its loss for as long as it lives, also while a request uses it (the pool itself
  listens only to the ones waiting); `connections.test.ts` refuses one opened anywhere else. The sync worker's
  lock lives only as long as its connection, so it takes it again every 2 seconds until PostgreSQL answers and the old
  lock is let go; it never gives up, and after a minute the developer is told (SYNC RULES, ONE WORKER).
  - Why: pg reports a lost connection as an 'error' event, and with no listener Node stops the whole program.
  - Example: PostgreSQL restarts for its fixes; before, the sync lock's connection took the program down with it,
    and every tablet showed "server offline" until the service restarted it.
  - Example: PostgreSQL crashes and restarts while Sara sends table 5's order; her order fails and "Try again" works. Before
    2026-12-03 that one request took the whole program down.
- **Every name a request uses is checked against the catalog first, and every value is a query parameter** (`rest.ts`,
  `rpc.ts`).
  - Why: names cannot be parameters in SQL, so an unchecked name is the one way to inject SQL.
  - Example: `select=id;drop table place` is refused with PGRST100 before any SQL is written.
  - A table, function or photo address with broken %-codes (`/rest/v1/place%E0`) is refused with PGRST100 (photos:
    InvalidKey), never "Something went wrong" (CLEAR ERRORS).
- **Tables are never written.** POST, PATCH or DELETE on a table is refused with RPC_ONLY (RPC ONLY RULE).
- **No hand-written list of functions (owner, 2026-12-01).** A tablet may call exactly what the database grants to staff
  logins, as on the cloud; the database's grants and each function's own checks decide.
  - Why: a list kept by hand falls behind. Example: it missed the four stock-loss functions, so Riva's owner could not
    record a dropped bag of rice on the tablet at the restaurant.
  - Functions the server calls itself with values from the cloud (`approve_online_order`) or for the login and sync are
    not granted to staff logins, so a tablet can never call them; `server.int.test.ts` checks it, and checks that every
    function the staff app calls exists here.
  - `cloud-calls.ts` names the functions that exist only on the cloud (refused here with a clear code) and the ones
    passed on to the cloud.
- **Live updates never carry a row,** and never cross businesses (`live.ts`). Why: Postgres lets any session LISTEN
  to any channel, so the wake-up itself names only the business, table and change (0156).
- **A stranger on the Wi-Fi cannot fill the PC with live connections** (`live.ts`). A connection nobody logs in on is closed within
  30 seconds, one that says nothing for 90 is closed (the app says "I'm here" every 25; a tablet that slept connects again and reads
  again), and one device holds at most 50.
  - Why: a connection is accepted before anyone logs in, and it stayed open forever. Example: a customer's laptop on Riva's Wi-Fi opens
    thousands on a Friday night; the PC runs out of memory and every tablet shows "server offline".
  - Why per device, not for the whole shop: with one limit for all, the laptop would take every place and the tablets would be refused.
- **On the cloud it is the business's server, nothing more** (`cloud.ts`). Its device token (login_kind 'server') reads
  only what the cloud's server policies give the active server of this business, and calls only the functions made for it.
  The tablet never sends an order's values: the PC reads them from the cloud (WHO MAY CALL IT).
  - Why: a waiter who could send the values could bill any dish to any customer.
  - Example: a forged "approve" with Sara's name and a 1,000 price is refused; the body may hold only the order and the
    unticked lines.
  - A live channel the cloud closed itself (a login renewed a moment late) is joined again after 5 seconds. Why: the library joins
    again only after a lost connection. Example: no app order and no ticket came by itself until the PC restarted.
  - In cloud mode, while the cloud's keys were never read (no internet since the start), a cloud login is answered
    CLOUD_UNREACHABLE, never LOGIN_AGAIN: nobody can check it, which says nothing about the person.
  - A cloud error never reaches the tablet as LOGIN_AGAIN, which would sign the waiter out: the PC's own login problems
    have their own codes (CLOUD_NOT_PAIRED, CLOUD_LOGIN_REFUSED, CLOUD_UNREACHABLE).
  - One login does end: after the move back to the cloud, a login this PC signed before it is answered LOGIN_AGAIN here and
    never sent on, whatever its times say (jwt.ts: signedHere), also one made while the PC's clock was fast or out of date. Why:
    the cloud cannot check it, and the waiter would see only errors instead of the login page.
- **Every door checks the person as they are now** (`staff-now.ts`; STAFF TOKEN RULE point 6, owner, 2026-12-03): active, not
  removed, the login not out of date, the business not closed, and the permission where one is needed. The database does it for
  every read and call (`/rest`); every door the PC answers itself goes through `staff(req)` in `server.ts` (`isOwner` for the
  owner's), which asks this PC's database, or, when the business works on the cloud, the cloud with the person's own login
  (CLOUD_UNREACHABLE without internet, never "allowed"). `staff-now.test.ts` refuses a new door that reads only the signature.
  - A live connection is asked again when the business's staff change and every 5 minutes, and is closed for a person switched off.
  - The setup status is the one exception: it must also say "the internet is down" and "the business moved, log in again", so
    there a cloud that does not answer refuses nobody, and in cloud mode the answer is kept for a minute. A PC working on its own
    database refuses while that database does not answer (owner, 2026-12-05). Why: that happens only while PostgreSQL restarts,
    and then a waiter switched off at 6 pm read the PC's network cards and unsent changes; an active one sees it seconds later.
    It answers DATABASE_AWAY then, never LOGIN_AGAIN, and the tablets count it as an answer, not "server offline". The same for any
    other failure of that check (too busy to answer within its 3 seconds: DATABASE_BUSY; out of connections): only the database's own "not active"
    is LOGIN_AGAIN, since the app signs out on it. Example: on a Friday night a report kept the database busy, one check ran out of
    time, and Omar's tablet went to the login page in the middle of an order
    (`shopPcAnswered` in apps/staff/app/local-address.ts). Why: the owner on Settings → General → Shop PC was offered "Log in" for nothing,
    and after two asks every tablet showed "keep working on the emergency page", which cannot help when the database restarts.
  - Why: a login lasts 12 hours. Example: a waiter switched off at 6 pm could make the kitchen printer print until 5 am.
- **A debt on a customer with the app** (DEBT CONFIRMED FIRST RULE, 0235–0237): the requests and the customer's answer live
  only on the cloud. A tablet's list_bill_debts, ask_debt and remove_debt_request are checked here first (an active staff
  member of this business with take_payment; the ids whole numbers, the amount any number, nothing else; the amount's
  range and decimals are the cloud's to check, so a hybrid tablet gets the answer a cloud one gets, and 42.50 dollars goes
  through on both: 2026-12-07) and passed on as the `_server` functions with
  this PC's login (`debts.ts`). When a bill closes on a debt, the database saves nothing and names the bill
  (DEBT_NEEDS_INTERNET); the PC asks the cloud (`read_bill_debts`) and runs the same call once more with the answer in
  `app.bill_debts`; no answer → DEBT_NEEDS_INTERNET to the tablet. Example: Ali's 50,000 bill can be put on Sara only once her
  phone said yes; the shop PC cannot be told she did.
- **Only this PC's logins are accepted:** HS256 with the local key, inside 12 hours (`jwt.ts`). The database still
  refuses a login issued before a password change (STAFF TOKEN RULE). A login made up to an hour ahead of this PC's time is
  kept (its clock was fast and set right); more is refused, since a password change dated with the right time would be earlier
  than it and not log it out. Example: the clock a day ahead when Omar logged in; his password was changed that night and his
  phone kept working 36 hours.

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

Open `http://riva.local.localhost:3400` and log in on the Staff tab as `waiter` / `Waiter#2026` (on the PC's own address there is no link name to type: the PC uses its own). That PC is set up
by hand (its business named in the settings), so it skips pairing and has no cloud.

To pair a PC with the development cloud instead, start it with an empty database of its own (built by the migrations at
start), the cloud's address and publishable key, and no business named; then open `/setup/` on it:

```bash
FASOLYA_DB_URL='postgres://fasolya_server:dev-only-server-login-password-2026@127.0.0.1:54329/fasolya_shop' FASOLYA_ADMIN_DB_URL='postgres://postgres@127.0.0.1:54329/fasolya_shop' FASOLYA_CLOUD_URL='https://ujnhhywkyiucczmmgtto.supabase.co' FASOLYA_CLOUD_KEY='<the dev project publishable key>' FASOLYA_DATA_DIR=shop-pc/server/.data-shop npm run start:shop-pc
```

| Setting | What it is |
|---|---|
| `FASOLYA_DB_URL` | the server's own database login (required) |
| `FASOLYA_SLUG`, `FASOLYA_TYPE` | a PC set up by hand: its one business and type (no pairing, no cloud). Empty on a real PC: its own database or the cloud says them |
| `FASOLYA_ADMIN_DB_URL` | the database owner's login: missing migrations run at start, and pairing copies the business with it (required to pair) |
| `FASOLYA_DATA_DIR` | the PC's own files: its local key, its certificate, the network card chosen for it, its last right time, the refusals the cloud has not heard, its photos; default `shop-pc/server/.data` (never in the repo) |
| `FASOLYA_PORT` | default 3400, the setup page on this computer only (`127.0.0.1`; the Wi-Fi cannot open it). Tablets use port 443, and port 80 when the internet is down. Held by another program: tablets, printing and sync work on, it is tried again every minute and the developer's log gets PORT_BUSY; only the setup page does not open on the PC itself meanwhile. Held by another Fasolya: this copy stops, or every ticket would print twice (port.ts) |
| `FASOLYA_APP_DIR` | the staff app's built files; default `apps/staff/out` |
| `FASOLYA_KEY_FILE` | the local key; default `<data>/local-key` (made on first start). It signs the staff's logins here and makes the PC's secret: lost, the PC is a new one and the owner approves it again |
| `FASOLYA_CLOUD_URL`, `FASOLYA_CLOUD_KEY` | the Supabase project's address and publishable key (required to pair); empty: not connected, app orders answer CLOUD_NOT_PAIRED |
| `FASOLYA_HTTPS_PORT` | the secure address's port, 443 by default; `0` turns it off (developing) |
| `FASOLYA_ACME` | `staging`: Let's Encrypt's test service (its certificates are not trusted by browsers) |
| `FASOLYA_EMERGENCY_PORT` | emergency mode's plain door, 80 by default; `0` turns emergency mode off (developing) |
| `FASOLYA_EMERGENCY_LOOK_MS` | how often emergency mode asks the router for the PC's name: 60000 (every minute) by default; shorter only in tests, so the 3 failed looks that open the door are quick |

## The clock (built 2026-12-02)

`clock.ts` (LOCAL CLOCK RULE, design notes): turns Windows' automatic time on at every start, and compares this PC's clock with
the `Date` line of the cloud's answer: at start, every 10 minutes, every minute while it is wrong. More than 5 minutes apart:
`GET /setup/v1/status` says `clock_wrong` (the owner's line on every screen, CLOCK_WRONG on the setup page; from another
device the poll sends the staff login), and
SYNC_CLOCK_DRIFT goes to the developer's log once a day. Staff logins never go by a wrong clock (`loginNow`): the cloud's time while it
is wrong; with no answer since the start, never earlier than the last right time (`<data>/last-time`, written every minute once the cloud
confirmed it, counted on from there). Why: a login carries the time it was made. Example: the PC woke up in 2020 with no internet, and no tablet
could log in all evening. The PC's own logins to the cloud are renewed by the same time (`pairing.ts`). Why: with a clock 2 days behind, a 24-hour login
was renewed after 60 hours; for 36 hours no app order came in and nothing was synced. When the clock jumps, the PC looks at its cloud logins at once. A password change is dated with the same time: `db.ts` gives it to every
transaction (`app.login_now`, read by `fn_login_time`). Why: with the clock a day ahead, a new password was refused until the next day.
A change dated while the clock was fast with no internet counts as "now" once the right time is known (fn_staff_token_stale, 0227).
Why: otherwise Omar's new password, changed with the clock 3 hours fast, was refused for those 3 hours after the clock was set right.
A login signed while the clock was fast is refused once the login changes within the hour before its time (0228). Why: it
carried a later time than the change, so Omar's tablet, logged in with the clock 40 minutes fast, kept working 25 minutes after
Riva changed his password.
A clock years off refuses the cloud's certificate by its dates; only then is the same address asked without it, and only its time is read, for the
warning. Why: otherwise the PC with the worst clock would say "no internet" and nobody would look at its date. That answer is for the warning
only (owner, 2026-12-22): no login goes by it, it is never kept in `last-time`, and it is not asked for once the cloud answered securely since the
start. Why: anyone on the shop's Wi-Fi can answer in the cloud's place there. Example: he said it was 13 hours later, and every tablet was logged
out, again after every login. The cost: a PC started with a clock years ahead logs everyone in on that date, and once more when it is set right.
`trusted()` is true only after a secure cloud answer while the OS clock stays within 5 minutes of it (counted on with `steady()`): `hourly.ts`
waits for `trusted()` (and `onTrusted` wakes it immediately once confirmed) before running `run_daily_jobs` or `cleanup_sync_queue`, so a fast
clock at boot never freezes wrong or future monthly snapshots or deletes sync history early.

## Updates (built 2026-12-01)

On an installed PC (the launcher `shop-pc/installer/run.mjs` names its install folder and version), `updates.ts` checks
the signed `releases.json` every hour, downloads and unpacks a new version beside the running one (`releases.ts`: the
signature, the package's SHA-256, never an older version unless its own is withdrawn), and installs it only at the owner's
Update now, never by itself (owner, 2026-12-03; going back from a withdrawn version too). `GET /setup/v1/status` names it as
`update` once it is downloaded, which the staff app shows the owner on every screen. Update now: it writes `versions/next` and stops with code 75, and the launcher
starts that version, going back if it stops before it said it works (`versions/works`, 2 minutes after it fully started). The staff app reads it at `GET /setup/v1/updates` (any staff
login) and installs at `POST /setup/v1/update-now` (the owner only: OWNER_ONLY, or CLOUD_UNREACHABLE in cloud mode without internet; NO_UPDATE when none is ready. While the PC does
not work yet, whoever sits at it, with no login, never from a tablet: nobody can log in there, and a PC set up with an old Setup file could
otherwise never be updated); Settings →
Business shows it as "This shop PC". Each version brings the Node.js it runs on and, on Windows, PostgreSQL's program
files, which it moves the database to when it starts (`postgres-windows.ts`); on Linux it asks for PostgreSQL's fixes
2 minutes after an update. The whole flow: shop-pc/installer/README.md (Node.js and PostgreSQL updates). `FASOLYA_PLATFORM` (e.g. linux-x64)
lets a developer's computer, which no package is built for, try it.

## Tests

`node --test "shop-pc/server/src/**/*.test.ts"` runs as part of `npm test`.
`server.int.test.ts` runs the whole server against `fasolya_dev`: logins, isolation between Riva and Adam, refusals, a
retry, and a write that reaches `sync_queue`. `orders.int.test.ts` runs the app orders the same way, with a pretend
cloud that keeps the waiting orders as the real one does: approve, reject, part of an order, a customer cancelling at the
same second, the internet gone when the cloud is asked, its reply lost after it approved (the APPROVAL CHECK), a dish the
bill then refuses, the reads. `shoppc.int.test.ts` builds a
brand-new PC database (`fasolya_shop_test`) and copies Riva into it from `fasolya_dev` playing the cloud: every row and
nothing of Adam, the id counters, the waiter's own login offline; then the sync worker sends a new bill in order, a refused
row waits while the rows before it go, and a switched-off PC takes no more writes; the sync lock is taken again after its
connection is cut, and a lock still held or a database that does not answer yet is waited for; the log worker sends the error rows; the
worker never counts a table on the cloud; the move back to the cloud finishes once nothing waits, with nothing sent twice,
also after a restart between the cloud's step and the PC's own, and a move refused before stays refused; the hourly jobs
put a wrong stock number right, save the missed months and erase a deleted customer's address, also after an outage; the owner's
new password from the cloud reaches the owner's row once and nobody else's; last, the whole program (main.ts) runs on that
database with no internet, and its emergency page answers the owner as the normal address does. `database-watch.int.test.ts` ends a real PostgreSQL by force and sees it started again. `errorlog.int.test.ts` builds a cloud and a PC
database and checks that a new, an emptied and a print-only PC's errors reach the cloud after the old PC's. These run when `FASOLYA_DEV_DB_URL` and
`FASOLYA_DEV_ADMIN_URL` (the database owner's login) are set, and are skipped otherwise. `pairing.test.ts` and
`cloud.test.ts` use a pretend cloud on this computer and always run.

## Not built yet, in this order

1. **The rest of the cloud's parts in hybrid.**
   - The functions in `CLOUD_ONLY_FUNCTIONS` (owner actions done from the cloud: approving a PC, closing the business,
     switching mode, the business location, sign-up): they answer CLOUD_ONLY here on purpose. So do the admin app's two
     push functions (`admin_save_push_subscription`, `admin_remove_push_subscription`), listed because they are written in
     the same file as the staff app's push calls (`shared/services/supabase/push.ts`); no staff screen calls them.

   (Online orders: built 2026-11-30; product photos, push on the tablets, "Ask for the bill" and bill-refused `conflicts`:
   built 2026-12-01, above.)
2. (Printing is built, 2026-12-01: print.ts, ticket.ts, printers.ts. USB on Windows: 2026-12-22, usb-windows.ts and usb-windows.cs, a small
   helper the PC compiles once with Windows' own compiler and starts for each ticket, tried on a real Windows on every change by .github/workflows/windows-printing.yml,
   not yet with a real printer. One ticket at a time per printer; the helper is made when the program starts; one that cannot be made is
   tried again after a minute and the developer is told, and while it is made the Printers page waits 12 seconds for it and a ticket 5, then
   goes on with the network printers. USB on macOS later.)
3. (Sync is built, 2026-12-01: the stale-queue alert, the error log's own path to the cloud, the move
   back to the cloud, the UNSENT CHANGES screen and TRYING HYBRID AGAIN, above.)
4. (Cloud mode with a shop PC is built, 2026-12-01: proxy.ts, above.)
5. (HTTPS for `<slug>.local.fasolya.com` is built, 2026-12-01: https.ts, above. Needs the Cloudflare secrets on the cloud.)
6. (Emergency mode is built, 2026-12-01: emergency.ts, above. Not yet tried on real tablets and routers.)
7. (The installer and the updates are built, 2026-12-01: shop-pc/installer/README.md, and Updates above. Not yet tried
   on a real Windows PC or Linux mini-PC.)
