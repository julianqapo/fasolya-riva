// shared/services/shop-pc.ts — what the staff app needs to make a computer at the business its server (CLAUDE.md
// section 2, Installation and pairing; sql/RULES.md SERVER APPROVAL RULE, SWITCH FROM CLOUD TO HYBRID):
//   - on the cloud, the owner's Shop PC card in Settings: which PC waits and who asked, how far its copy is, whether its
//     changes still arrive (get_local_server_status, from what the PC reports: report_local_server), approve or
//     reject it (approve_local_server, reject_local_server), switch the business to the shop PC, stop that switch while it
//     is still going on (go_back_to_cloud; GO BACK TO CLOUD), and back to the cloud (request_mode_switch; SYNC BARRIER),
//     with how far the move is;
//   - on the shop PC itself, its setup page: where pairing stands, a staff member asking for it, asking again
//     (the PC's own /setup/v1/ calls: shop-pc/server/src/start/lifecycle.ts).
// The pages know only this interface; services.container.ts gives it the real one.

/** The product photos a hybrid shop PC moves once its tables are in (IMAGE SYNC RULE; owner, 2026-12-01: the business works
 *  first, the photos follow with their own bar): fetched from the cloud of those to fetch (a new PC), sent to it of those to
 *  send. */
export type PhotoMoves = { fetched: number; toFetch: number; sent: number; toSend: number };

/** The one photo bar both screens show (ONE LOOK FOR ONE THING): both directions added up, and which words fit ("copied" from
 *  the cloud, "sent" to it, or plain "photos" while both move). Why one bar: a second bar for the few photos added meanwhile
 *  only takes room; the owner wants to know when the photos are done. */
export function photoBar(p: PhotoMoves): { done: number; total: number; kind: "fetched" | "sent" | "both" } {
  const fetching = p.fetched < p.toFetch, sending = p.sent < p.toSend;
  return { done: p.fetched + p.sent, total: p.toFetch + p.toSend, kind: fetching && sending ? "both" : sending ? "sent" : "fetched" };
}

/** This shop PC's version and its next one (shop-pc/server/src/updates/updates.ts), as the PC itself says on its own address:
 *  `available` a newer version (or, after a withdrawal, the one to go back to) and whether it is downloaded (it installs only
 *  with `updateNow`, never by itself); `problem` the last thing that went wrong. */
export type PcVersion = { version: string; available: { version: string; ready: boolean; back: boolean } | null; problem: string | null };

/** The owner's view of the shop PC. `pending`: the PC waiting for the owner's answer, who asked (null when the owner did)
 *  and when; its id is what approve takes, so the owner approves exactly the PC shown. */
export type ShopPcStatus = {
  syncType: "cloud" | "hybrid";
  switchRequestedTo: "cloud" | "hybrid" | null;
  hasServer: boolean;
  approvedAt: Date | null;
  ownerPosLogin: boolean;
  pending: { id: string; requestedBy: string | null; requestedAt: Date } | null;
  /** what the active shop PC last told the cloud (report_local_server): its first copy while under way, else null */
  copy: { rows: number; toCopy: number } | null;
  /** the move back to the cloud while under way: changes sent of those to send (SYNC BARRIER), else null */
  move: { sent: number; toSend: number } | null;
  /** the photos while the active PC still moves some (report_local_server), else null */
  photos: PhotoMoves | null;
  /** the owner's new shop PC password set on the cloud, while the PC has not taken it yet (when it was asked), else null */
  posResetAt: Date | null;
  /** its changes still waiting to reach the cloud (null before it first said), when the cloud last received some, and
   *  when the PC last reached the cloud */
  unsent: number | null;
  lastSyncedAt: Date | null;
  pcSeenAt: Date | null;
  /** worked out on the database's clock: the PC silent for 30 minutes, or its changes not arriving for 30 minutes */
  syncProblem: "OUT_OF_TOUCH" | "STUCK" | "SWITCH_REFUSED" | null;
};

/** Where this PC stands: unpaired (nobody asked), waiting (for the owner), request_gone (the owner said no, or another PC
 *  asked after it), approved (the owner may now switch to it), preparing (copying the business), ready, replaced (a newer
 *  PC was approved: switched off for good), closed (the business was closed). */
export type SetupStage = "unpaired" | "waiting" | "request_gone" | "approved" | "preparing" | "ready" | "replaced" | "closed";
export type SetupStatus = {
  stage: SetupStage;
  slug: string | null;
  askedBy: string | null;
  askedAt: Date | null;
  /** the copy: rows copied of total (null from a cloud that does not say: then tables done of tables shows instead) */
  progress: { tablesDone: number; tables: number; rows: number; total: number | null } | null;
  problem: string | null;    // the last thing that went wrong while it works on its own (CLOUD_UNREACHABLE, LOCAL_NOT_EMPTY, …)
  /** the move back to the cloud on this PC (SYNC BARRIER): still working while it sends ("moving"), locked for the last
   *  changes ("locked"), done ("moved": staff log in again here; the PC prints from the cloud), or stopped ("refused"); null: none */
  move: { stage: "moving" | "locked" | "moved" | "refused"; sent: number; total: number } | null;
  /** the photos once the tables are in, while some still move (photos.ts); null when none does */
  photos: PhotoMoves | null;
  /** TRYING HYBRID AGAIN: this PC may be emptied and paired again (switched off, or its business moved back to the cloud),
   *  with how many of its changes never reached the cloud (null: not counted yet); null when it may not */
  startAgain: { unsent: number | null } | null;
  /** Signing this PC out of its business: empties this PC and leaves it unpaired; null when unpaired or waiting */
  signOut: { unsent: number | null; hybrid: boolean; needsLogin: boolean; localCopy: boolean } | null;
  /** emergency mode (hybrid, CLAUDE.md section 2, Local address and HTTPS step 5): the name this PC announces on the Wi-Fi,
   *  its address there, and its plain door: closed (a normal day), open (the internet's name cannot be found), back (it
   *  works again; the door shuts in 5 minutes); null when this PC has no door (not a hybrid PC at work) */
  emergency: { name: string; address: string | null; state: "closed" | "open" | "back" } | null;
  /** the PC's network cards on the shop's network and the one tablets reach it on (shop-pc/server/src/network/network.ts): the
   *  chosen card (null: none chosen, or gone), the one that leads to the router (recommended), the address in use, and ask:
   *  several cards and none chosen; null from a PC that does not say */
  network: { cards: { name: string; address: string }[]; chosen: string | null; recommended: string | null; address: string | null; ask: boolean } | null;
  /** this PC's clock is more than 5 minutes off the cloud's (LOCAL CLOCK RULE): what is saved gets a wrong date. `problem` is
   *  then CLOCK_WRONG, unless it already names something else than the internet */
  clockWrong: boolean;
  /** a version downloaded and ready for the owner's Update now (`back`: this one was withdrawn, the ready one is before it) */
  update: { version: string; back: boolean } | null;
  /** this page is open on the PC itself and the PC does not work yet: whoever sits there may install it (`updateThisPc`) */
  updateHere: boolean;
  /** why the next version cannot be downloaded or saved (a code, as PcVersion.problem), e.g. UPDATE_DISK_FULL */
  updateProblem: string | null;
};

/** UNSENT CHANGES (a switched-off shop PC): one action never sent to the cloud, as the change history holds it, with its
 *  dish's names (an order line) and the currency of its money. */
export type UnsentEntry = { id: number; table: string; recordId: number | null; action: string; details: Record<string, unknown>;
  who: { id: number | null; name: string | null; isOwner: boolean }; at: Date; product: Record<string, string> | null;
  currency: { code: string } | null };
/** One card: a bill's actions together (its table number, kind and opening time), or one other action alone. */
export type UnsentCard = { bill: { id: number; place: number | null; orderType: string | null; openedAt: Date | null } | null; entries: UnsentEntry[] };

export interface ShopPcDb {
  /** The owner's Shop PC card. Errors: NO_PERMISSION (owner only), CLOUD_ONLY (on the shop PC's own address). */
  status(): Promise<ShopPcStatus>;
  /** Approves the waiting PC; any older one stops for good. Errors: EMAIL_LOGIN_NEEDED (only the owner's email login, at
   *  any time; 0313), SERVER_NOT_PENDING (another PC asked since: look again), SERVER_ELSEWHERE (it is another business's server),
   *  NO_PERMISSION. */
  approve(id: string): Promise<void>;
  /** Says no to the waiting PC. Errors: SERVER_NOT_PENDING, NO_PERMISSION. */
  reject(): Promise<void>;
  /** Disconnects the approved shop PC while the business works on the cloud (no switch in progress). Errors: EMAIL_LOGIN_NEEDED,
   *  INVALID_VALUE (in hybrid mode or switching), NOT_FOUND (no PC connected), NO_PERMISSION. */
  disconnect(): Promise<void>;
  /** Switches the business to the shop PC: the PC freezes the cloud and copies the business. Errors: EMAIL_LOGIN_NEEDED,
   *  INVALID_VALUE (the owner's POS login is not set, or no PC is approved), NO_PERMISSION. */
  switchToShopPc(): Promise<void>;
  /** Moves the business back to the cloud (SYNC BARRIER): the shop PC sends what waits, then the cloud takes over. Errors: EMAIL_LOGIN_NEEDED, INVALID_VALUE (already on the cloud), NO_PERMISSION. */
  moveToCloud(): Promise<void>;
  /** Takes back the move back to the cloud before the shop PC finished it (`switchRequestedTo` 'cloud'): the business stays
   *  on its shop PC, which stops the move within 30 seconds; a lock already on comes off within 5 minutes. Errors:
   *  SWITCH_FINISHED (the move is over: the cloud took over, or it was taken back already), NO_PERMISSION. */
  cancelMove(): Promise<void>;
  /** GO BACK TO CLOUD, while a switch to the shop PC is still going on (`switchRequestedTo` 'hybrid'): the cloud takes orders
   *  again at once, and that PC is switched off at its next word with the cloud. Errors: EMAIL_LOGIN_NEEDED, SWITCH_FINISHED (the
   *  switch is over: the PC took over, or it was stopped already), SWITCH_BUSY (try again), NO_PERMISSION. */
  goBackToCloud(): Promise<void>;
  /** On a switched-off shop PC: what people did there that never reached the cloud, oldest first (the owner and staff with
   *  view_reports see everyone's, others their own). Errors: INVALID_VALUE (this PC is not switched off), LOGIN_AGAIN,
   *  STAFF_INACTIVE, NO_PERMISSION. */
  unsentChanges(): Promise<{ total: number; cards: UnsentCard[] }>;
  /** The setup page, on the shop PC. From another device the PC asks for a staff login (LOGIN_AGAIN); on this computer
   *  it answers with none, so the installer page works before anyone has logged in. */
  setupStatus(): Promise<SetupStatus>;
  /** A staff member asks for this PC. Errors: WRONG_LOGIN, LOGIN_BLOCKED, STAFF_INACTIVE, BUSINESS_CLOSED,
   *  CLOUD_UNREACHABLE, ALREADY_PAIRED. */
  ask(slug: string, username: string, password: string): Promise<SetupStatus>;
  /** TRYING HYBRID AGAIN, on a PC switched off or whose business moved back to the cloud: the owner's username and
   *  password (checked by the cloud) empty this PC, which then asks to become the server again. `confirm` once the owner
   *  saw that changes never reached the cloud. Errors: OWNER_ONLY, UNSENT_CHANGES (not confirmed), WRONG_LOGIN,
   *  LOGIN_BLOCKED, INVALID_VALUE (this PC still works), CLOUD_UNREACHABLE. */
  startAgain(username: string, password: string, confirm: boolean): Promise<SetupStatus>;
  /** Signs this PC out of its business: stops all work, wipes its database and photos, and leaves it unpaired.
   *  When the business is already closed, no login is needed at the PC itself. Errors: OWNER_ONLY, UNSENT_CHANGES,
   *  WRONG_LOGIN, LOGIN_BLOCKED, INVALID_VALUE, CLOUD_UNREACHABLE. */
  signOutPc(opts: { username?: string; password?: string; confirm: boolean }): Promise<SetupStatus>;
  /** On the shop PC's own address: its version and the next one; null on the cloud (and on a PC set up by hand). */
  pcVersion(): Promise<PcVersion | null>;
  /** Update now (the owner, on the shop PC's address): the PC finishes its printing and starts the new version; tablets
   *  show "server offline" for a few seconds. Errors: OWNER_ONLY, NO_UPDATE (none is ready), UPDATE_DISK_FULL, UPDATE_NOT_SAVED
   *  (the PC cannot save it), CLOUD_ONLY (on the cloud),
   *  CLOUD_UNREACHABLE (a business on the cloud: the PC asks the cloud who the owner is). */
  updateNow(): Promise<void>;
  /** Update now on the setup page, at a PC that does not work yet (nobody can log in there): no login, only on the PC itself.
   *  Errors: OWNER_ONLY (from another device, or the PC works by now), NO_UPDATE (none is ready), UPDATE_DISK_FULL, UPDATE_NOT_SAVED. */
  updateThisPc(): Promise<void>;
  /** On the shop PC's setup page: the network card tablets reach it on (no login at the PC itself; from a tablet the
   *  owner's login). Errors: LOGIN_AGAIN (log in on this PC first), OWNER_ONLY (a waiter), INVALID_VALUE (that card is not
   *  on the PC now), CLOUD_UNREACHABLE (as updateNow). */
  chooseNetwork(card: string): Promise<SetupStatus>;
  /** Check now, on the shop PC's setup page: the PC asks the cloud at once whether the owner switched to it, and answers where
   *  it stands then (`problem` CLOUD_UNREACHABLE when the cloud did not answer). */
  check(): Promise<SetupStatus>;
  /** After the owner said no: ask again (maybe for another business). */
  startOver(): Promise<SetupStatus>;
}

/** The address staff open on their tablets (owner, 2026-12-05): the secure name while it can be found, since a tablet
 *  installs the app and gets push only there; the PC's number on the Wi-Fi while emergency mode is open, since the name
 *  cannot be found then (the announced .local name beside it for whoever types). "back" means the name works again. A PC
 *  with no emergency mode (a cloud business's) always gets the name. Null before the PC knows its business. Shown on the shop PC's
 *  setup page (apps/staff/app/setup/), tested against the whole program (shop-pc/server/src/tests/shoppc.int.test.ts). */
export function appAddress(st: Pick<SetupStatus, "slug" | "emergency"> | null):
  { down: boolean; link: string; shown: string; also: string | null } | null {
  const e = st?.emergency;
  if (e?.state === "open" && e.address) return { down: true, link: `http://${e.address}/`, shown: `http://${e.address}`, also: `http://${e.name}` };
  if (!st?.slug) return null;
  return { down: false, link: `https://${st.slug}.local.fasolya.com/`, shown: `https://${st.slug}.local.fasolya.com`, also: null };
}
