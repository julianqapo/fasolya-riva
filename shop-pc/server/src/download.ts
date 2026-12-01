// shop-pc/server/src/download.ts — the shop PC's first copy of its business from the cloud (design notes, LOCAL START RULE;
// sql/RULES.md SWITCH FROM CLOUD TO HYBRID steps 2-3):
//   0. when the owner asked to switch to the shop PC, the PC freezes the cloud first (switch_step 'freeze_for_hybrid'):
//      from then on the cloud takes no write for the business, so the copy cannot miss one;
//   1. every table that syncs, plus Business and business_sync, page by page (download_rows, 0160), into this PC's empty
//      database in ONE transaction, with the triggers off (nothing recalculated, nothing queued back to the cloud);
//   2. every id counter moved past the copied rows (the Log's past the cloud's highest Log id), so a new row here never
//      takes an id a copied row has;
//   3. this PC recorded as the server in its own business_sync; then the cloud is told (switch_step 'hybrid_started') and
//      only then does the PC take logins and orders;
//   5. the old Log rows afterwards, in the background (they are the biggest table, and nothing is calculated from them).
// The copy runs as the database's owner (the installer's login, like the migrations): only that login may turn the
// triggers off for its own transaction (session_replication_role). A failure undoes the whole copy, and it is tried again.
// The product photos' files are not part of the copy: the photo worker fetches them afterwards (photos.ts, LOCAL START RULE
// step 4), so a slow download never keeps the restaurant closed.
import pg from "pg";
import type { Cloud } from "./cloud.ts";

/** How far the copy is: rows copied of all it brings (total: from the cloud's list, null from a cloud older than 0162),
 *  and the tables done, for the setup page's percentage. */
export type Progress = { table: string; tablesDone: number; tables: number; rows: number; total: number | null };
const PAGE = 1000;   // download_rows answers at most 1000 rows a page
const NAME = /^[a-z_][a-z0-9_]*$/;

/** The copy refused before it began, with the setup page's code. */
export class DownloadError extends Error {
  code: string;
  constructor(code: string, message: string) { super(message); this.code = code; }
}

export async function downloadBusiness(opts: { adminUrl: string; cloud: Cloud; idBusiness: number; idLocalServer: string;
  freeze: boolean; onProgress?: (p: Progress) => void }): Promise<{ rows: number; logMaxId: number }> {
  if (opts.freeze) await opts.cloud.rpc("switch_step", { p_step: "freeze_for_hybrid" });
  const list = await opts.cloud.rpc<{ tables: string[]; log_max_id: number; total_rows?: number }>("download_rows", { p_table: null, p_offset: 0 });
  // the names come from the cloud's own catalog; still checked, since they are written into SQL below
  if (!list.tables.every((t) => NAME.test(t))) throw new DownloadError("UNKNOWN", "the cloud sent a table name that is not one");
  const tables = list.tables.filter((t) => t !== "log");
  const total = typeof list.total_rows === "number" ? list.total_rows : null;
  opts.onProgress?.({ table: tables[0] ?? "", tablesDone: 0, tables: tables.length + 1, rows: 0, total });   // "0 of n" at once
  const client = new pg.Client({ connectionString: opts.adminUrl });
  await client.connect();
  let rows = 0;
  try {
    await client.query("BEGIN");
    await client.query("SET LOCAL session_replication_role = replica");   // triggers off for this copy only
    // LOCAL START RULE: an empty database only. A PC that held a business before is emptied first (fresh.ts), after the
    // UNSENT CHANGES warning (TRYING HYBRID AGAIN), never here
    if (Number((await client.query("SELECT count(*) AS n FROM public.business")).rows[0].n) > 0) {
      throw new DownloadError("LOCAL_NOT_EMPTY", "this PC's database already holds a business");
    }
    for (const [i, table] of tables.entries()) {
      if ((await client.query("SELECT pg_catalog.to_regclass($1) AS r", [`public.${table}`])).rows[0].r === null) {
        throw new DownloadError("UNKNOWN", `the table ${table} is missing on this PC: its program is older than the cloud`);
      }
      for (let offset = 0; ; offset += PAGE) {
        const page = await opts.cloud.rpc<{ rows: unknown[] }>("download_rows", { p_table: table, p_offset: offset });
        if (page.rows.length) {
          await client.query(`INSERT INTO public.${table} SELECT * FROM pg_catalog.jsonb_populate_recordset(NULL::public.${table}, $1)`,
            [JSON.stringify(page.rows)]);
          rows += page.rows.length;
        }
        opts.onProgress?.({ table, tablesDone: i, tables: tables.length + 1, rows, total });
        if (page.rows.length < PAGE) break;
      }
    }
    // 2. the id counters past the copied rows; the Log's past the cloud's highest Log id, which arrives later (step 5)
    for (const table of list.tables) {
      // only a table with an id column has a counter (business_sync is keyed by its business)
      const seq = (await client.query(`SELECT pg_catalog.pg_get_serial_sequence($1, 'id') AS s FROM pg_catalog.pg_attribute
          WHERE attrelid = $1::regclass AND attname = 'id' AND NOT attisdropped`, [`public.${table}`])).rows[0]?.s as string | null | undefined;
      if (!seq) continue;
      await client.query(`SELECT pg_catalog.setval($1, GREATEST(COALESCE((SELECT max(id) FROM public.${table}), 0), $2::bigint) + 1, false)`,
        [seq, table === "log" ? list.log_max_id : 0]);
    }
    // 3. this PC is the server; nothing of the old server's queue position or lockdown comes with the copy
    await client.query(`UPDATE public.business_sync SET id_local_server = $2, is_replaced = false, switch_requested_to = NULL,
        is_lockdown_mode = false, lockdown_started_at = NULL, pending_local_server = NULL, pending_requested_by = NULL, pending_requested_at = NULL,
        last_applied_queue_id = NULL, last_cleaned_queue_id = NULL, is_log_download_done = false, updated_at = now()
      WHERE id_business = $1`, [opts.idBusiness, opts.idLocalServer]);
    await client.query("COMMIT");
  } catch (e) {
    await client.query("ROLLBACK").catch(() => undefined);
    throw e;
  } finally {
    await client.end().catch(() => undefined);
  }
  return { rows, logMaxId: list.log_max_id };
}

/** LOCAL START RULE step 5: the old Log rows, oldest first, after the PC has started. A restart simply goes on (a row
 *  already here is skipped). Rows past the cloud's highest Log id at the start are this PC's own, sent up meanwhile.
 *  Returns how many rows came, or null when it was done already. */
export async function downloadLog(opts: { adminUrl: string; cloud: Cloud; idBusiness: number; logMaxId: number }): Promise<number | null> {
  const client = new pg.Client({ connectionString: opts.adminUrl });
  await client.connect();
  let total = 0;
  try {
    // done once already (null): nothing to do
    if ((await client.query("SELECT is_log_download_done AS d FROM public.business_sync WHERE id_business = $1", [opts.idBusiness])).rows[0]?.d !== false) return null;
    for (let offset = 0; ; offset += PAGE) {
      const page = await opts.cloud.rpc<{ rows: { id: number }[] }>("download_rows", { p_table: "log", p_offset: offset });
      if (page.rows.length) {
        await client.query("BEGIN");
        await client.query("SET LOCAL session_replication_role = replica");
        await client.query(`INSERT INTO public.log SELECT * FROM pg_catalog.jsonb_populate_recordset(NULL::public.log, $1) ON CONFLICT DO NOTHING`,
          [JSON.stringify(page.rows)]);
        await client.query("COMMIT");
        total += page.rows.length;
      }
      if (page.rows.length < PAGE || page.rows[page.rows.length - 1].id >= opts.logMaxId) break;
    }
    await client.query("UPDATE public.business_sync SET is_log_download_done = true, updated_at = now() WHERE id_business = $1", [opts.idBusiness]);
  } finally {
    await client.end().catch(() => undefined);
  }
  return total;
}
