# Logs service (`shared/services/logs.ts`)

What it is for: the change history (`LogsDb`): `list` (filters: since when, who: a staff id or "system", which table, older
than an id; newest first) and `people` (for the filter). `fieldChange` reads a details value: {old_value, new_value} or the
value saved. Reads only; the log_staff_read policy gives each login the rows the LOG READ RULE allows. `supabase/logs.ts`
and `mock/logs.ts`, both tested.
