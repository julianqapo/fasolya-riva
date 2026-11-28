# Cloud functions (`cloud/functions/`)

The Supabase Edge Functions (CLAUDE.md section 1, group 3). One folder per function.

| Function | What it does | Secrets |
|---|---|---|
| `staff-login` | The signing function (TOKEN SIGNING RULE): a staff or owner POS login (link name + username + password) is checked by `check_staff_password` as the role fasolya_login, with the address the proxy saw (LOGIN TRY LIMIT RULE), and on yes a 12-hour login is signed (STAFF TOKEN RULE). Deployed with JWT checking off: it is how a person without a login gets one. | `FASOLYA_JWT_SECRET`: the project's JWT key (Project Settings > JWT Keys, the legacy JWT secret), set in the dashboard (Edge Functions > Secrets), never in the repo. Without it the function answers LOGIN_UNAVAILABLE and signs nothing. |
| `customer-api` | The customer cloud API (WHO LOGS A FAILED ACTION): every customer write (`WRITES` in `api.ts`: checkout, joining a table, chat, phones, addresses…) is run as the customer's own login (passed on), so the database's checks are exactly a direct call's; a refusal is written to `system_error_log` after the failed action was undone, never with chat text, phones, addresses or push keys. Deployed with JWT checking on. | none of its own (Supabase gives `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_DB_URL`, and `SUPABASE_SERVICE_ROLE_KEY`, used only after an account is deleted: its photo files and, when the database says so, its login). |

| `push-sender` | The cloud's push sender (PUSH RULE): `wake_push_sender` (pg_cron every 10 seconds, through pg_net) calls it when a notification waits in `push_outbox`. It takes batches with `push_batch`, sends each device its notification in its own language with Web Push (`message.ts`: the text and the page a tap opens), and marks each row sent with `push_done`, forgetting devices the push service says are gone; a row whose every device failed for a reason that may pass is tried again 2 minutes later. Deployed with JWT checking off: its own key guards it. | `PUSH_SENDER_KEY` (the same value as the Vault's `push_sender_key`), `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT` (a `mailto:` or `https:` contact for the push services). Each Supabase project's Vault also holds `push_sender_url` (this function's address) and `push_sender_key`, read by `wake_push_sender`. The development project gets its own key pair; the production pair is made at launch. |

Each function keeps the parts that need no server in a plain file with its tests (`login.ts` / `api.ts` and their tests, run by
`npm run check`).
