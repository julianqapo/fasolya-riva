# History service (`shared/services/history.ts`)

What it is for: the Reservation history page (`HistoryDb`, owner 2026-12-13).
- `page` (list_bill_history, 0308, 0311): every closed bill of the business, 50 a page, filtered, sorted and counted by the
  database (TABLE READ RULE). Filters: one bill by its number (`bill`, a customer's scanned QR code), paid / unpaid / all, the first and last day (the business's own time zone), the final
  total's range (base currency, after discounts), a dish, and a name. Each row says what is still owed on it and the names of the
  customers with a debt on it (empty for a login that may not read them: DEBT CUSTOMER READ RULE). Why the database filters:
  filtering only the 50 rows loaded would say "no bill" while the bill waits in the next 50.
- `guests` (list_bill_guests, 0309, cloud only): who joined each bill with the app, by nickname, and the bills a guest of a name
  joined. Why a call of its own: join_table is only on the cloud, so on a hybrid shop PC the PC passes it on
  (shop-pc/server/README.md, Reservation history's app guests); with no internet it answers CLOUD_UNREACHABLE (or
  CLOUD_NOT_PAIRED) and the page shows the bills without the app guests. Example: Riva's internet is down; tonight's bills still
  show, with one line saying who joined needs the internet.

`supabase/history.ts`, tested on real rows in `supabase/history.int.test.ts`: on the development shop PC database Riva's waiter
sells a dish three times on a takeaway paid by card and leaves another open; the owner finds them by paid / unpaid, dish, day and
total; the waiter is refused; the PC with no cloud says so for the app guests (NO DUMMY DATA RULE). The cloud side is tested in
`sql_test/attack/100_bill_history.sql`.
