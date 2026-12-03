// shop-pc/server/src/logs.ts — the log worker (sql/RULES.md SYSTEM ERROR LOG SYNC RULE): the developer's error rows this PC
// writes (system_error_log, origin 'local': a failed staff call, a change stuck in the sync queue, a cloud restore) are sent
// to the cloud, oldest first, 200 at a time, through push_system_errors, and marked sent only once the cloud confirms them.
// Why its own loop, not the sync worker's: a stuck sync must never stop the very rows that say why it is stuck.
// No internet: the rows wait here and go when it is back (a row sent twice is harmless: the cloud keeps one).
import type { Database } from "./db.ts";
import type { Cloud } from "./cloud.ts";

type LogRow = { id: number };
const BATCH = 200;
const SLEEP_MS = 30_000;

export function startLogPush(opts: { db: Database; cloud: Cloud; idBusiness: number; log?: (message: string) => void; sleepMs?: number }) {
  const say = opts.log ?? ((m: string) => console.log(`error log: ${m}`));
  const asPc = <T>(sql: string, params: unknown[]) =>
    opts.db.asLogin("fasolya_local_server", {}, async (q) => (await q(sql, params)).rows[0]?.r as T);
  const quit = new AbortController();   // stopping drops a send under way: its rows go again at the next start
  let stopped = false, wakeUp: (() => void) | null = null;
  const sleep = (ms: number) => new Promise<void>((resolve) => {
    const t = setTimeout(() => { wakeUp = null; resolve(); }, ms);
    wakeUp = () => { clearTimeout(t); wakeUp = null; resolve(); };
  });

  /** One batch: true when a full batch went (more may wait), false when the queue is empty or it failed. */
  async function once(): Promise<boolean> {
    const rows = await asPc<LogRow[]>("SELECT public.next_system_errors($1, $2) AS r", [opts.idBusiness, BATCH]);
    if (!rows.length) return false;
    const answer = await opts.cloud.rpc<{ accepted: number[] | null }>("push_system_errors", { p_rows: rows }, { quit: quit.signal });
    await asPc("SELECT public.mark_system_errors_synced($1, $2::bigint[]) AS r", [opts.idBusiness, answer.accepted ?? []]);
    return rows.length === BATCH;
  }

  const done = (async () => {
    while (!stopped) {
      let more = false;
      try { more = await once(); } catch (e) { say(`waiting: ${(e as Error).message}`); }
      if (!more && !stopped) await sleep(opts.sleepMs ?? SLEEP_MS);
    }
  })();

  return {
    async stop() { stopped = true; quit.abort(); wakeUp?.(); await done; },
  };
}

export type LogPush = ReturnType<typeof startLogPush>;
