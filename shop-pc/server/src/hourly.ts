// shop-pc/server/src/hourly.ts — what a hybrid shop PC does by itself every hour, with nobody pressing a button. The cloud
// does it for its own businesses with its own timer and skips a hybrid one (run_daily_jobs); here this is that timer:
//   1. run_daily_jobs: the nightly recount, the monthly figures, closed bills' tickets marked printed after 7 am (MISSED NIGHT
//      RULE). It knows what is due, so a night the PC was off is made up at its next start;
//   2. cleanup_sync_queue: changes the cloud has had for 30 days leave this PC (SYNC HEALTH RULE);
//   3. the customers who deleted their account (list_deleted_customers, asked from the cloud): their phone and address leave
//      this business's old orders (CUSTOMER ACCOUNT DELETION RULE).
// Why: the functions were written and nothing called them. Example: Riva works in hybrid all October; on 1 November October's
// figures were never saved, so her year misses October.
// Each step has its own failure: no internet never stops the recount. What failed is tried again the next hour.
import type pg from "pg";
import { openClient, type Database } from "./db.ts";
import { CloudError, type Cloud } from "./cloud.ts";
import { failed } from "./guard.ts";

/** The cloud cannot answer now: normal in an outage, so only said here. Any other failure goes to the developer (guard.ts). */
const WAITS = new Set(["CLOUD_UNREACHABLE", "CLOUD_LOGIN_REFUSED", "CLOUD_NOT_PAIRED", "SERVER_REPLACED"]);

export function startHourly(opts: { adminUrl: string; db: Database; cloud: Cloud; idBusiness: number; log?: (message: string) => void; everyMs?: number }) {
  const say = opts.log ?? ((m: string) => console.log(`hourly: ${m}`));
  let stopped = false, client: pg.Client | null = null, running: Promise<void> | null = null;

  async function step(what: string, run: () => Promise<void>) {
    if (stopped) return;
    try { await run(); } catch (e) {
      if (stopped) return;   // cut off by stop(): it goes on at the next start
      if (e instanceof CloudError && WAITS.has(e.code)) say(`${what} waits for the next hour: ${e.code}`);
      else failed(what, e);
    }
  }

  /** On a connection of its own, as the database's owner: it saves step by step (COMMIT inside a procedure), only the owner
   *  may run it, and a year of bills takes longer than the 10 seconds a request has. */
  async function dailyJobs() {
    const c = client = openClient(opts.adminUrl);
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
    await step("the nightly recount", dailyJobs);
    await step("the sync queue's cleanup", async () => { await opts.db.asLogin("fasolya_local_server", {}, (q) => q("SELECT public.cleanup_sync_queue()")); });
    await step("the list of deleted customers", eraseDeletedCustomers);
  }
  // one round at a time: one that takes over an hour is not started twice
  const start = () => { running ??= round().finally(() => { running = null; }); };
  start();
  const timer = setInterval(start, opts.everyMs ?? 3_600_000);

  return {
    /** Stops at once, also in the middle of the recount: what it saved stays, the rest is due again at the next start. */
    async stop() { stopped = true; clearInterval(timer); await client?.end().catch(() => undefined); await running; },
  };
}

export type Hourly = ReturnType<typeof startHourly>;
