# Customers (`apps/staff/app/(shared)/customers/`)

What it is for: the business's own customers (people without the app included) and what each still owes, bill by bill.
Every business type uses it.

- Who sees it: staff with the customer and debt permissions the database checks (NO_PERMISSION otherwise).
- Data: `shared/services/customers.ts` (`currencies`, `list`, `findOrAdd`, `update`, `debts`, `payDebt`, `writeOff`):
  reads `business_customer`, `reservation_transaction` (debt, debt_payment, debt_write_off; reversals left out),
  `currency`; writes only through find_or_create_business_customer, update_business_customer, record_debt_payment,
  write_off_debt.

## What staff see and do
- **Header band:** All and Owe money as tiles with their counts.
- **List:** a search by name or phone; each customer with their phone and what they owe (or "Owes nothing"); those
  who owe first. Tapping one shows them beside the list (on the phone, the Customer part opens under it).
- **Customer:** name, phone, note, **Edit**; what they owe in all; each bill they still owe on, since when, with
  **Take payment** and **Write off**.
- **Windows** (ADD AND CHANGE IN A WINDOW): Add customer (name, phone: a phone already saved finds that customer);
  Edit (also the note, Active, Remove: someone who owes cannot be removed, CUSTOMER_HAS_DEBT); Take payment (paid by,
  the number pad with the currency beside the amount, what is owed in view; part of it is allowed, never more:
  DEBT_OVERPAY); Write off (amount, a required reason, a warning). Each payment and write-off carries a request key.

## Each device
Large screen and tablet: the list beside the customer (2 : 3), each scrolling inside itself and folding to a strip;
the payment windows put their choices beside the pad. Phone: the list over the customer, Add customer in the bar under
the thumb, windows as sheets (measured at 390×844 with no scroll).

## Answers
INVALID_VALUE, NOT_FOUND, CUSTOMER_HAS_DEBT, DEBT_OVERPAY, NEGATIVE_VALUE, RATE_MISSING, NOTE_REQUIRED, and the page's own
NAME_REQUIRED, AMOUNT_REQUIRED, plus the shared ones; anything else UNKNOWN.

## Known limit
Dates show in the device's time zone: the session does not carry the business's time zone yet.
