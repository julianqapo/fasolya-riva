# Settings (`apps/staff/app/(shared)/settings/`)

What it is for: the currencies the business takes and their rates to the base currency, and closing the business for
good. Every business type uses it; owner only (the database refuses others).

- Data: `shared/services/settings.ts` (`currencies`, `addCurrency`, `updateCurrency`, `deleteCurrency`, `setRate`,
  `closeBusiness`): reads `currency`, `exchange_rate`; writes only through add_currency, update_currency, delete_currency,
  set_exchange_rate, close_business.

## What the owner sees and does
- **Currencies:** each with its code, symbol, decimals and its rate read the natural way ("1 USD = 1,310 IQD"); the base
  marked; one with no rate warned (it cannot be used). **Rate**, **Edit**, **Add currency**.
- **The business:** what closing means, in red, and **Close the business**.
- **Windows** (ADD AND CHANGE IN A WINDOW): a currency (code, symbol, decimals 0–4 as pills, Offered, Delete; the code and
  decimals stay once money uses it: CURRENCY_LOCKED), its rate (which way round you say it, then the number: the database
  keeps it with 15 decimals, RATE PRECISION RULE), closing (a warning, the email re-sign-in it needs: OWNER REAUTH RULE,
  and typing a word to confirm).

## Each device
Large screen and tablet: currencies beside the business (3 : 2). Phone: one over the other, Add currency under the thumb.

## Answers
INVALID_VALUE, NOT_FOUND, CURRENCY_LOCKED, BASE_CURRENCY_DELETE, CURRENCY_IN_USE, REAUTH_NEEDED, LOGIN_AGAIN, and the
page's own RATE_REQUIRED, CODE_REQUIRED, CONFIRM_REQUIRED, plus the shared ones; anything else UNKNOWN.

## Not here yet
The business's location (set_business_location), saved order notes (add_shortcut_order), printers (set_menu_printer) and
the owner's POS login (set_owner_pos_login) get their parts of this page next.
