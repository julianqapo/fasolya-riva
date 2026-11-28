# Settings service (`shared/services/settings.ts`)

What it is for: the Settings page's currencies and closing (`SettingsDb`): `page` (the currency table: list_currencies, 50 a page, sorted and counted by
the database, TABLE READ RULE; `currencyPage` gives the same pages for the pretend service), `currencies` (currency with
its exchange_rate),
`addCurrency`, `updateCurrency`, `deleteCurrency`, `setRate` (set_exchange_rate with the way it was typed:
base_per_unit or units_per_base), `closeBusiness` (close_business). `supabase/settings.ts` and `mock/settings.ts` (tested).
