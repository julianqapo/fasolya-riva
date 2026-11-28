# Settings (`apps/staff/app/(shared)/settings/`)

What it is for: the currencies the business takes and their rates to the base currency, and closing the business for
good. Every business type uses it; owner only (the database refuses others).

- Data: `shared/services/settings.ts` (`page`: list_currencies, sorted, counted and paged by the database, TABLE READ RULE;
  `currencies`, `addCurrency`, `updateCurrency`, `deleteCurrency`, `setRate`,
  `closeBusiness`): reads `currency`, `exchange_rate`; writes only through add_currency, update_currency, delete_currency,
  set_exchange_rate, close_business.

## What the owner sees and does
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Top bar:** **+ Currency** at its end (the phone: under the large title).
- **Currencies:** the shared Table (Currency, Symbol, Decimals, Rate read the natural way: "1 USD = 1,310 IQD"; Base or
  Off at the end), sorted by the heading tapped, 50 at a time; "2 of 2 currencies" under it. A switched-off one is faded.
- **Close the business:** set apart at the foot, in red: "Everything is kept; no one can sell any more."
- **The currency picked** (the detail column; the first until one is tapped): Base currency, Taken at the counter or
  Switched off; its symbol, decimals and rate; **Taken at the counter** as a switch saved the moment it is turned (the
  base always stays on); **Remove**, **Set rate**, **Edit**.
- **Windows** (ADD AND CHANGE IN A WINDOW): a currency (code, symbol, decimals 0–4 as pills; the code and decimals stay
  once money uses it: CURRENCY_LOCKED), remove (a warning; a currency money uses cannot be removed: CURRENCY_IN_USE), its
  rate (which way round you say it, then the number: the database keeps it with 15 decimals, RATE PRECISION RULE), closing
  (a warning, the email re-sign-in it needs: OWNER REAUTH RULE, and typing a word to confirm). The studio's closing window
  asks for an email password, but owners have none (EMAIL CODE LOGIN RULE), so the word and the fresh email sign-in stay.

## Each device
Large screen: the table, its legend and closing the business beside the currency picked (340px column). Tablet: the
currencies as one list with its sort picker. Phone: the list and closing the business, then the currency with Back.
Measured with no page scroll at 390×844, 820×1180 and 1180×820.

## Answers
INVALID_VALUE, NOT_FOUND, CURRENCY_LOCKED, BASE_CURRENCY_DELETE, CURRENCY_IN_USE, REAUTH_NEEDED, LOGIN_AGAIN, and the
page's own RATE_REQUIRED, CODE_REQUIRED, CONFIRM_REQUIRED, plus the shared ones; anything else UNKNOWN.

## Not here yet
The business's location (set_business_location), saved order notes (add_shortcut_order), printers (set_menu_printer) and
the owner's POS login (set_owner_pos_login) get their parts of this page next.
