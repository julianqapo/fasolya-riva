// shop-pc/server/src/database/hourly.ts — what a hybrid shop PC does by itself every hour, with nobody pressing a button. The cloud
// does it for its own businesses with its own timer and skips a hybrid one (run_daily_jobs); here this is that timer:
//   1. run_daily_jobs: the nightly recount, the monthly figures, closed bills' tickets marked printed after 7 am (MISSED NIGHT
//      RULE). It knows what is due, so a night the PC was off is made up at its next start;
//   2. cleanup_sync_queue: changes the cloud has had for 30 days leave this PC (SYNC HEALTH RULE);
//   3. the customers who deleted their account (list_deleted_customers, asked from the cloud): their phone and address leave
//      this business's old orders (CUSTOMER ACCOUNT DELETION RULE).
// Why: the functions were written and nothing called them. Example: Riva works in hybrid all October; on 1 November October's
// figures were never saved, so her year misses October.
// Each step has its own failure: no internet never stops the recount. What failed is tried again the next hour.
// Clock guard (LOCAL CLOCK RULE point 7): steps 1 and 2 read PostgreSQL's OS clock (pg_catalog.now()), so they wait while
// clockTrusted() is false (before the first secure cloud clock check, or while the PC's clock is off by more than 5 minutes).
// Why: booting ahead of real time before w32tm /resync finishes would permanently freeze wrong or future monthly snapshots (and
// sync them to the cloud), stamp daily_job_run.last_day in the future, or delete 30-day sync history early. Once the cloud
// confirms the clock is right, wake() runs the waiting work right away. Step 3 uses only the cloud's list, so it still runs.
import type pg from "pg";
import { openClient, type Database } from "./db.ts";
import type { Cloud } from "../cloud/cloud.ts";
import { jobFailed } from "../tablets/guard.ts";

export function startHourly(opts: { adminUrl: string; db: Database; cloud: Cloud; idBusiness: number;
  /** true when this PC's OS clock is confirmed within 5 minutes of the cloud's secure clock (clock.ts: trusted).
   *  Defaults to () => true when no cloud clock is wired (e.g. hand-configured dev PC or tests). */
  clockTrusted?: () => boolean;
  /** tests: stand-in for openClient so run_daily_jobs can be verified without a live database */
  openAdmin?: typeof openClient;
  log?: (message: string) => void; everyMs?: number }) {
  const say = opts.log ?? ((m: string) => console.log(`hourly: ${m}`));
  const clockOk = () => !opts.clockTrusted || opts.clockTrusted();
  let stopped = false, again = false, skippedClock = false, client: pg.Client | null = null, running: Promise<void> | null = null;

  async function step(what: string, run: () => Promise<void>) {
    if (stopped) return;
    try { await run(); } catch (e) {
      if (stopped) return;   // cut off by stop(): it goes on at the next start
      jobFailed(say, what, e);
    }
  }

  /** On a connection of its own, as the database's owner: it saves step by step (COMMIT inside a procedure), only the owner
   *  may run it, and a year of bills takes longer than the 10 seconds a request has. */
  async function dailyJobs() {
    const c = client = (opts.openAdmin ?? openClient)(opts.adminUrl);
    try { await c.connect(); await c.query("CALL public.run_daily_jobs()"); }
    finally { client = null; await c.end().catch(() => undefined); }
  }

  async function eraseDeletedCustomers() {
    const ids = await opts.cloud.rpc<string[]>("list_deleted_customers", { p_id_business: opts.idBusiness });
    for (const id of ids) await step("erasing a deleted customer's phone and address", async () => {
      await opts.db.asLogin("fasolya_local_server", {}, (q) => q("SELECT public.erase_customer_delivery_data($1, $2::uuid)", [opts.idBusiness, id]));
    });
  }

  async function round() {
    if (clockOk()) {
      skippedClock = false;
      await step("the nightly recount", dailyJobs);
      if (clockOk()) {
        await step("the sync queue's cleanup", async () => { await opts.db.asLogin("fasolya_local_server", {}, (q) => q("SELECT public.cleanup_sync_queue()")); });
      }
    } else if (!skippedClock) {
      skippedClock = true;
      say("waiting for a verified clock before running the nightly recount and sync cleanup");
    }
    await step("the list of deleted customers", eraseDeletedCustomers);
  }
  // one round at a time: one that takes over an hour is not started twice; only wake() during a round runs one more right after
  function start(requeue = false) {
    if (stopped) return;
    if (running) { if (requeue) again = true; return; }
    running = (async () => {
      do { again = false; await round(); } while (again && !stopped);
    })().finally(() => { running = null; });
  }
  start();
  const timer = setInterval(() => start(false), opts.everyMs ?? 3_600_000);

  return {
    /** Runs a round now (or right after the one in flight), e.g. once the cloud confirms this PC's clock is right. */
    wake() { start(true); },
    /** Stops at once, also in the middle of the recount: what it saved stays, the rest is due again at the next start. */
    async stop() { stopped = true; again = false; clearInterval(timer); await client?.end().catch(() => undefined); await running; },
  };
}

export type Hourly = ReturnType<typeof startHourly>;
