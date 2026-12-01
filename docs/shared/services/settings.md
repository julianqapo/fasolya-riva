# Settings service (`shared/services/settings.ts`)

What it is for: the Settings page's currencies and closing (`SettingsDb`): `page` (the currency table: list_currencies, 50 a page, sorted and counted by
the database, TABLE READ RULE; `currencyPage` gives the same pages for the pretend service), `currencies` (currency with
its exchange_rate),
`addCurrency`, `updateCurrency`, `deleteCurrency`, `setRate` (set_exchange_rate with the way it was typed:
base_per_unit or units_per_base), `closeBusiness` (close_business); `business` (where the business is, the owner's POS
username, the saved notes), `notes` (for the Bill), `cities` (up to 20 from the city list by a name in any language),
`setLocation` (set_business_location), `setPosLogin` (set_owner_pos_login), `resetPosPassword` (request_owner_pos_password: a hybrid business's new shop PC
password from the cloud, OWNER PASSWORD FROM THE CLOUD RULE), `addNote` / `removeNote` (add_shortcut_order,
remove_shortcut_order). `supabase/settings.ts` and `mock/settings.ts` (tested).
