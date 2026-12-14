// shop-pc/server/src/cloud/bill-requests.ts — a customer's "Ask for the bill" reaches a hybrid shop (ask_for_bill, 0184). The
// phone talks only to the cloud, which keeps the ask on the customer's seat; this PC takes the asks it has not taken yet
// (list_bill_requests), marks each bill on its own database (apply_bill_request: the waiter's Floor lights "Wants bill" at
// once, through the database's own live wake-up), then tells the cloud it took them (mark_bill_requests_sent).
// It looks when a seat changes on the cloud (one Realtime subscription for this PC, never one per tablet), after each
// reconnection (an ask may have come while the internet was down), and every minute in case a change was missed.
// An ask the PC could not mark (moving back to the cloud, a database error) is not marked taken, so the next look tries it
// again; a bill that is closed or no longer here is marked taken, since nothing is left to light.
// The ask's time is the cloud's; it is put on this PC's clock before it is marked here (pcAheadMs: how far this PC's clock is
// ahead of the right time; the program gives clock.ts's answer). Why: every other time here is this PC's, and the database
// refuses an ask from more than 5 minutes ahead. Example: Riva's PC is 20 minutes behind; Sara asks for the bill at 21:00 and
// the PC, at 20:40 by its clock, refused the ask "from the future": table 4 never showed Wants bill (the audit's 11, 2026-12-14).
import type { Database } from "../database/db.ts";
import type { Cloud } from "./cloud.ts";
import { jobFailed } from "../tablets/guard.ts";

type Ask = { id: number; id_reservation: number; requested_at: string };

export function keepBillRequests(opts: { db: Database; cloud: Cloud; everyMs?: number; log?: (m: string) => void; pcAheadMs?: () => number }): { check(): Promise<void>; stop(): void } {
  const say = opts.log ?? ((m: string) => console.log(`bill requests: ${m}`));
  let running: Promise<void> | null = null, again = false;

  async function once() {
    const biz = opts.cloud.businessId();
    if (biz === null) return;
    const asks = await opts.cloud.rpc<Ask[]>("list_bill_requests", {});
    const taken: { id: number; requested_at: string }[] = [];
    for (const a of asks) {
      try {
        // here on this PC's clock; the time goes back to the cloud exactly as it came (mark_bill_requests_sent compares it)
        const asked = Date.parse(a.requested_at), ahead = opts.pcAheadMs?.() ?? 0;
        const here = Number.isFinite(asked) && Number.isFinite(ahead) ? new Date(asked + ahead).toISOString() : a.requested_at;
        await opts.db.asLogin("fasolya_local_server", {}, (q) => q("SELECT public.apply_bill_request($1, $2, $3::timestamptz) AS r",
          [biz, a.id_reservation, here]));
        taken.push({ id: a.id, requested_at: a.requested_at });
      } catch (e) {
        jobFailed(say, "a customer's ask for the bill", e);
      }
    }
    if (taken.length) await opts.cloud.rpc("mark_bill_requests_sent", { p_items: taken });
  }

  /** One look at a time; a change during a look makes one more look right after it. */
  function check(): Promise<void> {
    if (running) { again = true; return running; }
    running = (async () => {
      try {
        do { again = false; await once(); } while (again);
      } catch (e) {
        jobFailed(say, "the customers' asks for the bill", e);
      } finally { running = null; }
    })();
    return running;
  }

  const stopWatch = opts.cloud.watch("join_table", () => void check(), () => void check());
  const timer = setInterval(() => void check(), opts.everyMs ?? 60_000);
  timer.unref();
  return { check, stop() { clearInterval(timer); stopWatch(); } };
}
