# Bills service (`shared/services/bills.ts`)

What it is for: what the Floor, Bill and Kitchen pages need from the database, as one interface (`BillsDb`).

- Reads: the places and open bills (`floor`), one bill with its items, discount and money rows (`bill`), the items
  still to cook (`kitchen`), and live changes (`watch`, Realtime on reservation and reservation_order).
  A sale taken from two batches is one item with its full quantity in `bill` and `kitchen`: the split rows are read and
  added to their first row (`fullLines`, SPLIT-PRINTING RULE), summing each batch row's rounded subtotal (`lineAmount`,
  exact 3-decimal half-away-from-zero) onto `BillLine.total` so fractional split lines match `reservation.total` and
  printed receipts. Why (0249): the first row holds only its batch's part.
  Example: 9 colas taken as 3 + 6 showed "Cola × 3" on the Bill, the Kitchen and Corrections while the bill charged 9;
  `split-line-guard.test.ts` refuses a service that reads only the first rows again.
  After a lost connection comes back it calls `onChange` once, so the screen reads what it missed (Resync, CLAUDE.md section 2).
  Every live connection of both apps goes through `supabase/live.ts` (`watchTables`), which cleans up the old channel and joins again after 5 seconds when the
  server itself closed it (the library does that only after a lost connection; before, the screen stayed still until it was reloaded), sends the login first and only
  then listens. Why: opened right after the login, the cloud kept the tablet as a stranger and told it about every business's
  changes. Example: Adam's restaurant sold a burger and Sara's tablet at Riva read its bills again (`live.test.ts`).
- Writes, only through the database functions: `addPlace`/`updatePlace` (create_place, update_place), `requestBill`
  (set_bill_request), `moveBill` (move_bill), `openBill`
  (open_bill), `send` (send_order: product, quantity, note; never a price), `cancelLine` (cancel_order_line),
  `setDiscount`/`removeDiscount`, `toBase` (an amount in the base currency, exactly as the database's fn_to_base: whole-number arithmetic on the rate's exact
  text, half away from zero; the bill's `rates` are read as `rate::text`), `pay` (record_payment: what was handed over, change in the same currency, cash only; `payFor`: what it pays for, the share when the rest goes on a debt or write-off, 0232, else all that the screen shows is left, sent with every payment since 2026-12-23; BILL_CHANGED if less is left now),
  `cancelMoney` (cancel_transaction), `close` (close_bill: nothing left, a payment — also with `payFor`, 0412, refusing
  with BILL_CHANGED if less is left now — a debt on a customer, or a write-off
  with a note; or 'split': `debts`, one `DebtPart` per person on the debt (a customer `idCustomer`, or a guest with the app
  through the request they confirmed, `debtRequest`, with `name` when theirs is taken), sent as p_debts, and a write-off;
  SEVERAL ON THE TAB RULE, 0253), `bill` (each money row shows in its own currency, also one the owner turned off later, while `currencies` offers only those
  in use; each also carries its base-currency amount, `base`, and whose debt it is, `customer`, so the Corrections windows list the people on a bill's debt), `debts` (list_bill_debts: the guests by nickname and the requests, name and phone only once confirmed),
  `askDebt` (ask_debt), `removeDebt` (remove_debt_request) (DEBT CONFIRMED FIRST RULE), `setDone` (set_line_done), `printBill`
  (print_bill_again: the bill again while open, the receipt once closed, on the bills printer; NO_BILL_PRINTER when none prints
  bills, BILL PRINT RULE). The adds, payments, `cancelLine` and `removeDiscount` take a request key (REQUEST KEY RULE; the last two since 0251).
- `supabase/bills.ts`, tested on real rows in `supabase/bills.int.test.ts`: Riva's waiter works the test tables 91–93 on
  the development database (open, send, pay, discount, cancel, "wants bill", move, close) and the database answers (NO
  DUMMY DATA RULE); every bill a run opens it closes. Every function and column name is checked against `sql/` by
  `supabase/contract.test.ts`.
