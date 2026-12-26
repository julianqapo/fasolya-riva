// shop-pc/server/src/start/download.ts — the shop PC's first copy of its business from the cloud (design notes, LOCAL START RULE;
// sql/RULES.md SWITCH FROM CLOUD TO HYBRID steps 2-3):
//   0. when the owner asked to switch to the shop PC, the PC freezes the cloud first (switch_step 'freeze_for_hybrid'):
//      from then on the cloud takes no write for the business, so the copy cannot miss one;
//   1. every table that syncs, plus Business and business_sync, page by page (download_rows, 0160), with the triggers off
//      (nothing recalculated, nothing queued back to the cloud). Each page is saved on its own, so a copy that stops (no
//      internet, a lost answer, a power cut) GOES ON WHERE IT STOPPED: each table starts from the rows it already has
//      (owner, 2026-12-02). Why it can: the cloud is frozen and pages come in key order, so the rows here are always the
//      first rows of the table. Business and business_sync come first, together, with this PC's id, so a half copy is
//      always known as this PC's own, and as 'cloud' until the PC opens (pairing.ts: markReady), so a restart never takes
//      a half copy for a whole one. (Replaced: one transaction, refused with LOCAL_NOT_EMPTY on any retry; when the
//      cloud's answer to 'hybrid_started' was lost, the PC refused its own copy for good while the cloud stayed frozen.)
//      A field the cloud's row has and this PC's table does not, or a whole table it lacks, stops the copy (PC_OLDER: the setup
//      page then offers Update now at the PC) and saves that page nothing:
//      the insert would otherwise drop the field and still say the copy worked. Why: the cloud is updated first, so a PC
//      still on the older program meets a new column. Example: a switch before this PC's update drops a new stock column,
//      the copy says it worked, and the kitchen's count is wrong from the first day.
//   2. every id counter moved past the copied rows (the Log's past the cloud's highest Log id), so a new row here never
//      takes an id a copied row has;
//   3. this PC recorded as the server in its own business_sync; then the cloud is told (switch_step 'hybrid_started') and
//      only then does the PC take logins and orders;
//   5. the old Log rows afterwards, in the background (they are the biggest table, and nothing is calculated from them).
// A big business (0329): a table keyed by its id is asked for page by page after the last id here (p_after), never by how
// many rows to skip, so every page is as fast as the first; the rows to bring are counted one table a call; each call may
// take up to 55 seconds on the cloud. Why: on years of a busy restaurant the count of every table in one call and the last
// pages took longer than the cloud's 8 seconds, and the copy failed again and again. Example: Riva's 2 million Log rows.
// The copy runs as the database's owner (the installer's login, like the migrations): only that login may turn the
// triggers off for its own transaction (session_replication_role).
// The product photos' files are not part of the copy: the photo worker fetches them afterwards (photos.ts, LOCAL START RULE
// step 4), so a slow download never keeps the restaurant closed.
import { openClient } from "../database/db.ts";
import type { Cloud } from "../cloud/cloud.ts";

/** How far the copy is: rows copied of all it brings (total: from the cloud's list, null from a cloud older than 0162),
 *  and the tables done, for the setup page's percentage. */
export type Progress = { table: string; tablesDone: number; tables: number; rows: number; total: number | null };
const PAGE = 1000;   // download_rows answers at most 1000 rows a page
const NAME = /^[a-z_][a-z0-9_]*$/;

/** The first `table.field` a cloud row has that this PC's table does not, or null. The insert
 *  (`jsonb_populate_recordset`) drops such a field and still succeeds, so the copy must refuse it first. */
export function fieldThisPcLacks(table: string, rows: readonly unknown[], columns: ReadonlySet<string>): string | null {
  for (const row of rows) {
    if (row === null || typeof row !== "object") continue;
    for (const key of Object.keys(row)) if (!columns.has(key)) return `${table}.${key}`;
  }
  return null;
}

/** Only the old Log rows up to the saved cutoff (`business_sync.log_download_until`): rows past it are this PC's own rows
 *  that already synced up to the cloud while the background download was running. */
export function logRowsUpTo<T extends { id: number }>(rows: readonly T[], until: number): T[] {
  return rows.filter((r) => Number(r.id) <= until);
}

async function columnsOf(client: { query: (sql: string, params: unknown[]) => Promise<{ rows: { n: string }[] }> }, table: string): Promise<Set<string>> {
  const r = await client.query(`SELECT a.attname AS n FROM pg_catalog.pg_attribute a
     WHERE a.attrelid = $1::regclass AND a.attnum > 0 AND NOT a.attisdropped`, [`public.${table}`]);
  return new Set(r.rows.map((row) => row.n));
}

/** Whether the table's primary key is its id, alone or after id_business: only such a table is asked for after an id (0329). */
async function keyedById(client: { query: (sql: string, params: unknown[]) => Promise<{ rows: { k: string | null }[] }> }, table: string): Promise<boolean> {
  const r = await client.query(`SELECT pg_catalog.string_agg(a.attname, ',' ORDER BY k.ord) AS k FROM pg_catalog.pg_index i
      CROSS JOIN LATERAL pg_catalog.unnest(i.indkey) WITH ORDINALITY k(attnum, ord)
      JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
     WHERE i.indrelid = $1::regclass AND i.indisprimary`, [`public.${table}`]);
  return r.rows[0]?.k === "id" || r.rows[0]?.k === "id_business,id";
}

/** Whether this PC already holds the old Log rows (business_sync.is_log_download_done): then nothing is asked of the cloud. */
export async function logCopied(adminUrl: string, idBusiness: number): Promise<boolean> {
  const client = openClient(adminUrl);
  await client.connect();
  try {
    return (await client.query("SELECT is_log_download_done AS d FROM public.business_sync WHERE id_business = $1", [idBusiness])).rows[0]?.d !== false;
  } finally {
    await client.end().catch(() => undefined);
  }
}

/** The highest cloud Log id saved when this PC started its first copy (business_sync.log_download_until), or null if not
 *  saved (already finished, or a copy started before 0410). */
export async function logDownloadUntil(adminUrl: string, idBusiness: number): Promise<number | null> {
  const client = openClient(adminUrl);
  await client.connect();
  try {
    const v = (await client.query("SELECT log_download_until AS u FROM public.business_sync WHERE id_business = $1", [idBusiness])).rows[0]?.u;
    return v === null || v === undefined ? null : Number(v);
  } finally {
    await client.end().catch(() => undefined);
  }
}

/** The copy refused before it began, with the setup page's code. */
export class DownloadError extends Error {
  code: string;
  constructor(code: string, message: string) { super(message); this.code = code; }
}

export async function downloadBusiness(opts: { adminUrl: string; cloud: Cloud; idBusiness: number; idLocalServer: string;
  freeze: boolean; onProgress?: (p: Progress) => void }): Promise<{ rows: number; logMaxId: number }> {
  if (opts.freeze) await opts.cloud.rpc("switch_step", { p_step: "freeze_for_hybrid" });
  const list = await opts.cloud.rpc<{ tables: string[]; log_max_id: number }>("download_rows", { p_table: null, p_offset: 0, p_count: false }, {});
  // the names and cutoff come from the cloud; checked before use in SQL or saved to business_sync
  if (!list.tables.every((t) => NAME.test(t))) throw new DownloadError("UNKNOWN", "the cloud sent a table name that is not one");
  if (!Number.isSafeInteger(list.log_max_id) || list.log_max_id < 0) throw new DownloadError("UNKNOWN", "the cloud sent an invalid log_max_id");
  const tables = list.tables.filter((t) => t !== "log");
  const client = openClient(opts.adminUrl);
  await client.connect();
  let total: number | null = 0;
  let rows = 0;
  /** One step saved on its own, triggers off; a failure undoes only that step. */
  const step = async (work: () => Promise<void>) => {
    await client.query("BEGIN");
    try {
      await client.query("SET LOCAL session_replication_role = replica");
      await work();
      await client.query("COMMIT");
    } catch (e) {
      await client.query("ROLLBACK").catch(() => undefined);
      throw e;
    }
  };
  const known = new Map<string, Set<string>>();
  /** One page of a table, after the id `after` (a table keyed by its id) or from row `offset`, saved; a row already here is
   *  skipped. Returns the page's rows. A field this PC's table does not have refuses the page before the insert (PC_OLDER):
   *  nothing of it is saved. */
  const page = async (table: string, offset: number, after: number | null = null) => {
    const got = await opts.cloud.rpc<{ rows: { id?: number }[] }>("download_rows",
      after === null ? { p_table: table, p_offset: offset } : { p_table: table, p_offset: 0, p_after: after }, {});
    if (got.rows.length) {
      let cols = known.get(table);
      if (!cols) { cols = await columnsOf(client, table); known.set(table, cols); }
      const extra = fieldThisPcLacks(table, got.rows, cols);
      if (extra) throw new DownloadError("PC_OLDER", `the cloud has ${extra}, which this PC's program does not: update this PC`);
      await client.query(`INSERT INTO public.${table} SELECT * FROM pg_catalog.jsonb_populate_recordset(NULL::public.${table}, $1) ON CONFLICT DO NOTHING`,
        [JSON.stringify(got.rows)]);
    }
    return got.rows;
  };
  try {
    // LOCAL START RULE: an empty database, or this PC's own copy that stopped half way. Another business's data, or an
    // older copy made under another PC id, is refused: the owner empties it first ("Start again on this PC", fresh.ts),
    // after the UNSENT CHANGES warning (TRYING HYBRID AGAIN), never here
    const held = (await client.query(`SELECT b.id, s.id_local_server::text AS pc FROM public.business b
        LEFT JOIN public.business_sync s ON s.id_business = b.id`)).rows as { id: string; pc: string | null }[];
    if (held.some((h) => Number(h.id) !== opts.idBusiness || h.pc !== opts.idLocalServer)) {
      throw new DownloadError("LOCAL_NOT_EMPTY", "this PC's database already holds another business, or an older copy");
    }
    if (!held.length) {
      // first, together: the business and its business_sync, marked as this PC's copy (never keep a cloud pos_reset_hash
      // or pos_reset_at locally: locally pos_reset_at means "already applied", so keeping it would silently drop a pending reset)
      await step(async () => {
        await page("business", 0);
        await page("business_sync", 0);
        await client.query(`UPDATE public.business_sync SET id_local_server = $2, is_replaced = false, is_lockdown_mode = false,
            pos_reset_hash = NULL, pos_reset_at = NULL WHERE id_business = $1`, [opts.idBusiness, opts.idLocalServer]);
        await client.query("UPDATE public.business SET sync_type = 'cloud' WHERE id = $1", [opts.idBusiness]);   // not finished: pairing.ts reads it at a restart
      });
    }
    // a table this PC lacks stops the copy before anything is asked of it (PC_OLDER)
    for (const table of tables) {
      if ((await client.query("SELECT pg_catalog.to_regclass($1) AS r", [`public.${table}`])).rows[0].r === null) {
        throw new DownloadError("PC_OLDER", `the table ${table} is missing on this PC: its program is older than the cloud`);
      }
    }
    // how many rows the copy brings, one table a call (0329): one call for every table took longer than the cloud allows
    for (const t of tables) {
      const c = await opts.cloud.rpc<{ count?: number }>("download_rows", { p_table: t, p_offset: 0, p_count: true }, {});
      if (typeof c?.count !== "number") { total = null; break; }
      total += c.count;
    }
    opts.onProgress?.({ table: tables[0] ?? "", tablesDone: 0, tables: tables.length + 1, rows: 0, total });   // "0 of n" at once
    for (const [i, table] of tables.entries()) {
      // the rows already here are the table's first rows (key order, frozen cloud): go on after them, after the last id here
      // for a table keyed by its id (0329), else after as many rows
      const owner = table === "business" ? "id" : "id_business";
      const here = (await client.query(`SELECT count(*) AS n, ${await keyedById(client, table) ? "COALESCE(max(id), 0)" : "NULL"} AS last
          FROM public.${table} WHERE ${owner} = $1`, [opts.idBusiness])).rows[0];
      let offset = Number(here.n), after = here.last === null ? null : Number(here.last);
      rows += offset;
      for (;;) {
        let got: { id?: number }[] = [];
        await step(async () => { got = await page(table, offset, after); });
        offset += got.length;
        if (after !== null && got.length) after = Number(got[got.length - 1].id);
        rows += got.length;
        opts.onProgress?.({ table, tablesDone: i, tables: tables.length + 1, rows, total });
        if (got.length < PAGE) break;
      }
    }
    await step(async () => {
      // 2. the id counters past the copied rows; the Log's past the cloud's highest Log id, which arrives later (step 5)
      for (const table of list.tables) {
        // only a table with an id column has a counter (business_sync is keyed by its business)
        const seq = (await client.query(`SELECT pg_catalog.pg_get_serial_sequence($1, 'id') AS s FROM pg_catalog.pg_attribute
            WHERE attrelid = $1::regclass AND attname = 'id' AND NOT attisdropped`, [`public.${table}`])).rows[0]?.s as string | null | undefined;
        if (!seq) continue;
        await client.query(`SELECT pg_catalog.setval($1, GREATEST(COALESCE((SELECT max(id) FROM public.${table}), 0), $2::bigint) + 1, false)`,
          [seq, table === "log" ? list.log_max_id : 0]);
      }
      // 3. this PC is the server; nothing of the old server's queue position, lockdown or cloud pos_reset comes with the copy.
      // Save the cloud's pre-hybrid log_max_id in log_download_until (0410) so background Log download never skips
      // old rows after new local Log rows sync up to the cloud; COALESCE keeps the first cutoff on a retry.
      await client.query(`UPDATE public.business_sync SET id_local_server = $2, is_replaced = false, switch_requested_to = NULL,
          is_lockdown_mode = false, lockdown_started_at = NULL, pending_local_server = NULL, pending_requested_by = NULL, pending_requested_at = NULL,
          last_applied_queue_id = NULL, last_cleaned_queue_id = NULL, pos_reset_hash = NULL, pos_reset_at = NULL, is_log_download_done = false,
          log_download_until = COALESCE(log_download_until, $3), updated_at = now()
        WHERE id_business = $1`, [opts.idBusiness, opts.idLocalServer, list.log_max_id]);
    });
  } finally {
    await client.end().catch(() => undefined);
  }
  return { rows, logMaxId: list.log_max_id };
}

/** LOCAL START RULE step 5: the old Log rows, oldest first, after the PC has started. A restart goes on after the last old
 *  row here (0329: by its id, never by how many to skip). `from`: the id to go on after, after a try that failed, as `onPage`
 *  told it. Why: on slow internet a long history that began again at each try would never end. Rows past the saved cutoff
 *  (`business_sync.log_download_until`, 0410) are this PC's own rows sent up meanwhile and are ignored.
 *  Returns how many rows came, or null when it was done already. */
export async function downloadLog(opts: { adminUrl: string; cloud: Cloud; idBusiness: number; logMaxId?: number;
  from?: number; onPage?: (next: number) => void }): Promise<number | null> {
  const client = openClient(opts.adminUrl);
  await client.connect();
  let total = 0;
  try {
    // done once already (null): nothing to do
    const state = (await client.query("SELECT is_log_download_done AS d, log_download_until AS u FROM public.business_sync WHERE id_business = $1", [opts.idBusiness])).rows[0];
    if (state?.d !== false) return null;
    const until = opts.logMaxId ?? (state.u === null || state.u === undefined ? null : Number(state.u));
    if (until === null || !Number.isSafeInteger(until) || until < 0) {
      throw new DownloadError("UNKNOWN", "missing or invalid log_download_until");
    }
    // if a PC upgraded mid-copy from before 0410 (log_download_until NULL), lock in the fallback cutoff before paging
    if (state.u === null || state.u === undefined) {
      await client.query("UPDATE public.business_sync SET log_download_until = COALESCE(log_download_until, $2), updated_at = now() WHERE id_business = $1",
        [opts.idBusiness, until]);
    }
    if (until > 0) {
      const logColumns = await columnsOf(client, "log");
      // the old rows already here (a restart): go on after the last of them; this PC's own rows are past the saved cutoff
      const here = Number((await client.query("SELECT COALESCE(max(id), 0) AS m FROM public.log WHERE id_business = $1 AND id <= $2",
        [opts.idBusiness, until])).rows[0].m);
      for (let after = Math.max(opts.from ?? 0, here); after < until;) {
        opts.onPage?.(after);
        const page = await opts.cloud.rpc<{ rows: { id: number }[] }>("download_rows", { p_table: "log", p_offset: 0, p_after: after }, {});
        const old = logRowsUpTo(page.rows, until);
        if (old.length) {
          const extra = fieldThisPcLacks("log", old, logColumns);
          if (extra) throw new DownloadError("PC_OLDER", `the cloud has ${extra}, which this PC's program does not: update this PC`);
          await client.query("BEGIN");
          try {
            await client.query("SET LOCAL session_replication_role = replica");
            await client.query(`INSERT INTO public.log SELECT * FROM pg_catalog.jsonb_populate_recordset(NULL::public.log, $1) ON CONFLICT DO NOTHING`,
              [JSON.stringify(old)]);
            await client.query("COMMIT");
          } catch (e) {
            await client.query("ROLLBACK").catch(() => undefined);
            throw e;
          }
          total += old.length;
        }
        if (page.rows.length < PAGE || Number(page.rows[page.rows.length - 1].id) >= until) break;
        after = Number(page.rows[page.rows.length - 1].id);
      }
    }
    await client.query("UPDATE public.business_sync SET is_log_download_done = true, log_download_until = NULL, updated_at = now() WHERE id_business = $1", [opts.idBusiness]);
  } finally {
    await client.end().catch(() => undefined);
  }
  return total;
}
