# Settings service (`shared/services/settings.ts`)

What it is for: the Settings page's currencies and closing (`SettingsDb`): `page` (the currency table: list_currencies, 50 a page, sorted and counted by
the database, TABLE READ RULE), `currencies` (currency with
its exchange_rate),
`addCurrency`, `updateCurrency`, `deleteCurrency`, `setRate` (set_exchange_rate with the way it was typed:
base_per_unit or units_per_base), `closeBusiness` (close_business); `business` (where the business is, the owner's POS
username, the saved notes, and `inSearch` from business_search_listing: false when never chosen, null on the shop PC,
whose database does not have it), `notes` (for the Bill), `cities` (up to 20 from the city list by a name in any language),
`setLocation` (set_business_location), `setSearchListing` (set_search_listing, SEARCH LISTING RULE), `setPosLogin` (set_owner_pos_login), `resetPosPassword` (request_owner_pos_password: a hybrid business's new shop PC
password from the cloud, OWNER PASSWORD FROM THE CLOUD RULE), `addNote` / `removeNote` (add_shortcut_order,
remove_shortcut_order). `supabase/settings.ts`, tested on real rows in `supabase/settings.int.test.ts`: Riva's owner and waiter on the development shop PC
database, through the real shop PC server (`supabase/dev-server.int.ts`; NO DUMMY DATA RULE). No pretend version.
