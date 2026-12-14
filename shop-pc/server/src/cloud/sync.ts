// shop-pc/server/src/cloud/sync.ts — the sync worker (sql/RULES.md SYNC RULES, SYNC BATCH RULE, RETRY RULE, SYNC POSITION RULE,
// ONE ACTIVE SERVER RULE): every change saved on this PC was queued in the same transaction (sync_queue, fn_sync_enqueue);
// the worker sends the queue to the cloud in order, as the business's sync account (its sync token, SYNC CREDENTIAL RULE),
// through the cloud's one gate, apply_sync_batch.
//   - One worker per business: it holds the business's sync lock (pg_try_advisory_lock(1, id), a two-number name, so it
//     never meets the business lock every write takes) for as long as it runs. A lost connection (PostgreSQL restarting)
//     loses the lock: the worker takes it again every 2 seconds until the database answers and the lock is free; it never gives
//     up. Held by another connection for a minute, the developer is told.
//   - Before each batch it asks the cloud how far it got and sends again what a restored cloud lost (requeue_after_cloud_restore).
//   - Up to 200 rows a batch, the oldest first, batch after batch until nothing is due; then it sleeps until the database
//     wakes it (a new queue row) or 30 seconds pass. A wake-up during a round (its report, the move, the daily comparison)
//     is kept: the next round starts right after it.
//   - A refused batch: the row the cloud names waits for its retry (10 s, 30 s, 1 min, 2 min, then every 5 minutes, forever),
//     the rows before it go at once on their own, the rows after it wait behind it. No internet: the oldest row waits the same way.
//     Saved by the cloud but not marked sent here (this PC's database slow or restarting): no row counts as refused; the rows
//     go again next round (SAVED THERE, NOT MARKED HERE).
//   - Too heavy for the cloud's time (SYNC BATCH RULE): the cloud stops a call after its time limit (Postgres 57014) without
//     saying which row, or this PC's own 60-second wait runs out with the line open (weak internet; cloud.ts: timedOut).
//     No internet at all is not this. Only then the batch is halved (200, 100, 50, ... down to 1 row) and sent again at once; no row counts
//     as refused. Once every row of the batch that was too heavy has gone, batches are 200 again. A single row still too
//     heavy waits for its retry like any refused row, and the stale-queue alert says so. Any other failure never halves.
//   - SERVER_REPLACED: a newer PC was approved, or the business went back to cloud: this PC switches itself off for good.
//   - About every 30 seconds it tells the cloud how many changes still wait here (report_local_server), so the owner's Shop PC
//     card shows them, and warns when this PC stops reaching the cloud or its changes stop arriving. At the same time it
//     checks the oldest change (check_stale_sync_queue, SYNC HEALTH RULE): waiting 30 minutes writes the developer's
//     SYNC_STUCK_ROWS warning, 1 hour a critical one, once each; the log worker (logs.ts) sends them to the cloud.
//   - The daily comparison (SYNC HEALTH RULE): once a day, after the business's midnight, when nothing waits to be sent, it
//     compares each synced table's row count here with the cloud's (get_sync_checksum, a count since 0240); a table that differs writes the
//     developer's SYNC_CHECKSUM_MISMATCH row. A change saved meanwhile throws the result away; it tries again in an hour.
//   - The move back to the cloud (SYNC BARRIER): when the cloud says the owner asked (get_sync_position), it sends what
//     waits while the restaurant keeps working, locks the business once at most 100 changes wait, the oldest was never refused
//     by the cloud (unpaid, a row it refuses: nothing could go, 0284), no app order the cloud approved is still on its way to a
//     bill here (appOrdersWaiting, orders.ts) and no customer's online payment either (get_sync_position, 0307) (sync_barrier_lock), sends
//     the rest, compares every table with the cloud, repairs a table that differs once, and only then lets the cloud take
//     over (switch_step 'finish_to_cloud') and locks this PC's copy for good (sync_barrier_end). No progress for 5 minutes unlocks
//     (sync_barrier_progress), also without internet, and also when the comparison never gets to its end; never once the cloud may
//     have taken over. Still different after the repair refuses the move. Its progress (sent of to send) goes to
//     the owner's card (report_local_server) and to the staff screens on this PC (move(), the setup status).
//   - The owner's new shop PC password set on the cloud (OWNER PASSWORD FROM THE CLOUD RULE): read with the position, put on
//     the owner's row here (apply_owner_pos_password), then the cloud is told (confirm_owner_pos_password). A failure
//     leaves it waiting on the cloud for the next round; applying it twice changes nothing.
import type pg from "pg";
import { openClient, type Database } from "../database/db.ts";
import { CloudError, type Cloud } from "./cloud.ts";
import { failed, jobFailed } from "../tablets/guard.ts";

type QueueRow = { queue_id: number; table_name: string; op: string; payload: unknown };
const BATCH = 200;
const SLEEP_MS = 30_000;
const REPORT_MS = 30_000;   // the card calls the PC out of touch after 30 minutes of silence, so every 30 seconds is plenty
const COMPARE_MS = 3_600_000;   // the daily comparison is tried at most once an hour (SYNC HEALTH RULE)
const COMPARE_LIMIT_MS = 240_000;   // comparing every table in this PC's database: below the 5 minutes that unlock a move
const BARRIER_MS = 1_000;   // while the business is locked for the move and nothing was sent, the worker looks every second
const RELOCK_MS = 2_000;   // the database is not answering (restarting), or the lock is still held: try again for it every 2 seconds
const LOCK_HELD_MS = 60_000;   // held by another connection this long: no longer one that is just closing, so the developer is told
type Comparison = { due: boolean; quiet?: boolean; queue_id?: number; tables?: Record<string, string[]> };
type Position = { last_applied_queue_id: number; sync_type?: string; switch_requested_to?: string | null; switch_requested_at?: string | null;
  pos_reset?: { hash: string; requested_at: string } | null;
  /** during a move: the customers' online payments still on their way to a bill (0307) */
  online_payments_waiting?: number };
type Barrier = { state: string; reason?: string; pending?: number; total?: number | null; tables?: Record<string, string[]> };
/** The move back to the cloud as the staff screens on this PC show it: still working while the queue drains ("moving"),
 *  locked for the last changes and the comparison ("locked"), done ("moved"), or stopped because the copies differ. */
export type MoveState = { stage: "moving" | "locked" | "moved" | "refused"; sent: number; total: number } | null;

export function startSync(opts: { db: Database; dbUrl: string; cloud: Cloud; idBusiness: number; onReplaced: () => void;
  onMoved?: () => void;
  /** true while an app order the cloud approved is not on a bill here yet (orders.ts): the move waits before it locks */
  appOrdersWaiting?: () => Promise<boolean>; log?: (message: string) => void; sleepMs?: number; reportMs?: number; compareMs?: number; barrierMs?: number; relockMs?: number; lockHeldMs?: number }) {
  const say = opts.log ?? ((m: string) => console.log(`sync: ${m}`));
  const asPc = <T>(sql: string, params: unknown[], limitMs?: number) =>
    opts.db.asLogin("fasolya_local_server", {}, async (q) => (await q(sql, params)).rows[0]?.r as T, limitMs);
  const cloudChecksum = async (table: string, columns: string[]) =>
    (await opts.cloud.rpc<{ checksum: string }>("get_sync_checksum", { p_table: table, p_columns: columns }, { quit: quit.signal })).checksum;
  const quit = new AbortController();   // stopping drops a batch under way, so a slow line never holds up a restart
  // asked: a change was queued during the round under way (wake() with no sleep to end), so no sleep after it. Why: that
  // wake-up was lost and the change waited the full 30 seconds, or longer after the daily comparison. Example: a bill closed
  // during the 2 minutes of the comparison reached the owner's screen at home 2.5 minutes late
  let stopped = false, asked = false, wakeUp: (() => void) | null = null, lockClient: pg.Client | null = null, reportedAt = 0, comparedAt = 0;
  let position: Position | null = null, move: MoveState = null, moveTotal = 0, movedReportAt = 0;
  // compared: the furthest a comparison under the lock got, in tables. mayHaveMoved: the cloud may have taken over without this PC
  // having heard it: not known after a start, and while the last step's answer is out
  let compared = 0, mayHaveMoved = true, mayBeLocked = true;
  // size: rows a batch, halved while the cloud runs out of time (SYNC BATCH RULE); heavyUntil: the last row of the batch that
  // was too heavy. Why back to 200 only after it: going back at once sent the same heavy rows again and timed out again
  let size = BATCH, heavyUntil: number | null = null;
  const sleep = (ms: number) => new Promise<void>((resolve) => {
    const t = setTimeout(() => { wakeUp = null; resolve(); }, ms);
    wakeUp = () => { clearTimeout(t); wakeUp = null; resolve(); };
  });

  /** One batch: true when rows were sent (go on at once), false when nothing was due or it failed (sleep). */
  async function once(): Promise<boolean> {
    position = await opts.cloud.rpc<Position>("get_sync_position", {});
    mayHaveMoved = position.sync_type === "cloud";
    if (position.pos_reset) await ownerPassword(position.pos_reset).catch((e) => jobFailed(say, "the owner's new password", e));
    await asPc("SELECT public.requeue_after_cloud_restore($1, $2) AS r", [opts.idBusiness, position.last_applied_queue_id ?? 0]);
    const rows = await asPc<QueueRow[]>("SELECT public.next_sync_batch($1, $2) AS r", [opts.idBusiness, size]);
    if (!rows.length) return false;
    return send(rows);
  }

  async function send(rows: QueueRow[]): Promise<boolean> {
    try {
      // sent_at: this PC's clock now, the same clock its rows' times come from, so the cloud judges "late" on it (0335)
      const sentAt = new Date().toISOString(), sent = rows.map((r) => ({ ...r, sent_at: sentAt }));
      await opts.cloud.rpc("apply_sync_batch", { p_rows: sent }, { quit: quit.signal });
    } catch (e) {
      if (stopped) return false;   // dropped because the PC stops: no row failed, they go again at the next start
      const err = e instanceof CloudError ? e : new CloudError("UNKNOWN", 500, (e as Error).message);
      if (err.code === "SERVER_REPLACED") throw err;
      // TOO HEAVY FOR THE CLOUD'S TIME: nothing was wrong with the rows, so none waits for a retry; half as many go at once.
      // The rows stay 'in_progress' here and next_sync_batch takes them again first. Why: the same 200 rows were sent again
      // and cut off again, forever. Example: after a 3-hour outage, 200 heavy changes took 9 seconds and the cloud allows 8
      if (err.timedOut && rows.length > 1) {
        size = Math.ceil(rows.length / 2);
        heavyUntil = Math.max(heavyUntil ?? 0, rows.at(-1)!.queue_id);
        say(`the cloud ran out of time for ${rows.length} rows; sending ${size} at a time`);
        return true;
      }
      // FAILING ROW: the cloud named it; otherwise (no internet, the cloud down) the oldest row waits
      const failing = err.code === "SYNC_ROW_FAILED" && err.id !== null && rows.some((r) => r.queue_id === err.id) ? err.id : rows[0].queue_id;
      await asPc("SELECT public.fail_sync_row($1, $2, $3) AS r", [opts.idBusiness, failing, `${err.code}: ${err.message}`.slice(0, 2000)]);
      const before = rows.findIndex((r) => r.queue_id === failing);
      say(`row ${failing} refused (${err.code}); ${before} before it go now`);
      if (before > 0) {
        const head = await asPc<QueueRow[]>("SELECT public.next_sync_batch($1, $2) AS r", [opts.idBusiness, before]);
        if (head.length) return send(head);
      }
      return false;
    }
    // The cloud saved them; marking them sent is this PC's own step, outside the refusal above. A failure here (this PC's
    // database slow or restarting) goes to the round's own catch as this PC's fault, and the rows go again next round, which
    // changes nothing on the cloud. Why: it was taken for the cloud refusing row 1. Example: Riva's PC was busy for a moment
    // after table 7's payment reached the cloud; the log said "row 812 refused", and each repeat made that row wait longer
    await asPc("SELECT public.finish_sync_rows($1, $2::bigint[]) AS r", [opts.idBusiness, rows.map((r) => r.queue_id)]);
    // every row of the batch that was too heavy has gone: full batches again
    if (heavyUntil !== null && rows.at(-1)!.queue_id >= heavyUntil) {
      say(`the heavy rows reached the cloud; sending ${BATCH} at a time again`);
      size = BATCH; heavyUntil = null;
    }
    return true;
  }

  /** The changes still waiting here, to the cloud, at most every 30 seconds. A failure (no internet) waits for the next
   *  time; SERVER_REPLACED reaches the worker through its own next call. */
  async function report() {
    if (Date.now() - reportedAt < (opts.reportMs ?? REPORT_MS)) return;
    reportedAt = Date.now();
    await asPc("SELECT public.check_stale_sync_queue($1) AS r", [opts.idBusiness]);
    const unsent = await asPc<number>("SELECT public.count_unsent_sync_rows($1) AS r", [opts.idBusiness]);
    await opts.cloud.rpc("report_local_server", { p_copied: null, p_to_copy: null, p_unsent: unsent });
  }

  /** The owner's new password from the cloud: on the owner's row here, then the cloud forgets it. */
  async function ownerPassword(reset: { hash: string; requested_at: string }) {
    const r = await asPc<{ applied: boolean; reason?: string }>("SELECT public.apply_owner_pos_password($1, $2, $3::timestamptz) AS r",
      [opts.idBusiness, reset.hash, reset.requested_at]);
    await opts.cloud.rpc("confirm_owner_pos_password", { p_requested_at: reset.requested_at });
    say(r.applied ? "the owner's new password from the cloud is in use" : `the owner's password from the cloud was not used (${r.reason})`);
  }

  /** The move's progress to the owner's card: sent of to send, and what still waits (every 2 seconds at most). */
  async function reportMove(left: number) {
    moveTotal = Math.max(moveTotal, left);
    move = { stage: move?.stage === "locked" ? "locked" : "moving", sent: moveTotal - left, total: moveTotal };
    if (Date.now() - movedReportAt < 2_000) return;
    movedReportAt = Date.now();
    await opts.cloud.rpc("report_local_server", { p_copied: moveTotal - left, p_to_copy: moveTotal, p_unsent: left }).catch(() => undefined);
  }

  const timedOut = () => { compared = 0; say("the move to the cloud made no progress for 5 minutes: unlocked, tried again later"); move = null; };

  /** The 5 minutes also count while the cloud cannot be reached. Why: the steps below start by asking the cloud, so an
   *  outage in the middle of the move kept the restaurant locked until the internet was back. Example: it drops on a Friday
   *  at 21:00 with 40 changes left; no table could order for 3 hours. Not while the cloud may have taken over with only its
   *  answer lost (nothing waits here then): unlocking would save orders in two places. */
  async function unlockWhileOffline() {
    if (mayHaveMoved && !await asPc<number>("SELECT public.count_unsent_sync_rows($1) AS r", [opts.idBusiness])) return;
    const p = await asPc<Barrier>("SELECT public.sync_barrier_progress($1, false) AS r", [opts.idBusiness]);
    if (p.state === "timeout") timedOut();
  }

  /** SYNC BARRIER, one step a round: 'idle' (nothing to do now), 'busy' (look again in a second), 'moved' (done for good). */
  async function barrier(): Promise<"idle" | "busy" | "moved"> {
    const pos = position;
    if (!pos) return "idle";
    const id = opts.idBusiness;
    if (pos.sync_type === "cloud") {
      // the cloud took over and this PC stopped before its own last step (a crash, a restart): finish it here. A PC that
      // was never locked (the owner went back to cloud during a switch) is switched off by SERVER_REPLACED instead.
      // true: never the 5-minute unlock here. Example: the internet was away an hour when the cloud took over; unlocked on its
      // return, this PC would take orders the cloud never gets.
      const p = await asPc<Barrier>("SELECT public.sync_barrier_progress($1, true) AS r", [id]);
      if (p.state === "unlocked") return "idle";
      await asPc("SELECT public.sync_barrier_end($1, true, NULL) AS r", [id]);
      move = { stage: "moved", sent: moveTotal, total: moveTotal };
      return "moved";
    }
    if (pos.switch_requested_to !== "cloud") {
      // nobody asks for the move any more (the owner cancelled it, cancel_move_to_cloud): a lock still on is taken off by its
      // own 5 minutes, never left for good
      if (mayBeLocked) mayBeLocked = !["unlocked", "timeout"].includes((await asPc<Barrier>("SELECT public.sync_barrier_progress($1, false) AS r", [id])).state);
      move = null; moveTotal = 0; compared = 0;
      return "idle";
    }
    // an app order the cloud approved whose dishes are not on a bill here yet is finished first: locked, the bill could no
    // longer take them, and the cloud would say approved for food nobody cooks or bills. (orders.ts, finish)
    // a customer's online payment still on the provider's page, or paid and not on its bill here yet (online-payments.ts takes it
    // within 20 seconds): locked, its bill could no longer take it. No new one starts meanwhile (PAYMENTS_PAUSED), so the wait
    // ends within 15 minutes (ONLINE PAYMENT GATEWAY RULE point 11, 0307)
    if (await opts.appOrdersWaiting?.() || (pos.online_payments_waiting ?? 0) > 0) {
      // already locked (it came after the lock: a try the provider confirmed paid after its 15 minutes, which the payment sweep
      // asks about for a day): the lock's own 5 minutes still run, so the restaurant works again and the bill takes it, and the
      // move is tried again after; nothing is compared meanwhile. Why: these waits came before the 5 minutes, so a payment paid
      // after the lock kept the restaurant locked for good. Example: Sara's Qi Card payment is confirmed at 21:20, after the PC
      // locked at 21:16; it could not go on table 4's bill while locked, and the PC waited for it with no waiter able to order
      if (!mayBeLocked) return "idle";
      const w = await asPc<Barrier>("SELECT public.sync_barrier_progress($1, false) AS r", [id]);
      if (w.state === "timeout") timedOut();
      mayBeLocked = !["unlocked", "timeout"].includes(w.state);
      return "idle";
    }
    const l = await asPc<Barrier>("SELECT public.sync_barrier_lock($1, $2::timestamptz) AS r", [id, pos.switch_requested_at ?? null]);
    if (l.state === "refused") { move = { stage: "refused", sent: 0, total: 0 }; return "idle"; }
    mayBeLocked = true;
    if (l.state !== "locked") { await reportMove(l.pending ?? 0); return "idle"; }
    const p = await asPc<Barrier>("SELECT public.sync_barrier_progress($1, false) AS r", [id]);
    if (p.state === "timeout") { timedOut(); return "idle"; }
    if (p.state === "unlocked") return "idle";
    moveTotal = Math.max(moveTotal, p.total ?? 0);
    move = { stage: "locked", sent: 0, total: 0 };
    await reportMove(p.pending ?? 0);
    if (p.state !== "drained") return "busy";
    // step 4: every table against the cloud's copy, the lock's clock kept moving meanwhile, but only by a table no try reached
    // before. Why: a comparison that failed at the same table each time moved the clock each time, so the 5 minutes never came
    // and no table could order until someone called. Example: one table took longer than the cloud allows.
    const cloud: Record<string, string> = {};
    for (const [i, [table, columns]] of Object.entries(p.tables ?? {}).entries()) {
      cloud[table] = await cloudChecksum(table, columns);
      if (i < compared) continue;
      compared = i + 1;
      await asPc("SELECT public.sync_barrier_progress($1, true) AS r", [id]);
    }
    // repaired: this lock's repair was already queued, read from the database (0334), so a restart never repairs twice.
    // Why: it was kept in memory; a PC restarted during a failing move sent every differing table again, the restaurant
    // locked meanwhile (the audit's 14). Each new lock starts with no mark, and every unlock clears it
    const { mismatches, repaired } = await asPc<{ mismatches: string[]; repaired?: boolean }>("SELECT public.sync_barrier_compare($1, $2::jsonb) AS r", [id, JSON.stringify(cloud)], COMPARE_LIMIT_MS);
    if (mismatches.length && !repaired) {
      // in the database's order, parents first (0325): a booking sent before its missing place was refused, and the place
      // waited behind it for good
      // the last table marks the repair done: a PC that stops before it repairs again, whole
      for (const [i, t] of mismatches.entries())
        await asPc("SELECT public.sync_barrier_requeue($1, $2, $3) AS r", [id, t, i === mismatches.length - 1], COMPARE_LIMIT_MS);
      compared = 0;
      say(`moving to the cloud: ${mismatches.join(", ")} differed; sent again once`);
      return "busy";
    }
    if (mismatches.length) {
      // the refusal names the request it refuses (0326), so the next round knows it by that value, never by this PC's clock
      await asPc("SELECT public.sync_barrier_end($1, false, $2::text[], $3::timestamptz) AS r", [id, mismatches, pos.switch_requested_at ?? null]);
      compared = 0;
      move = { stage: "refused", sent: 0, total: 0 };
      say(`the move to the cloud was refused: ${mismatches.join(", ")} still differ`);
      return "idle";
    }
    // the copies match: the cloud takes over (SWITCH_BUSY: another business holds a table a moment; the next round tries again)
    mayHaveMoved = true;
    await opts.cloud.rpc("switch_step", { p_step: "finish_to_cloud" });
    await asPc("SELECT public.sync_barrier_end($1, true, NULL) AS r", [id]);
    move = { stage: "moved", sent: moveTotal, total: moveTotal };
    say("moved to the cloud: this PC's own copy takes no more orders");
    return "moved";
  }

  /** The daily comparison, tried at most once an hour: not due (done today, switched off), something waiting, or a
   *  change saved meanwhile ('busy') all simply wait for the next hour. A failure (no internet) too. */
  async function compare() {
    if (Date.now() - comparedAt < (opts.compareMs ?? COMPARE_MS)) return;
    comparedAt = Date.now();
    const plan = await asPc<Comparison>("SELECT public.start_sync_comparison($1) AS r", [opts.idBusiness]);
    if (!plan.due || !plan.quiet) return;
    const cloud: Record<string, string> = {};
    for (const [table, columns] of Object.entries(plan.tables ?? {}))
      cloud[table] = await cloudChecksum(table, columns);
    const out = await asPc<{ status: string; mismatches?: string[] }>("SELECT public.finish_sync_comparison($1, $2, $3::jsonb) AS r",
      [opts.idBusiness, plan.queue_id, JSON.stringify(cloud)], COMPARE_LIMIT_MS);
    if (out.status === "compared") say(out.mismatches?.length ? `differs from the cloud: ${out.mismatches.join(", ")}` : "the cloud copy matches");
  }

  /** Takes the business's sync lock on a connection of its own; false: another connection holds it. Why again and again: the
   *  lock lives only as long as its connection. Example: PostgreSQL restarts for its fixes (or crashes); the old
   *  connection's loss stopped the whole program, and a worker without its lock could meet a second one. */
  let lockLost = true, heldSince: number | null = null;
  async function takeLock(): Promise<boolean> {
    await lockClient?.end().catch(() => undefined);
    const c = openClient(opts.dbUrl, (e) => {
      if (lockClient !== c || stopped) return;
      lockLost = true;
      say(`lost the database connection that holds the sync lock (${e.message}); taking it again`);
      wakeUp?.();
    });
    lockClient = c;
    await c.connect();
    if (!(await c.query("SELECT pg_try_advisory_lock(1, $1::integer) AS ok", [opts.idBusiness])).rows[0].ok) {
      lockClient = null;
      await c.end().catch(() => undefined);
      return false;
    }
    lockLost = false;
    return true;
  }

  const run = async () => {
    while (!stopped) {
      // ONE WORKER: without the lock nothing is sent. Taken, it is waited for, never given up: it may be this worker's own old
      // connection, still closing. Example: the worker met its own old lock and ended; Riva sold for days, and no bill reached the cloud
      if (lockLost) {
        try {
          if (!(await takeLock())) {
            if (heldSince === null) { heldSince = Date.now(); say("the sync lock is still held by another connection; waiting for it"); }
            else if (Date.now() - heldSince >= (opts.lockHeldMs ?? LOCK_HELD_MS))
              failed("the sync lock", new Error("another connection has held it for too long, so nothing is sent to the cloud"));
            await sleep(opts.relockMs ?? RELOCK_MS);
            continue;
          }
          heldSince = null;
        } catch (e) {
          jobFailed(say, "the sync lock", e);
          await sleep(opts.relockMs ?? RELOCK_MS);
          continue;
        }
      }
      let busy = false;
      asked = false;   // what was queued before this round is read by it
      try {
        busy = await once();
        await report().catch((e) => jobFailed(say, "the changes waiting, told to the owner", e));
        const b = await barrier();
        if (b === "moved") { opts.onMoved?.(); break; }
        // the move goes on: at once when this round sent changes, else a second's pause (nothing due yet, or a failure).
        // Why: the restaurant is locked meanwhile; a pause after every batch kept it locked longer for nothing. Example: a
        // repair resends a table of 20,000 rows, 100 batches, and the lock lasted 100 seconds more (the audit's 13, 2026-12-14)
        if (b === "busy") { if (!busy) await sleep(opts.barrierMs ?? BARRIER_MS); continue; }
        if (!busy && !position?.switch_requested_to) await compare().catch((e) => jobFailed(say, "the daily comparison", e));
      } catch (e) {
        if (e instanceof CloudError && e.code === "SERVER_REPLACED") {
          await asPc("SELECT public.mark_server_replaced($1) AS r", [opts.idBusiness]).catch(() => undefined);
          say("this PC was switched off: a newer one was approved, or the business went back to cloud");
          opts.onReplaced();
          break;
        }
        if (stopped) break;   // cut off by stop(): it goes on at the next start
        jobFailed(say, "the sync", e);
        // also when the round ends before report(): a cloud that refuses the first question for days is exactly when changes pile up
        await asPc("SELECT public.check_stale_sync_queue($1) AS r", [opts.idBusiness]).catch((x) => jobFailed(say, "the check for old unsent changes", x));
        await unlockWhileOffline().catch(() => undefined);   // the database away too: the next round looks again
      }
      if (!busy && !stopped && !lockLost && !asked) await sleep(opts.sleepMs ?? SLEEP_MS);
    }
    await lockClient?.end().catch(() => undefined);
  };
  const done = run().catch((e) => failed("the sync worker", e));

  return {
    /** A change was queued (the database's wake-up, live.ts): send it now instead of at the next 30 seconds; during a round,
     *  right after it. */
    wake() { asked = true; wakeUp?.(); },
    /** The move back to the cloud, for the staff screens on this PC (null: none under way). */
    move: (): MoveState => move,
    async stop() { stopped = true; quit.abort(); wakeUp?.(); await done; },
  };
}

export type Sync = ReturnType<typeof startSync>;
