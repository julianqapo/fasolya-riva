# Customers service (`shared/services/customers.ts`)

What it is for: the business's own customers (people without the app included) and what each owes, per bill.

- `currencies` (the business's currencies in use, the base one marked: a debt can be paid in any; `currencies(true)` also those the owner turned off later, for Logs and Corrections, which show old rows in their own currency), `rates` (the owner's rate of each other currency into the base, as text: the pay window works out the change from it), `list` (those who owe first: the Bill's "put it on a customer" window), `page` (the Customers table: list_customers, 50 a page, filtered, sorted, searched and counted by the database, TABLE READ RULE), `findOrAdd` (find_or_create_business_customer: a phone already used finds that person; otherwise a name another customer has, capitals ignored, is refused: CUSTOMER_NAME_TAKEN, CUSTOMER NAME RULE),
  `update` (update_business_customer; someone who owes cannot be removed: CUSTOMER_HAS_DEBT; a rename to another customer's name: CUSTOMER_NAME_TAKEN), `debts` (what each bill
  still owes, from the debt rows with their reversals left out, rounded to the database's 3 decimals before a bill counts as owing.
  Why: JavaScript adds decimals a hair off; $25.30 paid as $10.10 and $15.20 left a paid bill listed as "0 USD"), `payDebt` (record_debt_payment, with the cash change given back when the money is worth more than is owed: CHANGE GIVEN
  BACK RULE, 0258), `writeOff`
  (write_off_debt, with a note).
- `supabase/customers.ts`, tested on real rows in `supabase/customers.int.test.ts`: on the development database Riva's
  waiter sells a dish, the owner closes it on a customer's debt, and it is paid back in part, in dollars at the owner's
  rate, part written off, and the rest paid with more dollars than it is worth and the extra given back as change
  (DEBT_OVERPAY, CHANGE_NEEDS_CASH, CUSTOMER_HAS_DEBT, NOTE_REQUIRED, a request key counted once; NO DUMMY
  DATA RULE).
