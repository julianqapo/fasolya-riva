// shop-pc/server/src/start/lifecycle.ts — the shop PC from install to work, one step after the other (CLAUDE.md section 2,
// Installation and pairing; design notes LOCAL START RULE; sql/RULES.md SWITCH FROM CLOUD TO HYBRID):
//   unpaired → (a staff member asks on the setup page) → waiting → (the owner approves) → approved
//   → (the owner switches to the shop PC; or the business is already hybrid) → preparing: the copy (download.ts)
//   → ready: logins and orders, the sync worker (sync.ts), the hourly jobs (hourly.ts) and the old Log rows in the background
//   → replaced: a newer PC was approved, or the owner went back to the cloud during the switch; it stops for good.
//   The move back to the cloud (SYNC BARRIER) is different: the PC goes from ready to approved and carries on in cloud mode.
// A business that works on the cloud (approved, no switch asked): the PC passes every request on to the cloud (proxy.ts),
// prints from the cloud, and shares one cloud subscription of the bills with every tablet (cloud mode with a shop PC).
// It asks the cloud every 5 seconds while it waits for the owner, every 15 while it copies, and every 30 minutes otherwise
// (fresh logins each day: pairing.ts); a try that failed is made again within a minute. Approved, it hears live that the owner
// asked to switch to it (owner, 2026-12-02; business_sync, 0204) and asks at once; a message lost: at the next reconnect, at
// Check now on the setup page, or at the 30 minutes. Why: asking every 15 seconds was 173,000 requests a month per shop for a
// tap made once. The setup page shows status().
import type { Database } from "../database/db.ts";
import type { Cloud } from "../cloud/cloud.ts";
import { PairingError, type Pairing } from "./pairing.ts";
import { downloadBusiness, downloadLog, DownloadError, logCopied, logDownloadUntil, type Progress } from "./download.ts";
import { startSync, type MoveState, type Sync } from "../cloud/sync.ts";
import { startLogPush, type LogPush } from "../cloud/logs.ts";
import { startPrinting, type Printing } from "../printing/print.ts";
import { startHourly, type Hourly } from "../database/hourly.ts";
import { startPhotoWorker, type PhotoProgress, type PhotoStore, type PhotoWorker } from "../cloud/photos.ts";
import { emptyDatabase } from "./fresh.ts";
import { migrate } from "../database/migrate.ts";
import { CloudError } from "../cloud/cloud.ts";
import { asAway } from "../database/db.ts";
import { failed, jobFailed } from "../tablets/guard.ts";

/** Why the first copy failed, as a code the setup page has words for; UNKNOWN only for what nobody foresaw. */
function problemOf(e: unknown): string {
  if (e instanceof DownloadError || e instanceof CloudError) return e.code;
  const code = (e as { code?: unknown } | null)?.code;
  return code === "53100" || code === "ENOSPC" ? "DISK_FULL" : asAway(e)?.code ?? "UNKNOWN";
}

export type SetupStatus = { stage: string; slug: string | null; asked_by: string | null; asked_at: string | null;
  progress: Progress | null; problem: string | null; move: MoveState;
  /** the photos once the tables are in: fetched of those to fetch, sent of those to send (photos.ts); null when none moves */
  photos: PhotoProgress | null;
  /** TRYING HYBRID AGAIN: this PC may be emptied and paired again (switched off, or the business moved back to the cloud),
   *  and how many of its changes never reached the cloud (null: not counted yet) */
  start_again: { unsent: number | null } | null;
  /** Signing this PC out of its business: available once paired (cloud or hybrid), switched off, closed, or holding an old copy */
  sign_out: { unsent: number | null; hybrid: boolean; needs_login: boolean; local_copy: boolean } | null };

export function startLifecycle(opts: { db: Database; dbUrl: string; adminUrl: string; migrationsDir: string; pairing: Pairing; cloud: Cloud; syncCloud: Cloud;
  /** ready: the work on this PC's own copy began; moved: it ended, the business works on the cloud again */
  onReady: () => void; onMoved?: () => void; log?: (m: string) => void;
  /** this program's version (config.version), told to the cloud by the log worker for the admin app; empty while developing */
  version?: string;
  /** this PC's own work ended for good: switched off (replaced), closed business, or emptied for TRYING HYBRID AGAIN /
   *  sign-out. What main.ts started at onReady stops too (the app orders, "Ask for the bill" and the online payments). Why:
   *  they went on asking the cloud every 20 seconds to 5 minutes, refused every time, for as long as the program ran. Example:
   *  Riva's old laptop, replaced on Monday, still called the cloud three times a minute on Friday */
  onStopWork?: () => void;
  /** true while an app order the cloud approved is not on a bill here yet: the move back to the cloud waits (sync.ts) */
  appOrdersWaiting?: () => Promise<boolean>;
  /** prints on the printer with this hardware id (printers.ts) */
  send: (hardwareId: string, bytes: Buffer) => Promise<void>;
  /** the business's time zone, for the tickets (zone.ts) */
  zone: () => Promise<string | null>;
  /** the PC's photo folder: a hybrid business's photos are kept here and sent to the cloud (photos.ts) */
  photos?: PhotoStore;
  /** cloud mode: a change the cloud reported, for the tablets' live updates (live.ts deliver) */
  onCloudChange?: (c: { id_business: number; table: string | null; op: "INSERT" | "UPDATE" | "DELETE" }) => void;
  /** the copy just stopped because this PC's program is older than the cloud: the new version is looked for now, not at the next hour */
  onOlder?: () => void;
  /** this PC serves another business than when the program started (started again, then approved for it): the program starts
   *  once more (main.ts), and nothing else is done here before that */
  onOtherBusiness?: () => void;
  /** this PC was signed out of its business: its TLS certificate, HTTPS listener and emergency door stop (main.ts) */
  onSignOut?: () => void;
  /** the first copy (download.ts); a test passes its own so the steps around it can be tried without a database */
  download?: typeof downloadBusiness;
  /** the old Log rows after it (download.ts); a test passes its own, for the same reason */
  downloadLog?: typeof downloadLog;
  /** whether the old Log rows are here already (download.ts); a test passes its own, for the same reason */
  logCopied?: typeof logCopied;
  /** the saved pre-hybrid cloud Log cutoff (download.ts, 0410); a test passes its own, for the same reason */
  logDownloadUntil?: typeof logDownloadUntil;
  /** the sync worker (sync.ts); a test passes its own so replaced/closed teardown can be verified without a database */
  startSync?: typeof startSync;
  /** true once the cloud verified this PC's OS clock is within 5 minutes of real time (clock.ts: trusted); guards hourly.ts */
  clockTrusted?: () => boolean }) {
  const say = opts.log ?? ((m: string) => console.log(`shop PC: ${m}`));
  const p = opts.pairing;
  let progress: Progress | null = null, problem: string | null = null, preparing = false, sync: Sync | null = null, stopped = false;
  let logs: LogPush | null = null, printing: Printing | null = null, photoWork: PhotoWorker | null = null, hourly: Hourly | null = null;
  const took = new Map<number, Set<string>>();   // the tickets already printed, shared by both print workers (print.ts)
  let timer: NodeJS.Timeout | null = null, round = 0;
  let served = p.identity()?.id_business ?? null;   // the business this program set itself up for

  function startWork() {
    const id = p.identity();
    if (!id || sync || p.stage() !== "ready") return;
    sync = (opts.startSync ?? startSync)({ db: opts.db, dbUrl: opts.dbUrl, cloud: opts.syncCloud, idBusiness: id.id_business,
      onReplaced: () => { p.markReplaced(); opts.onStopWork?.(); void sync?.stop(); sync = null; void logs?.stop(); logs = null; void printing?.stop(); printing = null;
        void photoWork?.stop(); photoWork = null; void hourly?.stop(); hourly = null; },
      onMoved: moveOn, appOrdersWaiting: opts.appOrdersWaiting });
    // the developer's error rows of this PC go to the cloud on their own loop (SYSTEM ERROR LOG SYNC RULE)
    logs ??= startLogPush({ db: opts.db, cloud: opts.cloud, idBusiness: id.id_business, version: opts.version });
    // the order tickets (a restaurant's kitchen and bar) and the bills printer's bills and receipts, from this PC's own database
    // (print.ts, PRINT TICKET RULE, BILL PRINT RULE)
    const asPc = <T>(sql: string, params: unknown[]) => opts.db.asLogin("fasolya_local_server", {}, async (q) => (await q(sql, params)).rows[0]?.r as T);
    printing = startPrinting({ send: opts.send, zone: opts.zone, type: () => opts.pairing.state().type, took, source: {
      jobs: () => asPc("SELECT public.list_print_jobs($1) AS r", [id.id_business]),
      mark: (ids) => asPc("SELECT public.mark_lines_printed($1, $2::bigint[]) AS r", [id.id_business, ids]),
      bills: () => asPc("SELECT public.list_bill_prints($1) AS r", [id.id_business]),
      markBill: (bill, since) => asPc("SELECT public.mark_bill_printed($1, $2, $3::timestamptz) AS r", [id.id_business, bill, since]) } });
    // the photos: sent to the cloud after their rows, fetched from it when this PC lacks them (photos.ts, IMAGE SYNC RULE)
    // after the tables, never before: the business already works while they come (owner, 2026-12-01)
    if (opts.photos) photoWork = startPhotoWorker({ db: opts.db, cloud: opts.cloud, idBusiness: id.id_business, store: opts.photos,
      report: (x) => opts.cloud.rpc("report_local_server", { p_copied: null, p_to_copy: null, p_unsent: null, p_photos_fetched: x.fetched,
        p_photos_to_fetch: x.to_fetch, p_photos_sent: x.sent, p_photos_to_send: x.to_send }) });
    // the nightly recount, the monthly figures, the clean-ups (hourly.ts): for a hybrid business only this PC does them;
    // time-sensitive steps wait until the PC's clock is verified against the cloud (clock.ts: trusted)
    hourly = startHourly({ adminUrl: opts.adminUrl, db: opts.db, cloud: opts.cloud, idBusiness: id.id_business, clockTrusted: opts.clockTrusted });
    void copyLog(id.id_business, sync);
    opts.onReady();
  }

  /** The step below, until it is done: a disk that is full for a moment must not leave the kitchen without tickets. */
  function moveOn() {
    void carryOnForTheCloud().catch((e) => { failed("the move to the cloud", e); if (!stopped) setTimeout(moveOn, 60_000).unref(); });
  }

  /** Moved back to the cloud (SYNC BARRIER): the work on this PC's own copy ends, then cloud mode begins at once, so tickets
   *  keep printing and tablets keep their address. The local print worker is waited for first: two at once could both print
   *  a ticket. A crash before this: the database says it moved (sync_barrier_end), so the next start begins in cloud mode. */
  async function carryOnForTheCloud() {
    await printing?.stop(); await logs?.stop(); await photoWork?.stop(); await hourly?.stop();
    printing = null; logs = null; photoWork = null; hourly = null; sync = null;
    p.markMoved();
    opts.onMoved?.();
    say("the business works on the cloud now; this PC prints from it and passes the tablets' requests on");
    if (timer) clearTimeout(timer);
    await tick();
  }

  /** LOCAL START RULE step 5, in the background, until it is done (business_sync.is_log_download_done): a try that fails is made
   *  again in 5 minutes, from the page it stopped at (`from`), as long as this PC works on its own copy (`work`); a restart
   *  goes on too, skipping the rows already here up to the saved pre-hybrid cutoff (`business_sync.log_download_until`, 0410).
   *  Why: until it is done the business cannot move back to the cloud (SYNC BARRIER). Example: the internet dropped for a minute
   *  on the first evening, and three weeks later Riva's move was refused, until someone happened to restart the PC. */
  async function copyLog(idBusiness: number, work: Sync, from = 0) {
    if (stopped || sync !== work) return;
    try {
      // done long ago (every start after the first days): nothing is asked of the cloud (0329). Before, every start asked it to
      // count every table of the business, for nothing, and a count longer than the cloud allows failed every 5 minutes for good
      if (await (opts.logCopied ?? logCopied)(opts.adminUrl, idBusiness)) return;
      // use the pre-hybrid cutoff saved during the first copy (0410) so new local Log rows synced up to the cloud never raise
      // the target and trick downloadLog into skipping old history; fall back to the cloud only if a PC upgraded from before 0410
      let logMaxId = await (opts.logDownloadUntil ?? logDownloadUntil)(opts.adminUrl, idBusiness);
      if (logMaxId === null) {
        const list = await opts.cloud.rpc<{ log_max_id: number }>("download_rows", { p_table: null, p_offset: 0, p_count: false }, {});
        logMaxId = list.log_max_id;
      }
      const n = await (opts.downloadLog ?? downloadLog)({ adminUrl: opts.adminUrl, cloud: opts.cloud, idBusiness, logMaxId,
        from, onPage: (next) => { from = next; } });
      if (n !== null) say(`old change history copied (${n} rows)`);
    } catch (e) {
      if (stopped || sync !== work) return;
      if (e instanceof DownloadError) say(`change history copy: again in 5 minutes: ${e.message}`);
      else jobFailed(say, "copying the old change history", e);
      setTimeout(() => void copyLog(idBusiness, work, from), 5 * 60_000).unref();
    }
  }

  /** LOCAL START RULE: how far the copy is, to the cloud too (report_local_server), so the owner's Shop PC card shows the
   *  same percentage: every 2 seconds at most, and always the last one (a failure only waits for the next). */
  let reportedAt = -Infinity;
  async function reportCopy(x: Progress, last = false) {
    if (x.total === null || (!last && performance.now() - reportedAt < 2_000)) return;
    reportedAt = performance.now();
    await opts.cloud.rpc("report_local_server", { p_copied: x.rows, p_to_copy: x.total, p_unsent: null }).catch(() => undefined);
  }

  async function prepare() {
    const id = p.identity();
    const s = p.state();
    if (!id || preparing) return;
    preparing = true;
    try {
      const switching = s.switch_requested_to === "hybrid";
      say(`copying ${id.slug} from the cloud`);
      const done = await (opts.download ?? downloadBusiness)({ adminUrl: opts.adminUrl, cloud: opts.cloud, idBusiness: id.id_business, idLocalServer: s.id_local_server,
        freeze: switching && s.sync_type === "cloud", onProgress: (x) => { progress = x; void reportCopy(x); } });
      if (progress) await reportCopy({ ...progress, rows: done.rows, total: progress.total === null ? null : done.rows }, true);
      // only now does the cloud stop waiting; refused when the owner went back to cloud meanwhile (SERVER_REPLACED). Once
      // the cloud has it, the next renewal shows no switch any more, so a retry after a lost answer only opens the PC
      if (switching) await opts.cloud.rpc("switch_step", { p_step: "hybrid_started" });
      await p.markReady();
      problem = null;
      say(`ready: ${done.rows} rows copied`);
      startWork();
    } catch (e) {
      const before = problem;
      problem = problemOf(e);
      // not at every try (one each 15 seconds); told again after the internet was away
      if (problem === "PC_OLDER" && before !== problem) opts.onOlder?.();
      if (problem === "SERVER_REPLACED") p.markReplaced();
      say(`copy failed (${problem}): ${(e as Error).message}; trying again`);
      // a refused copy has its own words and way out on the setup page; a cause nobody foresaw is the developer's
      if (!(e instanceof DownloadError)) jobFailed(say, "the first copy of the business", e);
    } finally {
      preparing = false;
    }
  }

  /** Cloud mode with a shop PC: the business works on the cloud, this PC is approved, and no switch is asked (a PC that moved
   *  back keeps it until it is started again: it cannot copy before). */
  const cloudMode = () => p.stage() === "approved" && p.state().sync_type === "cloud" && (!p.state().switch_requested_to || p.state().moved);
  let cloudWork: { stop(): Promise<void> } | null = null;
  /** Prints from the cloud, and listens once to the cloud's bills for every tablet (never one subscription per tablet). */
  function startCloudWork() {
    const id = p.identity();
    if (!id || cloudWork) return;
    const work = startPrinting({ send: opts.send, zone: opts.zone, type: () => opts.pairing.state().type, took, sleepMs: 60_000, source: {   // the cloud says when an order changed (below)
      jobs: () => opts.cloud.rpc("list_print_jobs_cloud", {}),
      mark: (ids) => opts.cloud.rpc("mark_lines_printed_cloud", { p_ids: ids }),
      bills: () => opts.cloud.rpc("list_bill_prints_cloud", {}),
      markBill: (bill, since) => opts.cloud.rpc("mark_bill_printed_cloud", { p_id_reservation: bill, p_since: since }) } });
    // the tables the staff app follows live (bills.ts, online-orders.ts, bookings.ts); a reconnect makes every screen read again. An order
    // line wakes the printer for its ticket, a bill for its bill or receipt (someone asked for it, it closed)
    const prints = (table: string) => table === "reservation_order" || table === "reservation";
    const stops = ["reservation", "reservation_order", "reservation_order_pending", "booking"].map((table) => opts.cloud.watch(table,
      (op) => { opts.onCloudChange?.({ id_business: id.id_business, table, op }); if (prints(table)) work.wake(); },
      () => { opts.onCloudChange?.({ id_business: id.id_business, table: null, op: "UPDATE" }); if (prints(table)) work.wake(); }));
    // the owner asked to switch to this PC: heard live, and looked at again whenever the connection comes back
    stops.push(opts.cloud.watch("business_sync", () => void look(), () => void look()));
    // this PC's own error rows reach the developer here too (its certificate not renewed: errorlog.ts)
    const errors = startLogPush({ db: opts.db, cloud: opts.cloud, idBusiness: id.id_business, version: opts.version });
    cloudWork = { async stop() { for (const s of stops) s(); await errors.stop(); await work.stop(); } };
    say("cloud mode: printing from the cloud, passing the tablets' requests on");
  }

  /** A PC that may start again: switched off, its business moved back to the cloud, or its
   *  database holds another business or an older copy, which the copy refuses (LOCAL_NOT_EMPTY): only emptying it helps. */
  const mayStartAgain = () => p.stage() === "replaced" || (p.stage() === "approved" && p.state().moved)
    || (p.stage() === "preparing" && problem === "LOCAL_NOT_EMPTY");
  /** A PC that may be signed out of its business: paired (cloud or hybrid), switched off, closed, or holding an old copy. */
  const maySignOut = () => p.stage() === "approved" || p.stage() === "ready" || p.stage() === "replaced" || p.stage() === "closed"
    || (p.stage() === "preparing" && problem === "LOCAL_NOT_EMPTY");
  const hasLocalCopy = () => p.stage() !== "closed" && (p.stage() === "ready" || (p.stage() === "replaced" && p.state().local_ready)
    || (p.stage() === "approved" && p.state().moved) || (p.stage() === "preparing" && problem === "LOCAL_NOT_EMPTY"));
  let unsent: number | null = null, counting = false;
  /** Its changes that never reached the cloud, counted in the background for the setup page (asked every second). */
  function countUnsent() {
    const id = p.identity();
    if (!id || counting) return;
    counting = true;
    void opts.db.asLogin("fasolya_local_server", {}, async (q) => (await q("SELECT public.count_unsent_sync_rows($1) AS n", [id.id_business])).rows[0].n)
      .then((n) => { unsent = Number(n); }, () => undefined).finally(() => { counting = false; });
  }

  // each round schedules the next; a round started by ask() makes an older one in flight stop there (one loop only)
  async function tick(mine = ++round) {
    if (stopped) return;
    // a look that fails halfway still has its next one, in a minute: the loop never ends by itself
    let next: number | null = 60_000;
    try { next = await lookOnce(mine); } catch (e) { failed("the PC's look at the cloud", e); }
    if (next === null || mine !== round || stopped) return;
    timer = setTimeout(() => void tick(), next);
  }
  /** One look: the logins renewed, the work of this stage started or stopped; how long until the next (null: a newer look took over). */
  async function lookOnce(mine: number): Promise<number | null> {
    let offline = false;
    try {
      await p.renew(p.stage() === "approved" || p.stage() === "preparing");
      problem = problem === "CLOUD_UNREACHABLE" || problem === "LOGIN_UNAVAILABLE" ? null : problem;
    } catch (e) {
      offline = true;
      problem = e instanceof PairingError ? e.code : "CLOUD_UNREACHABLE";
    }
    // another business: what was set up for the first one (its address and certificate, its time zone) would stay. Example: Adam
    // took over Riva's PC; it went on answering as riva.local.fasolya.com and none of his tablets could open it
    const now = p.identity()?.id_business ?? null;
    if (served !== null && now !== null && now !== served) { opts.onOtherBusiness?.(); return null; }
    served ??= now;
    const stage = p.stage();
    // the owner asked to switch here again: the old copy must go first, and the setup page says so
    if (p.state().moved && stage === "approved") {
      if (p.state().switch_requested_to === "hybrid") problem = "LOCAL_NOT_EMPTY";
      else if (problem === "LOCAL_NOT_EMPTY") problem = null;
    }
    if (cloudMode() && !cloudWork) { await logs?.stop(); logs = null; startCloudWork(); }   // the cloud work has its own
    else if (!cloudMode() && cloudWork) { await cloudWork.stop(); cloudWork = null; }
    // the error rows go from the first copy on. Why: they went only once the PC was ready, so a copy that failed at every try told
    // nobody why, and the business waited with the cloud closed for orders
    if (stage === "preparing" && now !== null) { logs ??= startLogPush({ db: opts.db, cloud: opts.cloud, idBusiness: now, version: opts.version }); void prepare(); }
    if (stage === "ready") startWork();
    // its own database must know too, at every look, so one that was not up yet is closed at the next. Why: told at the login's
    // renewal, only this PC's file knew. Example: the old laptop, switched on two days after the new PC was approved, still
    // took an order the cloud never got, and refused its staff the list of unsent changes.
    const id = p.identity();
    if (stage === "replaced" && id)
      await opts.db.asLogin("fasolya_local_server", {}, (q) => q("SELECT public.mark_server_replaced($1)", [id.id_business]))
        .catch((e) => failed("switching this PC off", e));
    if (stage === "replaced" || stage === "closed") {
      opts.onStopWork?.();
      if (sync) { await sync.stop(); sync = null; }
      if (logs) { await logs.stop(); logs = null; }
      if (printing) { await printing.stop(); printing = null; }
      if (photoWork) { await photoWork.stop(); photoWork = null; }
      if (hourly) { await hourly.stop(); hourly = null; }
    }
    if (mine !== round || stopped) return null;
    // a renewal that failed: again in a minute. Why: after a day off the login has run out, and a PC ready before the router
    // waited the half hour, with app orders reaching no tablet
    return stage === "waiting" ? 5_000 : stage === "preparing" ? 15_000 : (stage === "approved" || stage === "ready") && !offline ? 30 * 60_000 : 60_000;
  }
  /** Asks the cloud now. One at a time; asked again meanwhile, once more after it. Why once more: an answer already under way
   *  may be from before the owner's tap, and the next look is 30 minutes away. */
  let looking: Promise<void> | null = null, more = false;
  function look(): Promise<void> {
    if (looking) { more = true; return looking; }
    looking = (async () => {
      do { more = false; if (timer) clearTimeout(timer); await tick(); } while (more && !stopped);
    })().finally(() => { looking = null; });
    return looking;
  }
  void tick();

  return {
    status: (): SetupStatus => {
      const s = p.state();
      const stage = p.stage();
      const canAgain = mayStartAgain();
      const canSignOut = maySignOut();
      if (canAgain || (canSignOut && hasLocalCopy())) countUnsent();
      return { stage, slug: s.slug, asked_by: s.asked_by, asked_at: s.asked_at, progress: stage === "preparing" ? progress : null,
        // "moved" stays, so a tablet that was open during the move can say why it logs in again
        problem, move: stage === "approved" && p.state().moved ? { stage: "moved", sent: 0, total: 0 } : sync?.move() ?? null, photos: photoWork?.progress() ?? null,
        start_again: canAgain ? { unsent } : null,
        sign_out: canSignOut ? { unsent: hasLocalCopy() ? unsent : 0, hybrid: stage === "ready", needs_login: stage !== "closed", local_copy: s.local_ready } : null };
    },
    /** A staff member asks from the setup page; the answer is fetched at once. Refused or no reply: where the PC stands is looked at
     *  now, then every minute (pairing.ts `unsure`), and the page shows it by itself. */
    async ask(slug: string, username: string, password: string) {
      try { await p.ask(slug, username, password); } catch (e) { void look(); throw e; }
      if (timer) clearTimeout(timer);
      await tick();
    },
    startOver() { p.startOver(); problem = null; },
    /** TRYING HYBRID AGAIN: the owner's login empties this PC and asks again (pairing.ts). Changes that never reached the
     *  cloud are erased only once the owner said so (`confirm`; UNSENT_CHANGES until then: the setup page shows the list's
     *  way). */
    async startAgain(username: string, password: string, confirm: boolean) {
      if (!mayStartAgain()) throw new PairingError(409, "INVALID_VALUE");
      const id = p.identity();
      const n = id ? Number(await opts.db.asLogin("fasolya_local_server", {}, async (q) =>
        (await q("SELECT public.count_unsent_sync_rows($1) AS n", [id.id_business])).rows[0].n)) : 0;
      if (n > 0 && !confirm) throw new PairingError(409, "UNSENT_CHANGES");
      await p.startAgain(username, password, async () => {
        opts.onStopWork?.();
        await sync?.stop(); sync = null; await logs?.stop(); logs = null; await printing?.stop(); printing = null;
        await photoWork?.stop(); photoWork = null; await hourly?.stop(); hourly = null; await cloudWork?.stop(); cloudWork = null;
        await emptyDatabase(opts.adminUrl);
        opts.photos?.clear();   // the new copy fetches its photos again
        await migrate(opts.adminUrl, opts.migrationsDir);
        say("emptied for a fresh start; waiting for the owner's approval");
      }).catch((e) => { void look(); throw e; });   // emptied, but the request's answer was lost: as in ask()
      progress = null; problem = null; unsent = null;
      if (timer) clearTimeout(timer);
      await tick();
    },
    /** Signing this PC out of its business: stops every worker, wipes the local database and photos, and leaves the PC
     *  unpaired (no new pairing request). Changes that never reached the cloud are erased only once confirmed (`confirm`;
     *  UNSENT_CHANGES until then). */
    async signOut(req: { username?: string; password?: string; confirm: boolean; here: boolean; address?: string }) {
      if (!maySignOut()) throw new PairingError(409, "INVALID_VALUE");
      const id = p.identity();
      if (hasLocalCopy() && id) {
        const n = Number(await opts.db.asLogin("fasolya_local_server", {}, async (q) =>
          (await q("SELECT public.count_unsent_sync_rows($1) AS n", [id.id_business])).rows[0].n));
        if (n > 0 && !req.confirm) throw new PairingError(409, "UNSENT_CHANGES");
      }
      const ip = req.address || "127.0.0.1";
      await p.signOut({
        username: req.username,
        password: req.password,
        allowWithoutLogin: p.stage() === "closed" && req.here,
        verifyLocal: async (slug, u, pw) => (await opts.db.asLogin("fasolya_login", {}, async (q) =>
          (await q("SELECT public.check_staff_password($1, $2, $3, $4::inet) AS r", [slug, u, pw, ip])).rows[0].r)) as
          { ok: boolean; is_admin?: boolean; code?: string; retry_after?: string | null },
      }, async () => {
        opts.onStopWork?.();
        await sync?.stop(); sync = null; await logs?.stop(); logs = null; await printing?.stop(); printing = null;
        await photoWork?.stop(); photoWork = null; await hourly?.stop(); hourly = null; await cloudWork?.stop(); cloudWork = null;
        await emptyDatabase(opts.adminUrl);
        opts.photos?.clear();
        await migrate(opts.adminUrl, opts.migrationsDir);
        say("signed out and emptied; waiting for a new pairing");
      });
      progress = null; problem = null; unsent = null;
      if (timer) clearTimeout(timer);
      opts.onSignOut?.();
    },
    /** The PC's clock jumped (clock.ts): its cloud logins' end is looked at again now, not in half an hour. */
    clockChanged() { void look(); },
    /** The PC's OS clock is now verified against the cloud (clock.ts): run any waiting nightly recount and cleanup now. */
    clockTrusted() { hourly?.wake(); },
    /** Check now on the setup page: did the owner ask to switch to this PC? */
    check: look,
    ready: () => p.stage() === "ready",
    wake: () => { sync?.wake(); printing?.wake(); photoWork?.wake(); },
    /** cloud: the PC passes every request on (proxy.ts); local: it answers from its own database */
    mode: (): "local" | "cloud" => (cloudMode() ? "cloud" : "local"),
    async stop() { stopped = true; if (timer) clearTimeout(timer); await sync?.stop(); await logs?.stop(); await printing?.stop(); await photoWork?.stop(); await hourly?.stop(); await cloudWork?.stop(); },
  };
}

export type Lifecycle = ReturnType<typeof startLifecycle>;
