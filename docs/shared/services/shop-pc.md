# Shop PC service (`shared/services/shop-pc.ts`)

What it is for: making a computer at the business its server (CLAUDE.md section 2, Installation and pairing).

- On the cloud, the owner's **Shop PC** card in Settings: `status()` (`get_local_server_status`: the business's PC and since
  when, the PC waiting with who asked and when, the mode, whether the owner's POS login is set, and what the PC reported:
  `copy` while its first copy runs, `move` (changes sent of those to send) while it moves back to the cloud, `posResetAt`
  (the owner's new shop PC password still waiting for the PC), `unsent`,
  `lastSyncedAt`, `pcSeenAt` and `syncProblem` OUT_OF_TOUCH / STUCK / SWITCH_REFUSED), `approve(id)`
  (`approve_local_server`, exactly the PC shown; EMAIL_LOGIN_NEEDED from the owner's POS login (the email login at any time, 0313), SERVER_NOT_PENDING when another PC
  asked since, SERVER_ELSEWHERE for a PC that is another business's server), `reject()` (`reject_local_server`), `disconnect()` (`disconnect_local_server`, 0409: disconnects the approved PC in cloud mode with no switch in progress; EMAIL_LOGIN_NEEDED, INVALID_VALUE, NOT_FOUND), `switchToShopPc()` (`request_mode_switch('hybrid')`), `goBackToCloud()` (`go_back_to_cloud`, only while that
  switch is still going on, GO BACK TO CLOUD; SWITCH_FINISHED when it is over, SWITCH_BUSY: try again), `moveToCloud()` (`request_mode_switch('cloud')`, SYNC BARRIER;
  INVALID_VALUE when the business is not on its shop PC), `cancelMove()` (`cancel_move_to_cloud`, 0285: takes the move back before
  the cloud took over, any owner login; SWITCH_FINISHED when it is over). On the shop PC's
  own address these answer CLOUD_ONLY: the owner pairs from the cloud address.
- On the shop PC, its setup page: `setupStatus()` (from another device the PC asks for a staff login, LOGIN_AGAIN; on this
  computer it answers with none), `ask(slug, username, password)`, `startOver()`,
  `check()` (Check now: the PC asks the cloud whether the owner switched to it, and answers its status after that),
  `chooseNetwork(card)` (the network card the tablets are on: no login at the PC itself; from a tablet the owner's login,
  OWNER_ONLY for a waiter, LOGIN_AGAIN with none, INVALID_VALUE for a card the PC does not have, CLOUD_UNREACHABLE as for
  `updateNow()` below),
  `updateThisPc()` (Update now on the setup page, at a PC that does not work yet, e.g. PC_OLDER: no login, only on the PC
  itself, where the status says `updateHere`; OWNER_ONLY from anywhere else, NO_UPDATE when none is ready. Why: nobody can log in there),
  `startAgain(username, password, confirm)` (TRYING HYBRID AGAIN: the owner empties a switched-off or moved-back PC; its
  status's `startAgain` says it may, with how many changes never reached the cloud),
  `signOutPc({ username, password, confirm })` (`POST /setup/v1/sign-out`: the owner signs out and wipes this PC — database,
  photos and certificate — leaving it unpaired; its status's `signOut` says whether it is available, how many unsent changes
  exist, whether it is in hybrid mode and whether a password is needed — skipped on localhost when the business is closed), answered by the PC program
  at `/setup/v1/` (never a database). `setupStatus().move` is the move back to the cloud on this PC (moving, locked, moved,
  refused, with changes sent of the total), which the staff app shows on every screen (apps/staff/app/shop-pc-move.tsx);
  moved: a tablet that saw the move is asked to log in again, one opened later is told nothing (the PC serves as before).
  `setupStatus().clockWrong`: this PC's clock is more than 5 minutes off the cloud's (LOCAL CLOCK RULE), which the staff app
  shows the owner on every screen (apps/staff/app/clock-problem.tsx); a waiter sees nothing, since only the owner sets the PC.
  `setupStatus().update`: a version downloaded and waiting for the owner's Update now (`back`: this one was withdrawn), shown to
  the owner on every screen (apps/staff/app/update-notice.tsx). `setupStatus().updateProblem`: why the next version does not
  come (the same codes as `pcVersion().problem`), for the setup page of a PC too old to copy the business.
  `appAddress(setupStatus())` (owner, 2026-12-05): the address the setup page shows staff with its QR code, following the
  internet: `https://<slug>.local.fasolya.com` while the name can be found, the PC's number on the Wi-Fi while `emergency.state`
  is open (docs/staff/setup/README.md, The app's address). Tested against the whole shop PC program and its real status, read
  through this adapter (shop-pc/server/src/tests/shoppc.int.test.ts), never against a status typed into a test (NO DUMMY DATA RULE).
  `unsentChanges()` (list_unsent_changes): on a switched-off PC, what never reached the cloud, a bill's actions on one card
  (the UNSENT CHANGES screen, apps/staff/app/shop-pc-unsent.tsx). Its refusals carry their code like the database's, LOGIN_BLOCKED with its time.
- On the shop PC's own address, Settings' **This shop PC** card (built 2026-12-01): `pcVersion()` (`GET /setup/v1/updates`,
  any staff login: this PC's version, the next one (`ready` once downloaded; `back` for a withdrawn version) and its
  problem code; null on the cloud address and on a PC that was not installed, which has no updates) and `updateNow()`
  (both with the login this device holds, also an owner's email login; `POST /setup/v1/update-now`, the owner: OWNER_ONLY for anyone else, NO_UPDATE when none is ready, UPDATE_DISK_FULL or UPDATE_NOT_SAVED when the PC cannot save it; CLOUD_ONLY on the cloud
  address). For a business that works on the cloud the PC asks the cloud who the owner is: CLOUD_UNREACHABLE without internet. The updates themselves: shop-pc/installer/README.md.
- Implementation: `supabase/shop-pc.ts`. The owner's card is tested on real rows in `supabase/shop-pc.int.test.ts`, on the
  development copy of the cloud database (NO DUMMY DATA RULE): a new owner signs up, a PC asks with a POS login, the owner
  rejects it, approves exactly the one shown (never with a POS login: EMAIL_LOGIN_NEEDED, 0313) asks to switch to it, and goes back to the cloud. The PC's own
  setup page (`/setup/v1/`) is the PC program's, tested in `shop-pc/server/src`. Why: the pretend PC answered what its
  writer expected; the real card showed that a PC the owner asked for names nobody as the asker.
