# Logs service (`shared/services/logs.ts`)

What it is for: the change history (`LogsDb`): `page` (the Change history table: list_logs, 50 a page, sorted and
counted by the database, TABLE READ RULE), `list` (the Dashboard's
latest changes; filters: since when, who: a staff id or "system", which table, older than an id; newest first) and
`people` (for the person chip). `fieldChange` reads a details value: {old_value, new_value} or the
value saved. Reads only; list_logs and the log_staff_read policy give each login the rows the LOG READ RULE allows. `supabase/logs.ts`. Tested on real rows in `supabase/logs.int.test.ts` on the development
database (NO DUMMY DATA RULE); no pretend version.
