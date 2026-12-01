# Shop PC service (`shared/services/shop-pc.ts`)

What it is for: making a computer at the business its server (CLAUDE.md section 2, Installation and pairing).

- On the cloud, the owner's **Shop PC** card in Settings: `status()` (`get_local_server_status`: the business's PC and since
  when, the PC waiting with who asked and when, the mode, whether the owner's POS login is set, and what the PC reported:
  `copy` while its first copy runs, `unsent`, `lastSyncedAt`, `pcSeenAt` and `syncProblem` OUT_OF_TOUCH / STUCK), `approve(id)`
  (`approve_local_server`, exactly the PC shown; REAUTH_NEEDED without a fresh email login, SERVER_NOT_PENDING when another PC
  asked since), `reject()` (`reject_local_server`), `switchToShopPc()` (`request_mode_switch('hybrid')`). On the shop PC's
  own address these answer CLOUD_ONLY: the owner pairs from the cloud address.
- On the shop PC, its setup page: `setupStatus()`, `ask(slug, username, password)`, `startOver()`, answered by the PC program
  at `/setup/v1/` (never a database). Its refusals carry their code like the database's, LOGIN_BLOCKED with its time.
- Implementations: the Supabase one (`supabase/shop-pc.ts`) and the pretend one (`mock/shop-pc.ts`: a PC that waits until
  approved, a wrong password, the fresh-login and POS-login checks; tested in `mock/shop-pc.test.ts`).
