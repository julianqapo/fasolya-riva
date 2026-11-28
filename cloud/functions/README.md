# Cloud functions (`cloud/functions/`)

The Supabase Edge Functions (CLAUDE.md section 1, group 3). One folder per function.

| Function | What it does | Secrets |
|---|---|---|
| `staff-login` | The signing function (TOKEN SIGNING RULE): a staff or owner POS login (link name + username + password) is checked by `check_staff_password` as the role fasolya_login, with the address the proxy saw (LOGIN TRY LIMIT RULE), and on yes a 12-hour login is signed (STAFF TOKEN RULE). Deployed with JWT checking off: it is how a person without a login gets one. | `FASOLYA_JWT_SECRET`: the project's JWT key (Project Settings > JWT Keys, the legacy JWT secret), set in the dashboard (Edge Functions > Secrets), never in the repo. Without it the function answers LOGIN_UNAVAILABLE and signs nothing. |
| `customer-api` | The customer cloud API (WHO LOGS A FAILED ACTION): every customer write (`WRITES` in `api.ts`: checkout, joining a table, chat, phones, addresses…) is run as the customer's own login (passed on), so the database's checks are exactly a direct call's; a refusal is written to `system_error_log` after the failed action was undone, never with chat text, phones, addresses or push keys. Deployed with JWT checking on. | none of its own (Supabase gives `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_DB_URL`, and `SUPABASE_SERVICE_ROLE_KEY`, used only after an account is deleted: its photo files and, when the database says so, its login). |

Each function keeps the parts that need no server in a plain file with its tests (`login.ts` / `api.ts` and their tests, run by
`npm run check`).
