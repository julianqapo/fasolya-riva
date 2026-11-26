# Cloud functions (`cloud/functions/`)

The Supabase Edge Functions (CLAUDE.md section 1, group 3). One folder per function.

| Function | What it does | Secrets |
|---|---|---|
| `staff-login` | The signing function (TOKEN SIGNING RULE): a staff or owner POS login (link name + username + password) is checked by `check_staff_password` as the role fasolya_login, with the address the proxy saw (LOGIN TRY LIMIT RULE), and on yes a 12-hour login is signed (STAFF TOKEN RULE). Deployed with JWT checking off: it is how a person without a login gets one. | `FASOLYA_JWT_SECRET`: the project's JWT key (Project Settings > JWT Keys, the legacy JWT secret), set in the dashboard (Edge Functions > Secrets), never in the repo. Without it the function answers LOGIN_UNAVAILABLE and signs nothing. |

Each function keeps the parts that need no server in a plain file with its tests (`login.ts`, `login.test.ts`, run by
`npm run check`).
