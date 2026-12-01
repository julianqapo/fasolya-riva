// shop-pc/server/src/sync.ts — the sync worker (sql/RULES.md SYNC RULES, SYNC BATCH RULE, RETRY RULE, SYNC POSITION RULE,
// ONE ACTIVE SERVER RULE): every change saved on this PC was queued in the same transaction (sync_queue, fn_sync_enqueue);
// the worker sends the queue to the cloud in order, as the business's sync account (its sync token, SYNC CREDENTIAL RULE),
// through the cloud's one gate, apply_sync_batch.
//   - One worker per business: it holds the business's sync lock (pg_try_advisory_lock(1, id), a two-number name, so it
//     never meets the business lock every write takes) for as long as it runs.
//   - Before each batch it asks the cloud how far it got and sends again what a restored cloud lost (requeue_after_cloud_restore).
//   - Up to 200 rows a batch, the oldest first, batch after batch until nothing is due; then it sleeps until the database
//     wakes it (a new queue row) or 30 seconds pass.
//   - A refused batch: the row the cloud names waits for its retry (10 s, 30 s, 1 min, 2 min, then every 5 minutes, forever),
//     the rows before it go at once on their own, the rows after it wait behind it. No internet: the oldest row waits the same way.
//   - SERVER_REPLACED: a newer PC was approved, or the business went back to cloud: this PC switches itself off for good.
//   - About every 30 seconds it tells the cloud how many changes still wait here (report_local_server), so the owner's Shop PC
//     card shows them, and warns when this PC stops reaching the cloud or its changes stop arriving. At the same time it
//     checks the oldest change (check_stale_sync_queue, SYNC HEALTH RULE): waiting 30 minutes writes the developer's
//     SYNC_STUCK_ROWS warning, 1 hour a critical one, once each; the log worker (logs.ts) sends them to the cloud.
//   - The daily comparison (SYNC HEALTH RULE): once a day, after the business's midnight, when nothing waits to be sent, it
//     compares each synced table's checksum here with the cloud's (get_sync_checksum); a table that differs writes the
//     developer's SYNC_CHECKSUM_MISMATCH row. A change saved meanwhile throws the result away; it tries again in an hour.
import pg from "pg";
import type { Database } from "./db.ts";
import { CloudError, type Cloud } from "./cloud.ts";

type QueueRow = { queue_id: number; table_name: string; op: string; payload: unknown };
const BATCH = 200;
const SLEEP_MS = 30_000;
const REPORT_MS = 30_000;   // the card calls the PC out of touch after 30 minutes of silence, so every 30 seconds is plenty
const COMPARE_MS = 3_600_000;   // the daily comparison is tried at most once an hour (SYNC HEALTH RULE)
type Comparison = { due: boolean; quiet?: boolean; queue_id?: number; tables?: Record<string, string[]> };

export function startSync(opts: { db: Database; dbUrl: string; cloud: Cloud; idBusiness: number; onReplaced: () => void;
  log?: (message: string) => void; sleepMs?: number; reportMs?: number; compareMs?: number }) {
  const say = opts.log ?? ((m: string) => console.log(`sync: ${m}`));
  const asPc = <T>(sql: string, params: unknown[]) =>
    opts.db.asLogin("fasolya_local_server", {}, async (q) => (await q(sql, params)).rows[0]?.r as T);
  let stopped = false, wakeUp: (() => void) | null = null, lockClient: pg.Client | null = null, reportedAt = 0, comparedAt = 0;
  const sleep = (ms: number) => new Promise<void>((resolve) => {
    const t = setTimeout(() => { wakeUp = null; resolve(); }, ms);
    wakeUp = () => { clearTimeout(t); wakeUp = null; resolve(); };
  });

  /** One batch: true when rows were sent (go on at once), false when nothing was due or it failed (sleep). */
  async function once(): Promise<boolean> {
    const position = await opts.cloud.rpc<{ last_applied_queue_id: number }>("get_sync_position", {});
    await asPc("SELECT public.requeue_after_cloud_restore($1, $2) AS r", [opts.idBusiness, position.last_applied_queue_id ?? 0]);
    const rows = await asPc<QueueRow[]>("SELECT public.next_sync_batch($1, $2) AS r", [opts.idBusiness, BATCH]);
    if (!rows.length) return false;
    return send(rows);
  }

  async function send(rows: QueueRow[]): Promise<boolean> {
    try {
      await opts.cloud.rpc("apply_sync_batch", { p_rows: rows });
      await asPc("SELECT public.finish_sync_rows($1, $2::bigint[]) AS r", [opts.idBusiness, rows.map((r) => r.queue_id)]);
      return true;
    } catch (e) {
      const err = e instanceof CloudError ? e : new CloudError("UNKNOWN", 500, (e as Error).message);
      if (err.code === "SERVER_REPLACED") throw err;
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

  /** The daily comparison, tried at most once an hour: not due (done today, switched off), something waiting, or a
   *  change saved meanwhile ('busy') all simply wait for the next hour. A failure (no internet) too. */
  async function compare() {
    if (Date.now() - comparedAt < (opts.compareMs ?? COMPARE_MS)) return;
    comparedAt = Date.now();
    const plan = await asPc<Comparison>("SELECT public.start_sync_comparison($1) AS r", [opts.idBusiness]);
    if (!plan.due || !plan.quiet) return;
    const cloud: Record<string, string> = {};
    for (const [table, columns] of Object.entries(plan.tables ?? {}))
      cloud[table] = (await opts.cloud.rpc<{ checksum: string }>("get_sync_checksum", { p_table: table, p_columns: columns })).checksum;
    const out = await asPc<{ status: string; mismatches?: string[] }>("SELECT public.finish_sync_comparison($1, $2, $3::jsonb) AS r",
      [opts.idBusiness, plan.queue_id, JSON.stringify(cloud)]);
    if (out.status === "compared") say(out.mismatches?.length ? `differs from the cloud: ${out.mismatches.join(", ")}` : "the cloud copy matches");
  }

  const run = async () => {
    lockClient = new pg.Client({ connectionString: opts.dbUrl });
    await lockClient.connect();
    // ONE WORKER: a second one on this PC (a restart overlapping the old process) finds the lock taken and stops
    if (!(await lockClient.query("SELECT pg_try_advisory_lock(1, $1::integer) AS ok", [opts.idBusiness])).rows[0].ok) {
      say("another worker is running; this one stops");
      await lockClient.end();
      return;
    }
    while (!stopped) {
      let busy = false;
      try {
        busy = await once();
        await report().catch(() => undefined);
        if (!busy) await compare().catch((e) => say(`daily comparison waits: ${(e as Error).message}`));
      } catch (e) {
        if (e instanceof CloudError && e.code === "SERVER_REPLACED") {
          await asPc("SELECT public.mark_server_replaced($1) AS r", [opts.idBusiness]).catch(() => undefined);
          say("this PC was switched off: a newer one was approved, or the business went back to cloud");
          opts.onReplaced();
          break;
        }
        say(`waiting: ${(e as Error).message}`);
      }
      if (!busy && !stopped) await sleep(opts.sleepMs ?? SLEEP_MS);
    }
    await lockClient.end().catch(() => undefined);
  };
  const done = run().catch((e) => say(`stopped: ${(e as Error).message}`));

  return {
    /** A change was queued (the database's wake-up, live.ts): send it now instead of at the next 30 seconds. */
    wake() { wakeUp?.(); },
    async stop() { stopped = true; wakeUp?.(); await done; },
  };
}

export type Sync = ReturnType<typeof startSync>;
