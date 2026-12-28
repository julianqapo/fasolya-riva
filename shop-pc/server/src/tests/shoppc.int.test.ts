// shop-pc/server/src/tests/shoppc.int.test.ts — a new shop PC from its first copy to sending its changes, against real databases:
// the development database (fasolya_dev, scripts/dev-setup.sh: Riva and Adam) plays the cloud, and a brand-new database
// built from the migrations (fasolya_shop_test, dropped and built again each run) is the new PC. Runs only when
// FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL are set (this computer's development databases only).
// It checks the LOCAL START RULE (every row of Riva and nothing of Adam, the id counters past them, the waiters' logins
// working without the cloud), the sync worker (SYNC BATCH RULE, FAILING ROW, RETRY RULE, ONE ACTIVE SERVER RULE), the log
// worker, that no table is counted on the cloud (2026-12-19), the hourly jobs (hourly.ts), and the move back to the cloud, after which
// the PC prints from it. Last, the whole program (main.ts) as it runs on a shop's PC: its emergency page against its normal address.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import pg from "pg";
import { migrate } from "../database/migrate.ts";
import { DatabaseAway, openDatabase, type Database } from "../database/db.ts";
import { downloadBusiness, downloadLog, DownloadError, type Progress } from "../start/download.ts";
import { startSync } from "../cloud/sync.ts";
import { logCertificateNotRenewed, logClockDrift, logDatabaseRestarted, logPortBusy, logProgramError } from "../cloud/errorlog.ts";
import { startLogPush } from "../cloud/logs.ts";
import { startPrinting } from "../printing/print.ts";
import { startHourly } from "../database/hourly.ts";
import { createPrinters } from "../printing/printers.ts";
import { createBusinessZone } from "../printing/zone.ts";
import { createServer as createTcp } from "node:net";
import { spawn } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createPairing, ownDatabase, pcId, pcSecret } from "../start/pairing.ts";
import { startLifecycle } from "../start/lifecycle.ts";
import { CloudError, type Cloud } from "../cloud/cloud.ts";
import { reportTo } from "../tablets/guard.ts";
import { signJwt } from "../tablets/jwt.ts";
import { claimsFor } from "../../../../cloud/functions/staff-login/login.ts";
import { createClient } from "@supabase/supabase-js";
import { supabaseShopPc } from "../../../../shared/services/supabase/shop-pc.ts";
import { appAddress } from "../../../../shared/services/shop-pc.ts";
import { listCards } from "../network/network.ts";

const DEV_URL = process.env.FASOLYA_DEV_DB_URL, DEV_ADMIN = process.env.FASOLYA_DEV_ADMIN_URL;
const skip = !DEV_URL || !DEV_ADMIN ? "set FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL (scripts/dev-setup.sh)" : false;
// the emergency door opens only on a card on a private network, as a shop's Wi-Fi is (network.ts: listCards). A computer without
// one (a cloud machine, a public address) skips the two tests that open it, never fails them (CLAUDE.md section 0, point 12).
// Example: on a cloud machine whose only card was 192.0.2.2 the door never opened, and both tests failed after 30 seconds
const noShopNetwork = listCards().length ? false : "this computer has no card on a private network (192.168.x, 10.x, 172.16-31.x), which the emergency door needs";
const SHOP = "fasolya_shop_test";
const swap = (url: string, db: string) => { const u = new URL(url); u.pathname = `/${db}`; return u.toString(); };
let shopAdmin = "", shopUrl = "", source: pg.Client, shop: pg.Client, db: Database;
const KEY = "the test shop PC's key";
let PC = "";   // this PC's id, from its key and its database (SHOP PC SECRET RULE)

/** The pretend cloud's copy: the dev database's rows of business 1, the way download_rows answers (0160). */
async function sourceRows(table: string, offset: number, after: number | null = null) {
  const pk = (await source.query(`SELECT string_agg(quote_ident(a.attname), ', ' ORDER BY k.ord) AS pk FROM pg_index i
      CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY k(attnum, ord) JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
     WHERE i.indrelid = $1::regclass AND i.indisprimary`, [`public.${table}`])).rows[0].pk;
  const where = table === "business" ? "id" : "id_business";
  // after an id (0329) for a table keyed by it, as the cloud answers p_after; else from row `offset`
  return (await source.query(after === null
    ? `SELECT COALESCE(jsonb_agg(to_jsonb(x)), '[]') AS r FROM (SELECT * FROM public.${table} WHERE ${where} = 1 ORDER BY ${pk} OFFSET $1 LIMIT 1000) x`
    : `SELECT COALESCE(jsonb_agg(to_jsonb(x)), '[]') AS r FROM (SELECT * FROM public.${table} WHERE ${where} = 1 AND id > $1 ORDER BY ${pk} LIMIT 1000) x`,
    [after === null ? offset : after])).rows[0].r as unknown[];
}
let syncedTables: string[] = [];
/** Riva's highest Log id, as the real cloud answers it (download_rows: log_max_id). Why read, never a fixed number: other
 *  work adds Log rows to the dev database. Example: a fixed 500 stopped the Log copy at row 1000 of 1244, and this PC's
 *  next Log row took id 501, which Riva already had. */
const logMaxId = async () => Number((await source.query("SELECT COALESCE(max(id), 0) AS m FROM public.log WHERE id_business = 1")).rows[0].m);
const sent: { queue_id: number; table_name: string }[][] = [];
const reports: { p_copied: number | null; p_to_copy: number | null; p_unsent: number | null }[] = [];
const pushedErrors: { id: number; error_code: string }[] = [];
const cloudState = { failOn: null as number | null, replaced: false, position: 0, steps: [] as string[],
  syncType: "hybrid", switchTo: null as string | null, switchAt: null as string | null,
  posReset: null as { hash: string; requested_at: string } | null, confirmed: [] as string[],
  // during a move: the customers' online payments still on their way to a bill, as get_sync_position counts them (0307)
  paymentsWaiting: 0,
  // the customers who deleted their account, as the cloud lists them for this business
  deleted: [] as string[],
  // the first copy: every page asked, and the internet lost at the n-th page (null: never)
  pages: [] as { table: string; offset: number; after: number | null }[], loseAtPage: null as number | null };
let ordered = () => {};
const fakeCloud: Cloud = {
  businessId: () => 1,
  putPhoto: async () => { throw new Error("no photos in this test"); },
  getPhoto: async () => null,
  removePhotos: async () => undefined,
  read: async () => ({ status: 200, contentRange: null, body: "[]" }),
  // the cloud's live messages: `ordered()` says an order line changed, as Supabase does after a waiter's send
  watch: (table, onChange) => { if (table === "reservation_order") ordered = () => onChange("INSERT"); return () => { ordered = () => undefined; }; },
  fn: async () => { throw new Error("no cloud functions in this test"); },
  async rpc<T>(name: string, body: Record<string, unknown>): Promise<T> {
    if (cloudState.replaced) throw new CloudError("SERVER_REPLACED", 400);
    if (name === "switch_step") {
      cloudState.steps.push(String(body.p_step));
      if (body.p_step === "finish_to_cloud") { cloudState.syncType = "cloud"; cloudState.switchTo = null; }
      return { sync_type: cloudState.syncType } as T;
    }
    if (name === "download_rows") {
      if (body.p_table === null && body.p_count === false) return { tables: ["business", "business_sync", ...syncedTables], log_max_id: await logMaxId() } as T;
      if (body.p_count === true) return { count: await count(source, String(body.p_table)) } as T;
      if (body.p_table === null) {
        let total = 0;
        for (const t of ["business", "business_sync", ...syncedTables].filter((x) => x !== "log")) total += await count(source, t);
        return { tables: ["business", "business_sync", ...syncedTables], log_max_id: await logMaxId(), total_rows: total } as T;
      }
      const after = body.p_after === undefined || body.p_after === null ? null : Number(body.p_after);
      cloudState.pages.push({ table: String(body.p_table), offset: Number(body.p_offset), after });
      if (cloudState.pages.length === cloudState.loseAtPage) throw new CloudError("CLOUD_UNREACHABLE", 0, "the internet dropped");
      return { rows: await sourceRows(String(body.p_table), Number(body.p_offset), after) } as T;
    }
    if (name === "push_system_errors") {
      const rows = body.p_rows as { id: number; error_code: string }[];
      pushedErrors.push(...rows);
      return { accepted: rows.map((r) => r.id) } as T;
    }
    // cloud mode: the dev database is the cloud's side, with its own orders to print
    if (name === "list_print_jobs_cloud") return (await source.query("SELECT public.fn_print_jobs(1) AS r")).rows[0].r as T;
    if (name === "mark_lines_printed_cloud") return (await source.query("SELECT public.mark_lines_printed(1, $1::bigint[]) AS r", [body.p_ids])).rows[0].r as T;
    // and its bills (BILL PRINT RULE, 0241), the same way
    if (name === "list_bill_prints_cloud") return (await source.query("SELECT public.fn_bill_prints(1) AS r")).rows[0].r as T;
    if (name === "mark_bill_printed_cloud") return (await source.query("SELECT public.mark_bill_printed(1, $1, $2::timestamptz) AS r", [body.p_id_reservation, body.p_since])).rows[0].r as T;
    if (name === "list_deleted_customers") return cloudState.deleted as T;
    if (name === "report_local_server") { reports.push(body as (typeof reports)[number]); return { ok: true } as T; }
    if (name === "get_sync_position") return { last_applied_queue_id: cloudState.position, sync_type: cloudState.syncType,
      switch_requested_to: cloudState.switchTo, switch_requested_at: cloudState.switchAt, pos_reset: cloudState.posReset,
      online_payments_waiting: cloudState.paymentsWaiting } as T;
    if (name === "confirm_owner_pos_password") {
      cloudState.confirmed.push(String(body.p_requested_at));
      if (cloudState.posReset?.requested_at === body.p_requested_at) cloudState.posReset = null;
      return { cleared: true } as T;
    }
    if (name === "apply_sync_batch") {
      const rows = body.p_rows as { queue_id: number; table_name: string }[];
      if (cloudState.failOn !== null && rows.some((r) => r.queue_id === cloudState.failOn)) {
        const e = new CloudError("SYNC_ROW_FAILED", 400, "a row the cloud refused"); e.id = cloudState.failOn; throw e;
      }
      sent.push(rows);
      cloudState.position = Math.max(cloudState.position, ...rows.map((r) => r.queue_id));
      return { applied: rows.length } as T;
    }
    throw new Error(`unexpected ${name}`);
  },
};

before(async () => {
  if (skip) return;
  source = new pg.Client({ connectionString: DEV_ADMIN }); await source.connect();
  syncedTables = (await source.query(`SELECT DISTINCT c.relname AS t FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
     WHERE t.tgfoid = 'public.fn_sync_enqueue'::regproc ORDER BY 1`)).rows.map((r) => r.t);
  const admin = new pg.Client({ connectionString: DEV_ADMIN }); await admin.connect();
  await admin.query(`DROP DATABASE IF EXISTS ${SHOP} WITH (FORCE)`);
  await admin.query(`CREATE DATABASE ${SHOP}`);
  await admin.query(`ALTER DATABASE ${SHOP} SET app.origin = 'local'`);
  await admin.query(`ALTER DATABASE ${SHOP} SET timezone = 'UTC'`);
  await admin.end();
  shopAdmin = swap(DEV_ADMIN!, SHOP); shopUrl = swap(DEV_URL!, SHOP);
  await migrate(shopAdmin, new URL("../../../../sql/migrations/", import.meta.url).pathname);
  shop = new pg.Client({ connectionString: shopAdmin }); await shop.connect();
  const own = await ownDatabase(shopAdmin).read();
  assert.equal(own.copy, null, "a PC just installed holds no business");
  PC = pcId(pcSecret(KEY, own.built));
  db = openDatabase(shopUrl);
});
after(async () => { if (skip) return; await db.close(); await shop.end(); await source.end(); });

const count = async (c: pg.Client, table: string) =>
  Number((await c.query(`SELECT count(*) AS n FROM public.${table} WHERE ${table === "business" ? "id" : "id_business"} = 1`)).rows[0].n);

test("the first copy: every row of Riva, nothing of Adam, the counters past them, and the waiter logs in without the cloud", { skip }, async (t) => {
  // the real cloud is frozen during the copy (freeze_for_hybrid); the dev database is not: other test files save to it at the
  // same time. Example: one more Log row in the middle made "nothing added" fail, and three tests after it
  await source.query("BEGIN ISOLATION LEVEL REPEATABLE READ");
  // rolled back, never committed: the Log rows made below for the long history must never stay in the dev database when a
  // check fails before they are taken back. Example: one failed run left 1,500 copies of Riva's Log rows there for good
  t.after(() => source.query("ROLLBACK"));
  // a field the cloud has and this PC does not: the copy stops and saves nothing. Before, the insert dropped the field
  // and the copy still said it worked.
  const extra: Cloud = { ...fakeCloud, async rpc<T>(name: string, body: Record<string, unknown>): Promise<T> {
    if (name === "download_rows" && body.p_table === "business") {
      const rows = await sourceRows("business", 0) as Record<string, unknown>[];
      if (!rows.length) throw new Error("the dev database has no business 1");
      return { rows: rows.map((r) => ({ ...r, brand_new: true })) } as T;
    }
    return fakeCloud.rpc(name, body);
  } };
  await assert.rejects(downloadBusiness({ adminUrl: shopAdmin, cloud: extra, idBusiness: 1, idLocalServer: PC, freeze: false }),
    (e: unknown) => e instanceof DownloadError && e.code === "PC_OLDER" && /business\.brand_new/.test((e as Error).message));
  assert.equal(await count(shop, "business"), 0, "a refused copy saves nothing");
  // a whole table this PC lacks is the same cause, so it gets the same way out (Update now); before: "Something went wrong"
  const newTable: Cloud = { ...fakeCloud, rpc: async <T>(name: string, body: Record<string, unknown>) =>
    (name === "download_rows" && body.p_table === null ? { tables: ["brand_new_table"], log_max_id: 0 } as T : fakeCloud.rpc<T>(name, body)) };
  await assert.rejects(downloadBusiness({ adminUrl: shopAdmin, cloud: newTable, idBusiness: 1, idLocalServer: PC, freeze: false }),
    (e: unknown) => e instanceof DownloadError && e.code === "PC_OLDER" && /brand_new_table/.test((e as Error).message));
  await shop.query("TRUNCATE public.business CASCADE");
  cloudState.pages.length = 0;
  cloudState.steps.length = 0;
  // the internet drops at the 6th page: what was copied stays, and the next try goes on after it (owner, 2026-12-02).
  // Before, the whole copy was undone and every try after a finished copy was refused (LOCAL_NOT_EMPTY)
  // simulate a pending owner POS password reset on the cloud's business_sync row during the copy: local must clear both
  // pos_reset_hash and pos_reset_at so sync will actually apply it instead of treating it as "already" applied
  const cloudWithReset: Cloud = { ...fakeCloud, async rpc<T>(name: string, body: Record<string, unknown>): Promise<T> {
    const res = await fakeCloud.rpc<T>(name, body);
    if (name === "download_rows" && body.p_table === "business_sync" && !body.p_count) {
      const r = res as { rows: Record<string, unknown>[] };
      return { rows: r.rows.map((row) => ({ ...row, pos_reset_hash: "$2b$10$012345678901234567890u0123456789012345678901234567890", pos_reset_at: "2026-12-20T21:00:00Z" })) } as T;
    }
    return res;
  } };
  cloudState.loseAtPage = 6;
  await assert.rejects(downloadBusiness({ adminUrl: shopAdmin, cloud: cloudWithReset, idBusiness: 1, idLocalServer: PC, freeze: true }),
    /internet dropped/, "the copy stops when the internet drops");
  cloudState.loseAtPage = null;
  const before = cloudState.pages.slice(0, 5);
  assert.equal(await count(shop, "business"), 1, "the business copied before the drop is kept");
  const own = ownDatabase(shopAdmin), half = await own.read();
  assert.deepEqual(half.copy, { id_business: 1, slug: "riva", type: "restaurant", pc: PC, replaced: false, stage: "half" }, "a restart now knows its business and that the copy is not whole");
  const had = new Map<string, number>(), hadId = new Map<string, number>();
  for (const b of before) {
    had.set(b.table, await count(shop, b.table));
    if (b.after !== null) hadId.set(b.table, Number((await shop.query(`SELECT COALESCE(max(id), 0) AS m FROM public.${b.table} WHERE ${b.table === "business" ? "id" : "id_business"} = 1`)).rows[0].m));
  }
  cloudState.pages.length = 0;
  const seen: Progress[] = [];
  const done = await downloadBusiness({ adminUrl: shopAdmin, cloud: fakeCloud, idBusiness: 1, idLocalServer: PC, freeze: false, onProgress: (p) => seen.push(p) });
  const askedAgain = cloudState.pages.filter((x) => x.after === null ? x.offset < (had.get(x.table) ?? 0) : x.after < (hadId.get(x.table) ?? 0));
  assert.ok(cloudState.pages.some((x) => x.table === "reservation" && x.after !== null), "a table keyed by its id is asked for after the last id (0329)");
  assert.deepEqual(askedAgain, [], "the next try asks only for rows not copied yet");
  assert.deepEqual([seen[0].rows, seen.at(-1)!.rows], [0, done.rows], "the progress starts at 0 and ends at every row copied");
  assert.equal(seen.at(-1)!.total, done.rows, "of the total the cloud announced: 100%");
  assert.ok(seen.every((p, i) => i === 0 || p.rows >= seen[i - 1].rows), "and it only rises");
  assert.deepEqual(cloudState.steps, ["freeze_for_hybrid"], "the cloud was frozen first, once");
  assert.ok(done.rows > 20);
  for (const t of ["business", "business_sync", ...syncedTables.filter((x) => x !== "log")]) {
    assert.equal(await count(shop, t), await count(source, t), `${t}: every row`);
  }
  assert.equal(Number((await shop.query("SELECT count(*) AS n FROM public.business WHERE id <> 1")).rows[0].n), 0, "nothing of Adam");
  assert.equal(Number((await shop.query("SELECT count(*) AS n FROM public.sync_queue")).rows[0].n), 0, "nothing queued back to the cloud");
  const s = (await shop.query("SELECT id_local_server::text AS id, is_log_download_done AS log, log_download_until::bigint AS until, pos_reset_hash AS rh, pos_reset_at AS ra FROM public.business_sync WHERE id_business = 1")).rows[0];
  assert.deepEqual({ id: s.id, log: s.log, until: Number(s.until), rh: s.rh, ra: s.ra }, { id: PC, log: false, until: done.logMaxId, rh: null, ra: null }, "this PC is the server; the Log cutoff is saved and any cloud pos_reset is cleared");
  const bill = Number((await shop.query("SELECT max(id) AS m FROM public.reservation")).rows[0].m);
  assert.ok(Number((await shop.query("SELECT last_value FROM public.reservation_id_seq")).rows[0].last_value) > bill, "a new bill gets a new id");
  assert.ok(Number((await shop.query("SELECT last_value FROM public.log_id_seq")).rows[0].last_value) >= await logMaxId(), "a new Log row never takes an old one's id");
  const login = await db.asLogin("fasolya_login", {}, async (q) =>
    (await q("SELECT public.check_staff_password('riva', 'waiter', 'Waiter#2026', '10.0.0.9') AS r")).rows[0].r);
  assert.equal(login.ok, true, "the waiter's own password works on the new PC, offline");
  // a try after the copy finished (its answer, or 'hybrid_started''s, was lost): nothing is copied twice, it just ends
  const again = await downloadBusiness({ adminUrl: shopAdmin, cloud: fakeCloud, idBusiness: 1, idLocalServer: PC, freeze: false });
  assert.equal(again.rows, done.rows, "a finished copy tried again: done, nothing added");
  for (const t of ["business", "business_sync", ...syncedTables.filter((x) => x !== "log")]) {
    assert.equal(await count(shop, t), await count(source, t), `${t}: still every row once`);
  }
  assert.equal((await own.read()).copy?.stage, "half", "not opened before the cloud heard that the copy is done");
  await own.open(1);
  assert.deepEqual(await own.read(), { built: half.built, copy: { ...half.copy, stage: "ready" } }, "opened: this PC works for the business, and is still the same PC");
  assert.equal(Number((await shop.query("SELECT count(*) AS n FROM public.sync_queue")).rows[0].n), 0, "nothing queued back to the cloud");
  // never over another business, nor over an older copy made under another PC id
  await assert.rejects(downloadBusiness({ adminUrl: shopAdmin, cloud: fakeCloud, idBusiness: 2, idLocalServer: PC, freeze: false }),
    /already holds another business/, "never over another business");
  await assert.rejects(downloadBusiness({ adminUrl: shopAdmin, cloud: fakeCloud, idBusiness: 1, idLocalServer: randomUUID(), freeze: false }),
    /already holds another business, or an older copy/, "never over an older copy of another PC id");
  // Riva's Log history, made the real way: a waiter opens a bill on her copy (taken back at the end). Why: a dev database just
  // built has no Log row of hers, so the two checks below found nothing to copy and the internet never dropped (the test failed
  // on every fresh dev-setup and passed only once other tests had left Log rows behind)
  await source.query("SAVEPOINT long_history");
  await source.query("SET LOCAL ROLE authenticated");
  await source.query("SELECT set_config('request.jwt.claims', $1, true)", [JSON.stringify({ sub: randomUUID(), role: "authenticated", id_business: 1,
    id_staff: 1000, iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600 })]);
  await source.query("SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')");
  await source.query("RESET ROLE");
  assert.ok(await count(source, "log") > 0, "Riva has a Log history to copy");
  {
    const logExtra: Cloud = { ...fakeCloud, async rpc<T>(name: string, body: Record<string, unknown>): Promise<T> {
      if (name === "download_rows" && body.p_table === "log") {
        const rows = await sourceRows("log", Number(body.p_offset), body.p_after === undefined || body.p_after === null ? null : Number(body.p_after)) as Record<string, unknown>[];
        return { rows: rows.map((r) => ({ ...r, brand_new: true })) } as T;
      }
      return fakeCloud.rpc(name, body);
    } };
    await assert.rejects(downloadLog({ adminUrl: shopAdmin, cloud: logExtra, idBusiness: 1, logMaxId: await logMaxId() }),
      (e: unknown) => e instanceof DownloadError && e.code === "PC_OLDER" && /log\.brand_new/.test((e as Error).message));
    assert.equal(await count(shop, "log"), 0, "a refused Log page saves nothing");
  }
  // the internet drops at the second page of a long history (Riva's own rows again and again, taken back afterwards): the next
  // try goes on from that page, and every row is here once. The 1,500 are made from her first 50 rows, so this stays quick however
  // long the dev Log grows (from all of them it took 28 s and more, and the other files' logins waited behind it)
  const realMax = await logMaxId(), logPages: number[] = [];
  await source.query("SET LOCAL session_replication_role = replica");
  await source.query(`INSERT INTO public.log SELECT (jsonb_populate_record(l, jsonb_build_object('id', $1 + row_number() OVER (ORDER BY g, l.id)))).*
    FROM public.log l, generate_series(1, 1500) g WHERE l.id_business = 1
     AND l.id IN (SELECT id FROM public.log WHERE id_business = 1 AND id <= $1 ORDER BY id LIMIT 50) ORDER BY g, l.id LIMIT 1500`, [realMax]);
  let from = 0, drop = true;
  const dropping: Cloud = { ...fakeCloud, async rpc<T>(name: string, body: Record<string, unknown>): Promise<T> {
    if (name === "download_rows" && body.p_table === "log") {
      logPages.push(Number(body.p_after));
      if (drop && Number(body.p_after) > 0) { drop = false; throw new CloudError("CLOUD_UNREACHABLE", 0, "the internet dropped"); }
    }
    return fakeCloud.rpc(name, body);
  } };
  const old = async () => downloadLog({ adminUrl: shopAdmin, cloud: dropping, idBusiness: 1, logMaxId: await logMaxId(), from, onPage: (next) => { from = next; } });
  await assert.rejects(old(), /internet dropped/);
  assert.ok(await old() !== null);
  assert.equal(logPages[0], 0, "the first page after id 0");
  assert.ok(logPages[1] > 0 && logPages[2] === logPages[1], "then after the last id of the first page, and again from there: not from the start again");
  assert.equal(await count(shop, "log"), await count(source, "log"), "every row, once");
  // 0410 regression: a new local Log row syncs up to the cloud before downloadLog finishes; using the saved
  // log_download_until cutoff, downloadLog still copies every old row <= realMax instead of skipping them
  await shop.query("BEGIN");
  await shop.query("SET LOCAL session_replication_role = replica");
  await shop.query("DELETE FROM public.log WHERE id_business = 1");
  await shop.query("UPDATE public.business_sync SET is_log_download_done = false, log_download_until = $1 WHERE id_business = 1", [realMax]);
  const sampleLog = (await source.query("SELECT * FROM public.log WHERE id_business = 1 AND id <= $1 ORDER BY id LIMIT 1", [realMax])).rows[0];
  const newerId = realMax + 5000;
  await source.query(`INSERT INTO public.log SELECT (jsonb_populate_record(NULL::public.log, $1::jsonb || jsonb_build_object('id', $2::bigint))).*`,
    [JSON.stringify(sampleLog), newerId]);
  await shop.query(`INSERT INTO public.log SELECT (jsonb_populate_record(NULL::public.log, $1::jsonb || jsonb_build_object('id', $2::bigint))).*`,
    [JSON.stringify(sampleLog), newerId]);
  await shop.query("COMMIT");
  const copiedOld = await downloadLog({ adminUrl: shopAdmin, cloud: fakeCloud, idBusiness: 1 });
  assert.ok(copiedOld !== null && copiedOld > 0, "old Log rows copied despite newer synced local row");
  const oldOnSource = Number((await source.query("SELECT count(*) AS n FROM public.log WHERE id_business = 1 AND id <= $1", [realMax])).rows[0].n);
  const oldOnShop = Number((await shop.query("SELECT count(*) AS n FROM public.log WHERE id_business = 1 AND id <= $1", [realMax])).rows[0].n);
  assert.equal(oldOnShop, oldOnSource, "every old row up to log_download_until is here");
  const doneSync = (await shop.query("SELECT is_log_download_done AS d, log_download_until AS u FROM public.business_sync WHERE id_business = 1")).rows[0];
  assert.deepEqual(doneSync, { d: true, u: null }, "marked done and cutoff cleared");
  await source.query("ROLLBACK TO SAVEPOINT long_history");
  await shop.query("BEGIN");
  await shop.query("SET LOCAL session_replication_role = replica");
  await shop.query("DELETE FROM public.log WHERE id_business = 1");
  await shop.query("UPDATE public.business_sync SET is_log_download_done = false, log_download_until = $1 WHERE id_business = 1", [await logMaxId()]);
  await shop.query("COMMIT");
  assert.equal(await downloadLog({ adminUrl: shopAdmin, cloud: fakeCloud, idBusiness: 1, logMaxId: await logMaxId() }) !== null, true, "then the old Log rows");
  assert.equal(await count(shop, "log"), await count(source, "log"));
  assert.equal(await downloadLog({ adminUrl: shopAdmin, cloud: fakeCloud, idBusiness: 1, logMaxId: await logMaxId() }), null, "once only");
});

// before: ownDatabase read min(applied_at) across all migrations; an update run while the PC's clock was behind install
// time (dead clock battery after a power cut) recorded an earlier applied_at, changed pcSecret/pcId and bricked the PC
test("a later migration applied with a clock behind install time keeps the same PC identity and never marks it replaced", { skip }, async (t) => {
  const before = await ownDatabase(shopAdmin).read();
  t.after(async () => { await shop.query("DELETE FROM public.schema_migration WHERE version = 999999"); });
  await shop.query(
    "INSERT INTO public.schema_migration (version, name, runs_on, status, applied_at) VALUES (999999, 'clock_back_test', 'local', 'applied', '2020-01-01T00:00:00Z')");
  const after = await ownDatabase(shopAdmin).read();
  assert.equal(after.built, before.built, "migration #1's timestamp still sets built, never the backdated later migration");
  const p = await createPairing({ own: ownDatabase(shopAdmin), key: KEY, cloudUrl: "http://127.0.0.1:9", cloudKey: "k" });
  assert.equal(p.state().id_local_server, PC, "the PC keeps its exact id");
  assert.equal(p.stage(), "ready", "and stays ready instead of flipping to SERVER_REPLACED");
});

/** The waiter opens a takeaway bill on this PC, which queues its rows for the cloud. */
const open = () => {
  const claims = { sub: randomUUID(), role: "authenticated", id_business: 1, id_staff: 1000, iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600 };
  return db.asLogin("authenticated", claims, async (q) =>
    (await q("SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway') AS r")).rows[0].r);
};

test("the sync worker sends the PC's changes in order; a refused row waits, the rows before it go; switched off, it stops", { skip }, async () => {
  await open();
  const queued = (await shop.query("SELECT id FROM public.sync_queue WHERE id_business = 1 ORDER BY id")).rows.map((r) => Number(r.id));
  assert.ok(queued.length >= 2, "a new bill queued its rows");
  let replaced = false;
  const sync = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => { replaced = true; }, log: () => undefined, sleepMs: 200,
    reportMs: 0 });
  const until = async (ok: () => Promise<boolean>) => { for (let i = 0; i < 100 && !(await ok()); i++) await new Promise((r) => setTimeout(r, 50)); };
  const pending = async () => Number((await shop.query("SELECT count(*) AS n FROM public.sync_queue WHERE status <> 'completed'")).rows[0].n);
  await until(async () => (await pending()) === 0);
  assert.equal(await pending(), 0, "all sent");
  assert.deepEqual(sent.flat().map((r) => r.queue_id), queued, "in queue order, each once");
  await until(async () => reports.at(-1)?.p_unsent === 0);
  assert.equal(reports.at(-1)?.p_unsent, 0, "and it told the cloud nothing waits any more (the owner's Shop PC card)");
  // the cloud refuses the second row of the next bill: the first goes alone, the second waits for its retry
  sent.length = 0;
  const before = Number((await shop.query("SELECT max(id) AS m FROM public.sync_queue")).rows[0].m);
  await open();
  const next = (await shop.query("SELECT id FROM public.sync_queue WHERE id > $1 ORDER BY id", [before])).rows.map((r) => Number(r.id));
  cloudState.failOn = next[1];
  sync.wake();
  await until(async () => Number((await shop.query("SELECT attempts FROM public.sync_queue WHERE id = $1", [next[1]])).rows[0].attempts) > 0
    && sent.flat().some((r) => r.queue_id === next[0]));
  const failed = (await shop.query("SELECT status, attempts, next_attempt_at > now() AS later FROM public.sync_queue WHERE id = $1", [next[1]])).rows[0];
  assert.deepEqual(failed, { status: "pending", attempts: 1, later: true }, "the refused row waits for its retry, counted");
  assert.deepEqual(sent.flat().map((r) => r.queue_id), [next[0]], "the row before it went alone; nothing after it skipped ahead");
  // a newer PC is approved: this one switches itself off and takes no more writes
  cloudState.failOn = null; cloudState.replaced = true;
  await shop.query("UPDATE public.sync_queue SET next_attempt_at = now() WHERE id = $1", [next[1]]);
  sync.wake();
  await until(async () => replaced);
  assert.equal(replaced, true);
  assert.equal((await shop.query("SELECT is_replaced AS r FROM public.business_sync WHERE id_business = 1")).rows[0].r, true);
  await assert.rejects(open(), (e: { detail?: string }) => (e.detail ?? "").includes("SERVER_REPLACED"), "no write after it was switched off");
  await sync.stop();
});

test("the log worker sends this PC's error rows to the cloud, oldest first, and marks them sent once the cloud has them", { skip }, async () => {
  cloudState.replaced = false;   // the test before switched this PC off; the cloud takes its error rows again
  await shop.query("SET app.origin = 'local'");
  await shop.query("SELECT public.log_system_error(1, 'sync', 'SYNC_STUCK_ROWS', 'a change stuck for 31 minutes', '{}', 'warning', 'sync_queue', 7)");
  await shop.query("SELECT public.log_system_error(1, 'api', 'UNKNOWN', 'a staff call failed', '{}', 'critical')");
  const unsent = async () => Number((await shop.query("SELECT count(*) AS n FROM public.system_error_log WHERE id_business = 1 AND origin = 'local' AND NOT is_synced")).rows[0].n);
  // the certificate's warning, as the program writes it (errorlog.ts): its own role, its own business
  await logCertificateNotRenewed(db, 1, 15, "the DNS record was refused");
  await logCertificateNotRenewed(db, 1, null, "the DNS record was refused");
  const written = (await shop.query(`SELECT severity, error_message AS m, error_details AS d FROM public.system_error_log
     WHERE id_business = 1 AND error_code = 'CERTIFICATE_NOT_RENEWED' ORDER BY counter`)).rows;
  assert.deepEqual(written.map((r) => [r.severity, r.d]), [["warning", { days_left: 15, reason: "the DNS record was refused" }],
    ["critical", { days_left: null, reason: "the DNS record was refused" }]]);
  assert.match(written[0].m, /15 days left/);
  // a wrong clock (clock.ts, LOCAL CLOCK RULE)
  await logClockDrift(db, 1, new Date("2020-01-01T00:00:00Z"), new Date("2020-01-01T01:30:00Z"));
  const drift = (await shop.query("SELECT severity, error_message AS m, error_details AS d FROM public.system_error_log WHERE id_business = 1 AND error_code = 'SYNC_CLOCK_DRIFT'")).rows;
  assert.deepEqual(drift, [{ severity: "warning", m: "the shop PC's clock is 90 minutes behind the cloud's",
    d: { here: "2020-01-01T00:00:00.000Z", cloud: "2020-01-01T01:30:00.000Z", minutes: -90 } }]);
  // the setup page's port held by another program (port.ts)
  await logPortBusy(db, 1, 3400, "EADDRINUSE");
  assert.deepEqual((await shop.query("SELECT severity, error_details AS d FROM public.system_error_log WHERE id_business = 1 AND error_code = 'PORT_BUSY'")).rows,
    [{ severity: "warning", d: { port: 3400, reason: "EADDRINUSE" } }]);
  // a failure nobody foresaw, caught by the net under every door (guard.ts)
  const at = new Date("2026-12-03T20:00:00Z");
  await logProgramError(db, 1, "a live message", new Error("not foreseen"), at);
  const net = (await shop.query("SELECT severity, error_message AS m, error_details AS d FROM public.system_error_log WHERE id_business = 1 AND error_code = 'PROGRAM_ERROR'")).rows;
  assert.deepEqual([net.length, net[0].severity, net[0].m, net[0].d.reason, net[0].d.at], [1, "critical", "a live message failed on the shop PC; the program went on", "not foreseen", at.toISOString()]);
  // the database was away, and answers again (guard.ts): a warning with its own code, since it restarts for its fixes too
  await logProgramError(db, 1, "a request", new DatabaseAway(new Error("connect ECONNREFUSED")), at);
  assert.deepEqual((await shop.query("SELECT severity, error_message AS m, error_details ->> 'at' AS at FROM public.system_error_log WHERE id_business = 1 AND error_code = 'DATABASE_AWAY'")).rows,
    [{ severity: "warning", m: "a request failed on the shop PC: its database did not answer", at: at.toISOString() }]);
  // it had stopped, and the program started it again (database-watch.ts)
  await logDatabaseRestarted(db, 1, at);
  assert.deepEqual((await shop.query("SELECT severity, error_details AS d FROM public.system_error_log WHERE id_business = 1 AND error_code = 'DATABASE_RESTARTED'")).rows,
    [{ severity: "warning", d: { at: at.toISOString() } }]);
  assert.ok((await unsent()) >= 9);
  const logs = startLogPush({ db, cloud: fakeCloud, idBusiness: 1, log: () => undefined, sleepMs: 100 });
  for (let i = 0; i < 100 && (await unsent()) > 0; i++) await new Promise((r) => setTimeout(r, 50));
  await logs.stop();
  assert.equal(await unsent(), 0, "every row marked sent");
  assert.deepEqual(pushedErrors.slice(-9).map((r) => r.error_code), ["SYNC_STUCK_ROWS", "UNKNOWN", "CERTIFICATE_NOT_RENEWED", "CERTIFICATE_NOT_RENEWED", "SYNC_CLOCK_DRIFT", "PORT_BUSY", "PROGRAM_ERROR", "DATABASE_AWAY", "DATABASE_RESTARTED"], "in the order they were written");
});

test("no count: with the queue empty, day after day, the worker never asks the cloud to count a table", { skip }, async () => {
  cloudState.replaced = false; cloudState.failOn = null;
  await shop.query("UPDATE public.business_sync SET is_replaced = false, last_compared_day = NULL WHERE id_business = 1");
  const sync = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, log: () => undefined,
    sleepMs: 100, reportMs: 0 });
  const waiting = async () => (await shop.query("SELECT count(*) AS n FROM public.sync_queue WHERE status <> 'completed'")).rows[0].n;
  for (let i = 0; i < 200 && (await waiting()) !== "0"; i++) await new Promise((r) => setTimeout(r, 50));
  await new Promise((r) => setTimeout(r, 500));   // a few quiet rounds after it, where the daily comparison used to run
  await sync.stop();
  assert.equal(await waiting(), "0", "everything was sent: the row refused before went first");
  assert.equal((await shop.query("SELECT last_compared_day AS d FROM public.business_sync WHERE id_business = 1")).rows[0].d, null,
    "and no daily comparison marked done here");
});

test("stopping the PC while a slow batch is under way: it stops at once, no row counts as failed, and the rows go at the next start", { skip }, async () => {
  cloudState.replaced = false; cloudState.failOn = null;
  await shop.query("UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1");
  await open();
  const waiting = async () => (await shop.query("SELECT count(*)::int AS n, COALESCE(sum(attempts), 0)::int AS tries FROM public.sync_queue WHERE status <> 'completed'")).rows[0];
  assert.ok((await waiting()).n > 0, "a change waits");
  let started = false;
  const slow = { ...fakeCloud, rpc: <T>(name: string, body: Record<string, unknown>, bulk?: { quit?: AbortSignal }) => name !== "apply_sync_batch"
    ? fakeCloud.rpc<T>(name, body)
    : new Promise<T>((_, reject) => { started = true; bulk!.quit!.addEventListener("abort", () => reject(new CloudError("CLOUD_UNREACHABLE", 502))); }) };
  const before = await waiting();
  const sync = startSync({ db, dbUrl: shopUrl, cloud: slow, idBusiness: 1, onReplaced: () => undefined, log: () => undefined, sleepMs: 100 });
  for (let i = 0; i < 100 && !started; i++) await new Promise((r) => setTimeout(r, 50));
  assert.ok(started, "the batch is under way");
  const t0 = Date.now();
  await sync.stop();
  assert.ok(Date.now() - t0 < 2_000, "not held up by the slow line");
  assert.deepEqual(await waiting(), before, "still waiting, none marked failed");
  const again = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, log: () => undefined, sleepMs: 100 });
  for (let i = 0; i < 100 && (await waiting()).n > 0; i++) await new Promise((r) => setTimeout(r, 50));
  await again.stop();
  assert.equal((await waiting()).n, 0, "sent at the next start");
});

// before, marking the rows sent here failing after the cloud had saved them was taken for the cloud refusing the first row: that
// row was counted as failed, waited for its retry (longer each time), and the log said "refused". Example: Riva's PC was busy a
// moment after table 7's payment reached the cloud; the log said "row 812 refused" although the cloud refused nothing
test("the cloud saved a batch but marking it sent here fails: no row counts as refused, and the rows go again next round", { skip }, async () => {
  cloudState.replaced = false; cloudState.failOn = null;
  await shop.query("UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1");
  const waiting = async () => (await shop.query("SELECT count(*)::int AS n FROM public.sync_queue WHERE status <> 'completed'")).rows[0].n as number;
  const flush = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, log: () => undefined, sleepMs: 100 });
  for (let i = 0; i < 100 && (await waiting()) > 0; i++) await new Promise((r) => setTimeout(r, 50));
  await flush.stop();
  assert.equal(await waiting(), 0, "nothing waits before the test");
  const top = Number((await shop.query("SELECT COALESCE(max(id), 0) AS m FROM public.sync_queue")).rows[0].m);
  await open();   // a waiter's new bill: its rows wait to be sent
  const ids = (await shop.query("SELECT id FROM public.sync_queue WHERE id > $1 ORDER BY id", [top])).rows.map((r) => Number(r.id));
  assert.ok(ids.length >= 2, "the bill queued at least two rows");
  // another connection on this PC holds the batch's last row for 1.5 seconds, as a long job would: marking the batch sent
  // runs out of its time (1 second here), after the cloud has saved it; the hold ends before the worker's next round
  const holder = new pg.Client({ connectionString: shopAdmin }); await holder.connect();
  let held = false;
  const cloud = { ...fakeCloud, rpc: async <T>(name: string, body: Record<string, unknown>, bulk?: { quit?: AbortSignal }) => {
    if (name === "apply_sync_batch" && !held) {
      held = true;
      const rows = body.p_rows as { queue_id: number }[];
      await holder.query("BEGIN");
      await holder.query("SELECT 1 FROM public.sync_queue WHERE id = $1 FOR UPDATE", [rows.at(-1)!.queue_id]);
      setTimeout(() => { void holder.query("ROLLBACK"); }, 1_500);
    }
    return fakeCloud.rpc<T>(name, body, bulk);
  } } as Cloud;
  // the same database, each statement given 1 second instead of 10, so the test does not wait 10 seconds for the time-out
  const quick: Database = { ...db, asLogin: (role, claims, run, limitMs) => db.asLogin(role, claims, run, Math.min(limitMs ?? 10_000, 1_000)) };
  const said: string[] = [];
  const sync = startSync({ db: quick, dbUrl: shopUrl, cloud, idBusiness: 1, onReplaced: () => undefined, log: (m) => said.push(m), sleepMs: 200 });
  for (let i = 0; i < 160 && !(held && (await waiting()) === 0); i++) await new Promise((r) => setTimeout(r, 50));
  await sync.stop();
  await holder.end();
  assert.ok(held, "the cloud saved the batch while the row was held here");
  assert.equal(await waiting(), 0, "sent again at the next round, without waiting for a retry");
  const tries = (await shop.query("SELECT COALESCE(max(attempts), 0)::int AS n FROM public.sync_queue WHERE id = ANY($1::bigint[])", [ids])).rows[0].n;
  assert.equal(tries, 0, "no row counted as refused by the cloud");
  assert.ok(!said.some((m) => m.includes("refused")), `nothing said the cloud refused a row: ${said.join(" | ")}`);
});

// before, a batch too heavy for the cloud's time limit (Postgres 57014) was sent again whole and cut off again, forever.
// Example: after a 3-hour outage, 200 heavy changes took 9 seconds and the cloud allows 8; nothing reached the cloud again
test("a batch the cloud runs out of time for is halved until it goes, then batches are full again; one row alone waits for its retry", { skip }, async () => {
  cloudState.replaced = false; cloudState.failOn = null;
  await shop.query("UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1");
  const waiting = async () => (await shop.query("SELECT count(*)::int AS n FROM public.sync_queue WHERE status <> 'completed'")).rows[0].n as number;
  const until = async (ok: () => Promise<boolean>) => { for (let i = 0; i < 160 && !(await ok()); i++) await new Promise((r) => setTimeout(r, 50)); };
  const flush = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, log: () => undefined, sleepMs: 100 });
  await until(async () => (await waiting()) === 0);
  await flush.stop();
  assert.equal(await waiting(), 0, "nothing waits before the test");
  const top = Number((await shop.query("SELECT COALESCE(max(id), 0) AS m FROM public.sync_queue")).rows[0].m);
  await open(); await open();   // two waiters' bills, queued while the worker is off
  const ids = (await shop.query("SELECT id FROM public.sync_queue WHERE id > $1 ORDER BY id", [top])).rows.map((r) => Number(r.id));
  assert.ok(ids.length >= 4, "the two bills queued at least four rows");
  // the cloud takes too long for any batch of more than one row that holds the heavy row; one row alone is quick enough
  let heavy: number | null = ids[1], always = false;
  const batches: number[][] = [];
  const timedOut = () => { const e = new CloudError("CLOUD_UNREACHABLE", 502, "canceling statement due to statement timeout"); e.timedOut = true; return e; };
  const cloud = { ...fakeCloud, rpc: async <T>(name: string, body: Record<string, unknown>, bulk?: { quit?: AbortSignal }) => {
    if (name === "apply_sync_batch") {
      const rows = (body.p_rows as { queue_id: number }[]).map((r) => r.queue_id);
      batches.push(rows);
      if (heavy !== null && rows.includes(heavy) && (always || rows.length > 1)) throw timedOut();
    }
    return fakeCloud.rpc<T>(name, body, bulk);
  } } as Cloud;
  const said: string[] = [];
  const sync = startSync({ db, dbUrl: shopUrl, cloud, idBusiness: 1, onReplaced: () => undefined, log: (m) => said.push(m), sleepMs: 100 });
  await until(async () => (await waiting()) === 0);
  assert.equal(await waiting(), 0, "every row reached the cloud");
  assert.deepEqual(batches[0], ids, "the first try was the whole queue");
  for (let i = 1; i < batches.length && batches[i - 1].includes(ids[1]) && batches[i - 1].length > 1; i++)
    assert.equal(batches[i].length, Math.ceil(batches[i - 1].length / 2), "each timeout halved the next batch");
  assert.ok(batches.some((b) => b.length === 1 && b[0] === ids[1]), "the heavy row went alone");
  const tries = (await shop.query("SELECT COALESCE(max(attempts), 0)::int AS n FROM public.sync_queue WHERE id = ANY($1::bigint[])", [ids])).rows[0].n;
  assert.equal(tries, 0, "no row counted as refused: nothing in them was wrong");
  assert.deepEqual(sent.flat().map((r) => r.queue_id).filter((id) => ids.includes(id)), ids, "in queue order, each once");
  assert.ok(said.some((m) => m.includes("200 at a time again")), `full batches again after the heavy rows: ${said.join(" | ")}`);
  // after the heavy rows, a new bill goes in one batch again
  batches.length = 0;
  const top2 = Number((await shop.query("SELECT max(id) AS m FROM public.sync_queue")).rows[0].m);
  await open();
  const next = (await shop.query("SELECT id FROM public.sync_queue WHERE id > $1 ORDER BY id", [top2])).rows.map((r) => Number(r.id));
  sync.wake();
  await until(async () => (await waiting()) === 0);
  assert.deepEqual(batches, [next], "the next bill's rows went in one batch");
  // one row the cloud runs out of time for even alone: it waits for its retry like a refused row, counted, and the rest wait behind it
  batches.length = 0;
  const top3 = Number((await shop.query("SELECT max(id) AS m FROM public.sync_queue")).rows[0].m);
  await open();
  const third = (await shop.query("SELECT id FROM public.sync_queue WHERE id > $1 ORDER BY id", [top3])).rows.map((r) => Number(r.id));
  heavy = third[0]; always = true;
  sync.wake();
  await until(async () => Number((await shop.query("SELECT attempts FROM public.sync_queue WHERE id = $1", [third[0]])).rows[0].attempts) > 0);
  const stuck = (await shop.query("SELECT status, attempts, next_attempt_at > now() AS later FROM public.sync_queue WHERE id = $1", [third[0]])).rows[0];
  assert.deepEqual(stuck, { status: "pending", attempts: 1, later: true }, "one row alone that times out waits for its retry, counted");
  assert.ok(!batches.some((b) => b.some((id) => id > third[0] && !b.includes(third[0]))), "nothing after it skipped ahead");
  // the cloud is quick again: it goes at its retry, and the rest behind it
  heavy = null;
  await shop.query("UPDATE public.sync_queue SET next_attempt_at = now() WHERE id = $1", [third[0]]);
  sync.wake();
  await until(async () => (await waiting()) === 0);
  await sync.stop();
  assert.equal(await waiting(), 0, "sent once the cloud was quick again");
});

// before, a change queued while the worker was busy (its report) lost its wake-up and waited the full sleep. Example: a bill
// closed while the round reported to the cloud reached the owner's screen at home 30 seconds late
test("a change queued while the worker is busy is sent right after that round, not after its sleep", { skip }, async () => {
  cloudState.replaced = false; cloudState.failOn = null;
  await shop.query("UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1");
  const waiting = async () => (await shop.query("SELECT count(*)::int AS n FROM public.sync_queue WHERE status <> 'completed'")).rows[0].n as number;
  const flush = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, log: () => undefined, sleepMs: 100 });
  for (let i = 0; i < 100 && (await waiting()) > 0; i++) await new Promise((r) => setTimeout(r, 50));
  await flush.stop();
  assert.equal(await waiting(), 0, "nothing waits before the test");
  let reporting = false, release = () => {};
  const held = new Promise<void>((r) => { release = r; });
  const busy = { ...fakeCloud, rpc: async <T>(name: string, body: Record<string, unknown>, bulk?: { quit?: AbortSignal }) => {
    if (name === "report_local_server" && !reporting) { reporting = true; await held; }   // the first report: the worker is busy
    return fakeCloud.rpc<T>(name, body, bulk);
  } };
  const sync = startSync({ db, dbUrl: shopUrl, cloud: busy, idBusiness: 1, onReplaced: () => undefined, log: () => undefined,
    sleepMs: 60_000, reportMs: 0 });
  for (let i = 0; i < 100 && !reporting; i++) await new Promise((r) => setTimeout(r, 50));
  assert.ok(reporting, "the round found nothing to send and is busy reporting");
  await open();   // a waiter's change, queued in the middle of that round
  sync.wake();
  release();
  const t0 = Date.now();
  for (let i = 0; i < 100 && (await waiting()) > 0; i++) await new Promise((r) => setTimeout(r, 50));
  await sync.stop();
  assert.equal(await waiting(), 0, "sent");
  assert.ok(Date.now() - t0 < 5_000, "right after the round, not after the 60-second sleep");
});

test("the sync lock: a lost connection (PostgreSQL restarting) never stops the program; the worker takes the lock again", { skip }, async (t) => {
  cloudState.replaced = false; cloudState.failOn = null;
  await shop.query("UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1");
  const holder = async () => (await shop.query(`SELECT pid FROM pg_catalog.pg_locks WHERE locktype = 'advisory' AND classid = 1 AND objid = 1
      AND objsubid = 2 AND granted AND database = (SELECT oid FROM pg_catalog.pg_database WHERE datname = current_database())`)).rows[0]?.pid as number | undefined;
  const until = async (ok: () => Promise<boolean>) => { for (let i = 0; i < 100 && !(await ok()); i++) await new Promise((r) => setTimeout(r, 50)); };
  const said: string[] = [];
  const sync = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, log: (m) => said.push(m),
    sleepMs: 100, reportMs: 0, relockMs: 100 });
  t.after(() => sync.stop());   // also when a check fails: a worker left running holds the lock against the next tests
  await until(async () => (await holder()) !== undefined);
  const first = await holder();
  assert.ok(first, "the worker holds the business's sync lock");
  // a second worker on this PC finds it taken: it waits without sending anything, and says so once
  const said2: string[] = [];
  const second = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, log: (m) => said2.push(m), sleepMs: 100, relockMs: 50 });
  t.after(() => second.stop());
  await until(async () => said2.length > 0);
  await new Promise((r) => setTimeout(r, 300));
  assert.equal(await holder(), first, "the first worker keeps it");
  await second.stop();
  assert.deepEqual(said2, ["the sync lock is still held by another connection; waiting for it"]);
  // the lock's connection is cut, as a PostgreSQL restart cuts it: before the fix, pg's 'error' event stopped the whole program
  await shop.query("SELECT pg_catalog.pg_terminate_backend($1)", [first]);
  await until(async () => { const p = await holder(); return p !== undefined && p !== first; });
  const again = await holder();
  await sync.stop();
  assert.ok(again && again !== first, "the lock is held again, on a new connection");
  assert.ok(said.some((m) => m.startsWith("lost the database connection that holds the sync lock")), "and the PC says so in its own log");
  assert.equal(await holder(), undefined, "stopping lets the lock go");
});

// before, a worker that found the lock taken ended for good. Example: the lock's old connection was still closing when the worker asked
// again, so it met its own old lock: no bill reached the cloud until the program was restarted, and nobody was told
test("the sync lock: still held by a connection that is closing, it is waited for; held for long, the developer is told", { skip }, async () => {
  const old = new pg.Client({ connectionString: shopUrl });   // the connection that has not let go yet
  await old.connect();
  await old.query("SELECT pg_catalog.pg_advisory_lock(1, 1)");
  const told: string[] = [], said: string[] = [];
  reportTo(async (what, e) => { told.push(`${what}: ${e.message}`); return true; });
  const sync = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, log: (m) => said.push(m),
    sleepMs: 100, reportMs: 0, relockMs: 50, lockHeldMs: 300 });
  const until = async (ok: () => boolean | Promise<boolean>) => { for (let i = 0; i < 100 && !(await ok()); i++) await new Promise((r) => setTimeout(r, 50)); };
  try {
    await until(() => said.length > 0);
    assert.deepEqual(told, [], "a moment is no fault");
    await until(() => told.length > 0);
    assert.deepEqual(told, ["the sync lock: another connection has held it for too long, so nothing is sent to the cloud"]);
    const oldPid = (await old.query("SELECT pg_catalog.pg_backend_pid() AS pid")).rows[0].pid;
    await old.end();
    const holder = async () => (await shop.query(`SELECT pid FROM pg_catalog.pg_locks WHERE locktype = 'advisory' AND classid = 1 AND objid = 1
        AND objsubid = 2 AND granted AND database = (SELECT oid FROM pg_catalog.pg_database WHERE datname = current_database())`)).rows[0]?.pid as number | undefined;
    await until(async () => { const p = await holder(); return p !== undefined && p !== oldPid; });
    assert.ok(await holder(), "let go: the worker takes it and sends again, without a restart");
  } finally { await old.end().catch(() => undefined); await sync.stop(); reportTo(null); }
});

test("the sync lock: a database that does not answer yet is waited for, never given up", { skip }, async () => {
  const told: string[] = [];
  let tries = 0;
  reportTo(async (what, e) => { told.push(`${what}: ${e.message}`); return true; });
  const sync = startSync({ db, get dbUrl() { tries++; return swap(DEV_URL!, "fasolya_no_such_database"); }, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined,
    log: () => undefined, relockMs: 50 });
  for (let i = 0; i < 100 && tries < 3; i++) await new Promise((r) => setTimeout(r, 50));
  await sync.stop(); reportTo(null);
  assert.ok(tries >= 3, "it keeps trying");
  assert.deepEqual(told, ['the sync lock: database "fasolya_no_such_database" does not exist'], "and the developer is told why, once an hour");
});

test("printing: a waiter's send prints one ticket on a pretend network printer, then the lines are marked printed; asked for, the bill prints on it too", { skip }, async () => {
  // the business's time zone, from the copy on this PC (zone.ts): no cloud needed
  const zone = createBusinessZone({ adminUrl: shopAdmin, cloud: null });
  assert.equal(await zone(), (await shop.query("SELECT timezone AS t FROM public.business")).rows[0].t);
  cloudState.replaced = false;
  await shop.query("UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false WHERE id_business = 1");
  // a pretend ESC/POS printer on this computer: it keeps every ticket it is sent
  const tickets: Buffer[] = [];
  const printer = createTcp((sock) => { const parts: Buffer[] = []; sock.on("data", (d) => parts.push(d)); sock.on("end", () => { if (parts.length) tickets.push(Buffer.concat(parts)); sock.end(); }); });
  await new Promise<void>((r) => printer.listen(0, "127.0.0.1", r));
  const port = (printer.address() as { port: number }).port, HW = "net:00:11:62:aa:bb:01";
  const printers = createPrinters({ usb: () => [], model: async () => null, addresses: () => [{ host: "127.0.0.1", port }], numberAt: async () => HW.slice(4) });
  // the seeded Burger (sql_test/01_two_businesses.sql), which has its price. Why not the first product: the dev database also
  // holds products made by other work, some with no price yet, and send_order refuses those (PRICE_MISSING)
  const product = (await shop.query("SELECT id, id_menu FROM public.product WHERE id_business = 1 AND id = 1001")).rows[0];
  await shop.query("SET app.origin = 'local'");
  await shop.query("WITH p AS (INSERT INTO public.printer (id_business, hardware_id, name, paper_mm, prints_bills) VALUES (1, $2, 'Kitchen', 58, true) RETURNING id) INSERT INTO public.menu_printer (id_business, id_menu, id_printer) SELECT 1, $1, id FROM p", [product.id_menu, HW]);
  await shop.query("UPDATE public.reservation_order SET is_printed = true WHERE id_business = 1 AND NOT is_printed");   // only this test's lines
  const claims = { sub: randomUUID(), role: "authenticated", id_business: 1, id_staff: 1000, iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600 };
  const bill = await db.asLogin("authenticated", claims, async (q) => (await q("SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway') AS r")).rows[0].r.id_reservation);
  await db.asLogin("authenticated", claims, async (q) => q("SELECT public.send_order(gen_random_uuid(), $1, $2::jsonb)",
    [bill, JSON.stringify([{ id_product: product.id, quantity: 1, note: "بدون بصل" }])]));
  const asPc = <T>(sql: string, params: unknown[]) => db.asLogin("fasolya_local_server", {}, async (q) => (await q(sql, params)).rows[0]?.r as T);
  const p = startPrinting({ send: printers.send, zone, type: () => "restaurant", sleepMs: 50, log: () => undefined, source: {
    jobs: () => asPc("SELECT public.list_print_jobs($1) AS r", [1]), mark: (ids) => asPc("SELECT public.mark_lines_printed($1, $2::bigint[]) AS r", [1, ids]),
    bills: () => asPc("SELECT public.list_bill_prints($1) AS r", [1]),
    markBill: (id, since) => asPc("SELECT public.mark_bill_printed($1, $2, $3::timestamptz) AS r", [1, id, since]) } });
  const unprinted = async () => Number((await shop.query("SELECT count(*) AS n FROM public.reservation_order WHERE id_business = 1 AND id_reservation = $1 AND NOT is_printed AND parent_order_id IS NULL", [bill])).rows[0].n);
  for (let i = 0; i < 100 && (await unprinted()) > 0; i++) await new Promise((r) => setTimeout(r, 50));
  for (let i = 0; i < 100 && tickets.length < 1; i++) await new Promise((r) => setTimeout(r, 50));
  // BILL PRINT RULE: the table asks for the bill; the same printer prints bills, so the bill comes out on it, and no longer waits
  await db.asLogin("authenticated", claims, async (q) => q("SELECT public.set_bill_request($1, true)", [bill]));
  const waits = async () => (await shop.query("SELECT bill_print_at IS NOT NULL AS w FROM public.reservation WHERE id_business = 1 AND id = $1", [bill])).rows[0].w;
  assert.equal(await waits(), true, "asked for: the bill waits for the bills printer");
  p.wake();
  for (let i = 0; i < 100 && (await waits()); i++) await new Promise((r) => setTimeout(r, 50));
  for (let i = 0; i < 100 && tickets.length < 2; i++) await new Promise((r) => setTimeout(r, 50));
  await p.stop();
  await new Promise<void>((r) => printer.close(() => r()));
  assert.equal(await unprinted(), 0, "the lines are marked printed");
  assert.equal(await waits(), false, "the bill printed: it no longer waits");
  assert.equal(tickets.length, 2, "one ticket for the kitchen, then the bill");
  assert.deepEqual([...tickets[0].subarray(0, 9)], [0x10, 0x04, 0x01, 0x1b, 0x40, 0x1d, 0x76, 0x30, 0x00], "asked whether it is ready, then an ESC/POS picture ticket");
  assert.equal(tickets[0].readUInt16LE(9), 48, "as wide as this printer's own 58 mm paper");
  await db.asLogin("authenticated", claims, async (q) => q("SELECT public.set_bill_request($1, false)", [bill]));
  await shop.query("DELETE FROM public.menu_printer WHERE id_business = 1");
  await shop.query("DELETE FROM public.printer WHERE id_business = 1");
});

test("every hour: the recount, October's figures, old tickets, the old queue and a deleted customer's address; an outage stops only what needs the cloud", { skip }, async () => {
  cloudState.replaced = false;
  await shop.query("UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false WHERE id_business = 1");
  const one = async (sql: string, params: unknown[] = []) => (await shop.query(sql, params)).rows[0];
  const owner = Number((await one("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).id);
  const claims = { sub: randomUUID(), role: "authenticated", id_business: 1, id_staff: 1000, iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600 };
  const staff = (sql: string, params: unknown[]) => db.asLogin("authenticated", claims, async (q) => (await q(sql, params)).rows[0]);
  const SARA = randomUUID();
  // Sara's delivery, as a real day runs: her app order approved, cooked, sent, delivered, paid and closed. `pending` is its id on the cloud
  const deliver = async (pending: number, close: boolean) => {
    const price = Number((await one("SELECT price FROM public.product_price WHERE id_business = 1 AND id_product = 1001 ORDER BY id DESC LIMIT 1")).price);
    const bill = (await db.asLogin("fasolya_local_server", {}, async (q) => (await q("SELECT public.approve_online_order(1, $1, $2::jsonb, 'delivery', $3, NULL, '07701234567', 'Ainkawa 12', NULL) AS r",
      [owner, JSON.stringify([{ id_pending: pending, id_product: 1001, quantity: 1, note: null, price_shown: price }]), SARA])).rows[0])).r.id_reservation as number;
    const order = Number((await one("SELECT id FROM public.customer_order_tracking WHERE id_business = 1 AND id_reservation = $1", [bill])).id);
    for (const s of ["done", "shipping", "delivered"]) await staff("SELECT public.set_order_status($1, $2::public.order_step)", [order, s]);
    if (close) await staff("SELECT public.close_bill(gen_random_uuid(), $1, 'payment', $2, 1000, 'cash')", [bill, price]);
    return bill;
  };
  await shop.query("INSERT INTO public.access_permission (id_business, id_staff, id_access_list) SELECT 1, 1000, id FROM public.access_list WHERE code = 'online_orders' ON CONFLICT DO NOTHING");
  const paid = await deliver(990001, true), unpaid = await deliver(990002, false);
  const address = async (bill: number) => (await one("SELECT delivery_phone || ', ' || delivery_address AS a FROM public.customer_order_tracking WHERE id_business = 1 AND id_reservation = $1", [bill])).a;
  const printed = async (bill: number) => (await one("SELECT is_printed AS p FROM public.reservation_order WHERE id_business = 1 AND id_reservation = $1", [bill])).p;
  assert.equal(await printed(paid), false, "its ticket never printed (no printer then)");
  // only time is moved by hand: Riva opened two months ago, the paid bill closed two days ago, a change was sent 31 days ago; and a wrong stock number
  await shop.query("SET session_replication_role = replica");
  await shop.query("UPDATE public.business SET created_at = created_at - interval '2 months' WHERE id = 1");
  await shop.query("UPDATE public.reservation SET discharged_at = discharged_at - interval '2 days' WHERE id_business = 1 AND id = $1", [paid]);
  await shop.query("UPDATE public.product SET item_left = 999 WHERE id_business = 1 AND id = 1000");
  const old = Number((await one("SELECT min(id) AS id FROM public.sync_queue WHERE id_business = 1 AND status = 'completed'")).id);
  await shop.query("UPDATE public.sync_queue SET completed_at = now() - interval '31 days' WHERE id = $1", [old]);
  await shop.query("SET session_replication_role = origin");
  const stock = () => one("SELECT item_left::int AS n FROM public.product WHERE id_business = 1 AND id = 1000");
  const right = (await one("SELECT sum(item_left)::int AS n FROM public.product_finish WHERE id_business = 1 AND id_product = 1000")).n;
  const months = async () => Number((await one("SELECT count(DISTINCT period_month) AS n FROM public.monthly_business_summary_snapshot WHERE id_business = 1")).n);
  assert.equal(await months(), 0);
  const until = async (ok: () => boolean | Promise<boolean>) => { for (let i = 0; i < 200 && !(await ok()); i++) await new Promise((r) => setTimeout(r, 25)); };

  // clock not verified yet (e.g. PC booted fast before NTP): recount, monthly snapshots and sync cleanup wait,
  // while deleted customers still attempts the cloud call; once verified (wake), everything catches up right away
  cloudState.deleted = [SARA];
  let online = false, clockOk = false;
  const said: string[] = [];
  const cloud: Cloud = { ...fakeCloud, rpc: <T>(name: string, body: Record<string, unknown>) => online ? fakeCloud.rpc<T>(name, body) : Promise.reject<T>(new CloudError("CLOUD_UNREACHABLE", 502)) };
  const hourly = startHourly({ adminUrl: shopAdmin, db, cloud, idBusiness: 1, clockTrusted: () => clockOk, log: (m) => said.push(m), everyMs: 100 });
  try {
    await until(() => said.some((m) => /deleted customers waits: CLOUD_UNREACHABLE/.test(m)));
    assert.equal((await stock()).n, 999, "wrong stock untouched while clock is unverified");
    assert.equal(await months(), 0, "no monthly snapshot frozen while clock is unverified");
    assert.equal(await printed(paid), false, "closed bill ticket untouched while clock is unverified");
    assert.equal((await one("SELECT count(*)::int AS n FROM public.sync_queue WHERE id = $1", [old])).n, 1, "old sync_queue row untouched while clock is unverified");
    clockOk = true;
    hourly.wake();
    await until(async () => (await months()) === 2 && (await one("SELECT count(*)::int AS n FROM public.sync_queue WHERE id = $1", [old])).n === 0);
    assert.equal((await stock()).n, right, "the wrong stock number is right again");
    assert.equal(await months(), 2, "both finished months have their figures");
    assert.equal(await printed(paid), true, "the closed bill's old ticket never prints");
    assert.equal(await printed(unpaid), false, "an open bill's ticket still does");
    assert.equal((await one("SELECT count(*)::int AS n FROM public.sync_queue WHERE id = $1", [old])).n, 0, "the change sent a month ago is gone");
    assert.equal(await address(paid), "07701234567, Ainkawa 12", "nothing erased without the cloud's answer");
    online = true;   // the next hour
    await until(async () => (await address(paid)) === "[erased], [erased]");
    assert.equal(await address(paid), "[erased], [erased]", "the deleted customer's phone and address are gone");
    assert.equal(await address(unpaid), "07701234567, Ainkawa 12", "an unpaid delivery keeps them until it is paid");
    assert.ok(Number((await one("SELECT count(*) AS n FROM public.sync_queue WHERE table_name = 'customer_order_tracking' AND status = 'pending' AND payload ->> 'delivery_phone' = '[erased]'")).n) > 0,
      "and the cloud's copy gets it through the normal sync");
  } finally { await hourly.stop(); }
  cloudState.deleted = [];

  // stopped in the middle of the recount: at once, and nothing is told as a failure
  await shop.query("UPDATE public.daily_job_run SET last_day = last_day - 1 WHERE id_business = 1");
  const holder = new pg.Client({ connectionString: shopAdmin }); await holder.connect();
  await holder.query("SELECT pg_catalog.pg_advisory_lock(1)");   // another action holds the business's lock, so the recount waits
  const errors = async () => Number((await one("SELECT count(*) AS n FROM public.system_error_log WHERE error_code = 'PROGRAM_ERROR'")).n);
  const before = await errors();
  const busy = startHourly({ adminUrl: shopAdmin, db, cloud: fakeCloud, idBusiness: 1, log: () => undefined });
  const waits = async () => Number((await one("SELECT count(*) AS n FROM pg_catalog.pg_stat_activity WHERE query LIKE 'CALL public.run_daily_jobs%' AND wait_event_type = 'Lock'")).n) > 0;
  await until(waits);
  assert.equal(await waits(), true, "the recount is under way");
  const t0 = Date.now();
  await busy.stop();
  assert.ok(Date.now() - t0 < 1_000, "a restart or a move never waits for it");
  await holder.end();
  assert.equal(await errors(), before);
});

// before, a round that failed at its first question never came to the check for old changes
test("the cloud refuses the PC's first question at every round: changes 40 minutes old still reach the developer's log", { skip }, async () => {
  cloudState.replaced = false;
  await shop.query("UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false WHERE id_business = 1");
  await shop.query("UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE id_business = 1 AND status <> 'completed'");   // the tests before
  await open();
  const id = Number((await shop.query("SELECT min(id) AS m FROM public.sync_queue WHERE id_business = 1 AND status <> 'completed'")).rows[0].m);
  await shop.query("UPDATE public.sync_queue SET created_at = now() - interval '40 minutes', updated_at = now() - interval '40 minutes' WHERE id = $1", [id]);
  const told: string[] = [];
  reportTo(async (what, e) => { told.push(`${what}: ${e.message}`); return true; });
  const broken = { ...fakeCloud, rpc: async () => { throw new CloudError("UNKNOWN", 400, "get_sync_position is broken"); } } as unknown as Cloud;
  const sync = startSync({ db, dbUrl: shopUrl, cloud: broken, idBusiness: 1, onReplaced: () => undefined, log: () => undefined, sleepMs: 50 });
  const stuck = async () => Number((await shop.query("SELECT count(*) AS n FROM public.system_error_log WHERE error_code = 'SYNC_STUCK_ROWS' AND record_id = $1", [id])).rows[0].n);
  for (let i = 0; i < 60 && !(await stuck()); i++) await new Promise((r) => setTimeout(r, 50));
  await sync.stop(); reportTo(null);
  assert.equal(await stuck(), 1, "once");
  assert.deepEqual(told, ["the sync: get_sync_position is broken"], "and the refusal itself, once an hour");
});

test("the owner's new password set on the cloud: on the owner's row here, once, then the cloud forgets it", { skip }, async () => {
  cloudState.replaced = false;
  await shop.query("UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false, pos_reset_at = NULL WHERE id_business = 1");
  await shop.query(`UPDATE public.staff SET username = coalesce(username, 'riva_owner'), password_hash = coalesce(password_hash, extensions.crypt('Old#Pass2026', extensions.gen_salt('bf', 4)))
    WHERE id_business = 1 AND is_admin`);
  const hash = (await shop.query("SELECT extensions.crypt('New#Pass2026', extensions.gen_salt('bf', 4)) AS h")).rows[0].h as string;
  cloudState.posReset = { hash, requested_at: new Date().toISOString() };
  const asked = cloudState.posReset.requested_at;
  const sync = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, log: () => undefined, sleepMs: 100, reportMs: 0 });
  for (let i = 0; i < 100 && cloudState.posReset; i++) await new Promise((r) => setTimeout(r, 50));
  await sync.stop();
  assert.equal(cloudState.posReset, null, "the cloud was told");
  assert.deepEqual(cloudState.confirmed, [asked], "once");
  const owner = (await shop.query("SELECT password_hash = extensions.crypt('New#Pass2026', password_hash) AS ok, id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0];
  assert.equal(owner.ok, true, "the owner logs in on this PC with the new password");
  assert.equal((await shop.query("SELECT count(*) AS n FROM public.staff WHERE id_business = 1 AND NOT is_admin AND password_hash = $1", [hash])).rows[0].n, "0",
    "nobody else got it");
  assert.equal((await shop.query("SELECT count(*) AS n FROM public.log WHERE id_business = 1 AND record_id = $1 AND details ->> 'from' = 'cloud'", [owner.id])).rows[0].n, "1",
    "one Log row, which syncs back");
});

test("a PC switched on again after a newer one was approved: told so at its login's renewal, its own database refuses every save", { skip }, async () => {
  await shop.query("UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false WHERE id_business = 1");
  // the database is not up yet at the first look: the next look closes it
  let away = true;
  const waking: Database = { ...db, asLogin: (role, claims, run) => (away ? Promise.reject(new Error("the database is starting")) : db.asLogin(role, claims, run)) };
  // its first talk to the cloud after two days off is the renewal of its logins
  const start = async () => startLifecycle({ send: async () => undefined, db: waking, dbUrl: shopUrl, adminUrl: shopAdmin, migrationsDir: "", cloud: fakeCloud, syncCloud: fakeCloud, zone: async () => "Asia/Baghdad",
    pairing: await createPairing({ own: ownDatabase(shopAdmin), key: KEY, cloudUrl: "http://cloud", cloudKey: "k", fetch: async () => Response.json({ code: "SERVER_NOT_ACTIVE" }, { status: 403 }) }),
    onReady: () => undefined, log: () => undefined });
  const refused = (e: { detail?: string }) => (e.detail ?? "").includes("SERVER_REPLACED");
  const life = await start();
  try {
    for (let i = 0; i < 100 && life.status().stage !== "replaced"; i++) await new Promise((r) => setTimeout(r, 50));
    assert.equal(life.status().stage, "replaced");
    away = false;
    await life.check();
    await assert.rejects(open(), refused, "an order is refused, never kept where the cloud will not get it");
    const claims = { sub: randomUUID(), role: "authenticated", id_business: 1, id_staff: 1000, iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600 };
    const list = await db.asLogin("authenticated", claims, async (q) => (await q("SELECT public.list_unsent_changes() AS r")).rows[0].r);
    assert.ok(Array.isArray(list.cards), "staff still read what never reached the cloud");
  } finally { await life.stop(); }
  // the power went before its database was told: its next start asks the cloud again and closes it
  await shop.query("UPDATE public.business_sync SET is_replaced = false WHERE id_business = 1");
  const again = await start();
  try {
    for (let i = 0; i < 100 && again.status().stage !== "replaced"; i++) await new Promise((r) => setTimeout(r, 50));
    await again.check();
    await assert.rejects(open(), refused, "also after a restart");
  } finally { await again.stop(); }
});

test("moving back to the cloud: sent, locked, then the cloud takes over; no table is counted, nothing is sent twice", { skip }, async () => {
  cloudState.replaced = false; cloudState.failOn = null;
  await shop.query("UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false, consecutive_failed_lockdowns = 0 WHERE id_business = 1");
  await shop.query("DELETE FROM public.system_error_log WHERE error_code = 'SYNC_CHECKSUM_MISMATCH'");
  const claims = { sub: randomUUID(), role: "authenticated", id_business: 1, id_staff: 1000, iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600 };
  const open = () => db.asLogin("authenticated", claims, async (q) => (await q("SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway') AS r")).rows[0].r);
  await open();   // a change waiting when the owner asks
  // a move refused before 2026-12-19, when the copies were still counted (sync_barrier_end refusing, as that PC did): it stays
  // refused for its own request, so this PC never locks for it again
  Object.assign(cloudState, { switchTo: "cloud", switchAt: new Date().toISOString() });
  assert.equal((await shop.query("SELECT public.sync_barrier_lock(1, $1::timestamptz) ->> 'state' AS s", [cloudState.switchAt])).rows[0].s, "locked");
  await shop.query("SELECT public.sync_barrier_end(1, false, ARRAY['reservation'], $1::timestamptz)", [cloudState.switchAt]);
  reports.length = 0; sent.length = 0;
  const said: string[] = [];
  let moved = false, ordersWaiting = false, asked = 0;
  const sync = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, onMoved: () => { moved = true; },
    appOrdersWaiting: async () => { asked++; return ordersWaiting; },
    // barrierMs a minute: a round that sent changes goes on at once, so the whole move never waits it (the audit's 13; before,
    // every batch while locked waited the full pause and this test ran out of time)
    log: (m) => said.push(m), sleepMs: 100, reportMs: 0, barrierMs: 60_000 });
  const until = async (ok: () => boolean | Promise<boolean>) => { for (let i = 0; i < 400 && !(await ok()); i++) await new Promise((r) => setTimeout(r, 50)); };
  await until(() => sync.move()?.stage === "refused");
  assert.equal(sync.move()?.stage, "refused", "the earlier refusal of this request");
  assert.equal((await shop.query("SELECT is_lockdown_mode AS l FROM public.business_sync WHERE id_business = 1")).rows[0].l, false, "not locked for it");
  assert.ok(await open(), "the restaurant keeps taking orders");
  // the owner asks again. An app order the cloud approved is still on its way to a bill here (orders.ts): never locked
  // meanwhile, so the bill can still take it; then moved
  ordersWaiting = true; asked = 0;
  Object.assign(cloudState, { switchAt: new Date(Date.now() + 1000).toISOString() });
  sync.wake();
  await until(() => asked >= 3);
  assert.equal((await shop.query("SELECT is_lockdown_mode AS l FROM public.business_sync WHERE id_business = 1")).rows[0].l, false,
    "not locked while an approved app order is not on a bill yet");
  assert.equal(moved, false);
  // a customer's online payment still on its way to a bill (on ZainCash's page, or paid and not taken here yet): not locked
  // either, so its bill can still take it (ONLINE PAYMENT GATEWAY RULE point 11, 0307)
  // (set while the app order still holds it, and two rounds later freed: each round reads the cloud's count first)
  cloudState.paymentsWaiting = 1; asked = 0;
  await until(() => asked >= 2);
  ordersWaiting = false; asked = 0;
  sync.wake();
  await until(() => asked >= 3);
  assert.equal((await shop.query("SELECT is_lockdown_mode AS l FROM public.business_sync WHERE id_business = 1")).rows[0].l, false,
    "not locked while a customer's online payment is on its way to a bill");
  assert.equal(moved, false);
  cloudState.paymentsWaiting = 0;
  sync.wake();
  await until(() => moved);
  await sync.stop();
  assert.equal(moved, true, "moved");
  assert.equal(sync.move()?.stage, "moved");
  assert.deepEqual(cloudState.steps.slice(-1), ["finish_to_cloud"], "the cloud took over first");
  const ids = sent.flat().map((r) => r.queue_id);
  assert.ok(ids.length > 0 && new Set(ids).size === ids.length, "every change sent once, none sent again for a repair");
  assert.ok(reports.some((r) => r.p_to_copy !== null && r.p_copied !== null), "the owner's card was told how far the move was");
  assert.ok(said.some((m) => m.startsWith("moved to the cloud")));
  const local = (await shop.query("SELECT b.sync_type, s.is_lockdown_mode, s.switch_requested_to FROM public.business b JOIN public.business_sync s ON s.id_business = b.id WHERE b.id = 1")).rows[0];
  assert.deepEqual(local, { sync_type: "cloud", is_lockdown_mode: true, switch_requested_to: null }, "this PC is locked for good");
  assert.equal((await shop.query("SELECT count(*) AS n FROM public.sync_queue WHERE id_business = 1 AND status <> 'completed'")).rows[0].n, "0",
    "nothing left behind");
  await assert.rejects(open(), (e: { detail?: string }) => (e.detail ?? "").includes("SYNC_LOCKDOWN"), "no more orders here");
  // a restart after the cloud took over but before this PC's own step: it finishes by itself
  await shop.query("UPDATE public.business SET sync_type = 'hybrid' WHERE id = 1");
  let movedAgain = false;
  const again = startSync({ db, dbUrl: shopUrl, cloud: fakeCloud, idBusiness: 1, onReplaced: () => undefined, onMoved: () => { movedAgain = true; },
    log: () => undefined, sleepMs: 100, reportMs: 0, barrierMs: 20 });
  await until(() => movedAgain);
  await again.stop();
  assert.equal((await shop.query("SELECT sync_type FROM public.business WHERE id = 1")).rows[0].sync_type, "cloud", "the PC's own step done after a restart");
});

test("the internet drops in the middle of the move: orders go on after 5 minutes; once everything was sent it stays locked and finishes", { skip }, async (t) => {
  const ready = async () => {
    await shop.query("UPDATE public.business SET sync_type = 'hybrid' WHERE id = 1");
    await shop.query(`UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false, consecutive_failed_lockdowns = 0,
      last_lockdown_failure_at = NULL, last_lockdown_failure_pending = NULL WHERE id_business = 1`);
    Object.assign(cloudState, { replaced: false, failOn: null, syncType: "hybrid", switchTo: "cloud", switchAt: new Date().toISOString() });
  };
  const claims = { sub: randomUUID(), role: "authenticated", id_business: 1, id_staff: 1000, iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600 };
  const open = () => db.asLogin("authenticated", claims, async (q) => (await q("SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway') AS r")).rows[0].r);
  const locked = async () => (await shop.query("SELECT is_lockdown_mode AS l FROM public.business_sync WHERE id_business = 1")).rows[0].l as boolean;
  const sixMinutes = () => shop.query("UPDATE public.business_sync SET lockdown_last_progress_at = now() - interval '6 minutes' WHERE id_business = 1");
  const until = async (ok: () => boolean | Promise<boolean>) => { for (let i = 0; i < 400 && !(await ok()); i++) await new Promise((r) => setTimeout(r, 50)); };
  // the internet, and the one call it drops at: a batch (changes left), or the last step's answer (the cloud already took over)
  let online = true, dropAt = "", offlineAsked = 0;
  const lost = () => new CloudError("CLOUD_UNREACHABLE", 0, "the internet dropped");
  const cloud: Cloud = { ...fakeCloud, async rpc<T>(name: string, body: Record<string, unknown>): Promise<T> {
    if (!online) { if (name === "get_sync_position") offlineAsked++; throw lost(); }
    if (name === dropAt) { online = false; if (name === "switch_step") await fakeCloud.rpc(name, body); throw lost(); }
    return fakeCloud.rpc<T>(name, body);
  } };
  const start = (onMoved: () => void, log: (m: string) => void) => startSync({ db, dbUrl: shopUrl, cloud, idBusiness: 1, onReplaced: () => undefined, onMoved, log,
    sleepMs: 50, reportMs: 3_600_000, barrierMs: 20 });

  // 1. changes still wait when it drops: the business is locked, then works again although the cloud stays unreachable
  await ready();
  await open();
  assert.equal((await shop.query("SELECT public.sync_barrier_lock(1, now()) ->> 'state' AS s")).rows[0].s, "locked");
  dropAt = "apply_sync_batch";
  let moved = false;
  const said: string[] = [];
  let sync = start(() => { moved = true; }, (m) => said.push(m));
  t.after(() => sync.stop());   // a failed check must not leave the worker running
  await until(() => offlineAsked > 2);
  assert.equal(await locked(), true, "under 5 minutes: still locked");
  await sixMinutes();
  await until(async () => !(await locked()));
  assert.equal(await locked(), false, "5 minutes without progress and without internet: unlocked");
  assert.ok(said.some((m) => m.includes("no progress for 5 minutes")));
  assert.ok(await open(), "the restaurant takes orders again");
  assert.equal(moved, false);
  // the internet is back: the move is tried again by itself and finishes
  Object.assign(cloudState, { switchAt: new Date().toISOString() });
  dropAt = ""; online = true;
  await until(() => moved);
  await sync.stop();
  assert.equal(moved, true, "tried again when the internet is back");

  // 2. everything was sent and the cloud took over, but its answer never came: unlocking would save orders in two places
  await ready();
  dropAt = "switch_step"; offlineAsked = 0; moved = false;
  sync = start(() => { moved = true; }, () => undefined);
  await until(() => offlineAsked > 2);
  assert.equal(cloudState.syncType, "cloud", "the cloud took over");
  await sixMinutes();
  offlineAsked = 0;
  await until(() => offlineAsked > 4);
  assert.equal(await locked(), true, "nothing waits: stays locked, however long the internet is gone");
  await assert.rejects(open(), (e: { detail?: string }) => (e.detail ?? "").includes("SYNC_LOCKDOWN"));
  online = true; dropAt = "";
  await until(() => moved);
  await sync.stop();
  assert.equal(moved, true, "the internet is back: finished");
  assert.deepEqual((await shop.query("SELECT b.sync_type, s.is_lockdown_mode FROM public.business b JOIN public.business_sync s ON s.id_business = b.id WHERE b.id = 1")).rows[0],
    { sync_type: "cloud", is_lockdown_mode: true }, "locked for good, also after more than 5 minutes");

  // 3. nobody asks for the move any more while it is locked: unlocked too
  await ready();
  assert.equal((await shop.query("SELECT public.sync_barrier_lock(1, now()) ->> 'state' AS s")).rows[0].s, "locked");
  Object.assign(cloudState, { switchTo: null, switchAt: null });
  online = true;
  sync = start(() => undefined, () => undefined);
  // the bill just opened is sent first, which counts as progress, so the 5 minutes are over again at each look
  await until(async () => { await sixMinutes(); return !(await locked()); });
  await sync.stop();
  assert.equal(await locked(), false);

  // 4. a customer's online payment confirmed paid after the lock (the cloud counts it again: paid, not on its bill here yet):
  // the lock's own 5 minutes still run, so the bill can take it; then the move goes on. Before, the wait for it came first and
  // the restaurant stayed locked for good
  await ready();
  assert.equal((await shop.query("SELECT public.sync_barrier_lock(1, now()) ->> 'state' AS s")).rows[0].s, "locked");
  cloudState.paymentsWaiting = 1; moved = false;
  let looked = 0;
  const counting: Cloud = { ...fakeCloud, async rpc<T>(name: string, body: Record<string, unknown>): Promise<T> {
    if (name === "get_sync_position") looked++;
    return fakeCloud.rpc<T>(name, body);
  } };
  sync = startSync({ db, dbUrl: shopUrl, cloud: counting, idBusiness: 1, onReplaced: () => undefined, onMoved: () => { moved = true; },
    log: () => undefined, sleepMs: 50, reportMs: 3_600_000, barrierMs: 20 });
  await until(() => looked > 4);
  assert.equal(await locked(), true, "under 5 minutes: still locked");
  assert.equal(moved, false, "never moved while the payment waits");
  await until(async () => { await sixMinutes(); return !(await locked()); });
  assert.equal(await locked(), false, "5 minutes: unlocked although the payment still waits");
  assert.ok(await open(), "the restaurant takes orders again, and the bill can take the payment");
  cloudState.paymentsWaiting = 0;
  await until(() => moved);
  await sync.stop();
  assert.equal(moved, true, "the payment on its bill: the move goes on");

  // 5. the move times out with a change still waiting: the next try's bar counts only its own changes. Before, it kept the
  // old try's total. Example: 90 waited, 80 went, then 5 minutes with no progress; the retry with 20 showed "70 of 90 sent"
  await ready();
  await open(); await open();
  const waiting = (await shop.query("SELECT id FROM public.sync_queue WHERE id_business = 1 AND status <> 'completed' ORDER BY id")).rows.map((r) => Number(r.id));
  assert.ok(waiting.length >= 2, "two bills: changes to send");
  assert.equal((await shop.query("SELECT public.sync_barrier_lock(1, now()) ->> 'state' AS s")).rows[0].s, "locked");
  cloudState.failOn = waiting[waiting.length - 1];   // the cloud refuses the last change: the others go, it waits
  moved = false;
  sync = start(() => { moved = true; }, () => undefined);
  await until(() => sync.move()?.sent === waiting.length - 1);
  assert.deepEqual(sync.move(), { stage: "locked", sent: waiting.length - 1, total: waiting.length }, "the first try: all but one sent");
  await until(async () => { await sixMinutes(); return !(await locked()); });
  await until(() => sync.move() !== null);   // the next try, while the refused change still waits
  assert.deepEqual(sync.move(), { stage: "moving", sent: 0, total: 1 }, "the next try: 0 of its own 1, not the old try's total");
  // the cloud takes the change at its retry (its wait cut short, as the 5 minutes above): nothing is left for the next test
  cloudState.failOn = null;
  await shop.query("UPDATE public.sync_queue SET next_attempt_at = now() WHERE id = $1", [waiting[waiting.length - 1]]);
  sync.wake();
  await until(() => moved);
  await sync.stop();
  assert.equal(moved, true, "then the move finishes");
  await shop.query("DELETE FROM public.system_error_log WHERE error_code = 'SYNC_BARRIER_TIMEOUT'");
});

test("after the move back to the cloud the kitchen still gets its tickets, from the cloud, also after a restart; the old copy is never used again", { skip }, async () => {
  Object.assign(cloudState, { replaced: false, failOn: null, syncType: "hybrid", switchTo: "cloud", switchAt: new Date(Date.now() + 2000).toISOString() });
  await shop.query("UPDATE public.business SET sync_type = 'hybrid' WHERE id = 1");
  await shop.query("UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false, consecutive_failed_lockdowns = 0 WHERE id_business = 1");
  const tickets: Buffer[] = [];
  const printer = createTcp((sock) => { const parts: Buffer[] = []; sock.on("data", (d) => parts.push(d)); sock.on("end", () => { if (parts.length) tickets.push(Buffer.concat(parts)); sock.end(); }); });
  await new Promise<void>((r) => printer.listen(0, "127.0.0.1", r));
  const port = (printer.address() as { port: number }).port, HW = "net:00:11:62:aa:bb:01";
  const printers = createPrinters({ usb: () => [], model: async () => null, addresses: () => [{ host: "127.0.0.1", port }], numberAt: async () => HW.slice(4) });
  // the cloud's side: the kitchen's printer, and a waiter who sends one dish there
  const onCloud = openDatabase(DEV_URL!);
  // the seeded Burger, which has its price (as the printing test above: a product made by other work may have none)
  const product = (await source.query("SELECT id, id_menu FROM public.product WHERE id_business = 1 AND id = 1001")).rows[0];
  await source.query("UPDATE public.reservation_order SET is_printed = true WHERE id_business = 1 AND NOT is_printed");
  await source.query("WITH p AS (INSERT INTO public.printer (id_business, hardware_id, name) VALUES (1, $2, 'Kitchen') RETURNING id) INSERT INTO public.menu_printer (id_business, id_menu, id_printer) SELECT 1, $1, id FROM p", [product.id_menu, HW]);
  const claims = { sub: randomUUID(), role: "authenticated", id_business: 1, id_staff: 1000, iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 3600 };
  const order = () => onCloud.asLogin("authenticated", claims, async (q) => {
    const bill = (await q("SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway') AS r")).rows[0].r.id_reservation;
    await q("SELECT public.send_order(gen_random_uuid(), $1, $2::jsonb)", [bill, JSON.stringify([{ id_product: product.id, quantity: 1 }])]);
  }).then(() => ordered());
  const until = async (ok: () => boolean) => { for (let i = 0; i < 400 && !ok(); i++) await new Promise((r) => setTimeout(r, 50)); };
  let copies = 0, hybridWorkEnded = 0;
  const start = async () => {
    // the cloud's signing function: this PC is still the business's server
    const pairing = await createPairing({ own: ownDatabase(shopAdmin), key: KEY, cloudUrl: "http://cloud", cloudKey: "k", fetch: async () => Response.json({ server_token: "s", sync_token: "y",
      expires_at: Math.floor(Date.now() / 1000) + 86400, id_business: 1, slug: "riva", type: "restaurant", sync_type: cloudState.syncType, switch_requested_to: cloudState.switchTo }) });
    return { pairing, life: startLifecycle({ send: printers.send, db, dbUrl: shopUrl, adminUrl: shopAdmin, migrationsDir: "", pairing, cloud: fakeCloud, syncCloud: fakeCloud, zone: async () => "Asia/Baghdad",
      onReady: () => undefined, onMoved: () => { hybridWorkEnded++; }, log: () => undefined, download: async () => { copies++; return { rows: 0, logMaxId: 0 }; } }) };
  };
  let pc = await start();
  try {
    await until(() => pc.life.mode() === "cloud");
    assert.equal(pc.life.mode(), "cloud", "the PC carries on for the cloud, with nothing to tap");
    assert.equal(pc.pairing.stage(), "approved", "no new approval");
    assert.equal(pc.life.status().move?.stage, "moved", "a tablet open during the move is told");
    assert.equal(hybridWorkEnded, 1, "its own app-order work ended");
    await order();
    await until(() => tickets.length === 1);
    assert.equal(tickets.length, 1, "the kitchen's ticket came out");
    await pc.life.stop();
    pc = await start();
    assert.equal(pc.pairing.stage(), "approved", "a restart does not open the old copy");
    await order();
    await until(() => tickets.length === 2);
    assert.equal(tickets.length, 2, "and prints on");
    // the owner asks to switch to this PC again: the old copy misses every order since, so it is never gone on from; the
    // PC keeps printing until the owner starts it again
    await pc.life.stop();
    cloudState.switchTo = "hybrid";
    pc = await start();
    await until(() => pc.life.status().problem === "LOCAL_NOT_EMPTY");
    assert.equal(pc.life.status().problem, "LOCAL_NOT_EMPTY", "the setup page says the copy is old");
    assert.ok(pc.life.status().start_again, "and offers Start again on this PC");
    assert.equal(copies, 0, "nothing copied over the old copy");
    await order();
    await until(() => tickets.length === 3);
    assert.equal(tickets.length, 3, "still printing");
  } finally {
    await pc.life.stop();
    Object.assign(cloudState, { switchTo: null });
    await source.query("DELETE FROM public.menu_printer WHERE id_business = 1 AND id_printer = (SELECT id FROM public.printer WHERE id_business = 1 AND hardware_id = $1)", [HW]);
    await source.query("DELETE FROM public.printer WHERE id_business = 1 AND hardware_id = $1", [HW]);
    await onCloud.close();
    await new Promise<void>((r) => printer.close(() => r()));
  }
});

// the whole program (main.ts), started as the launcher starts it on an installed PC. Before: the emergency page got its copy of
// everything before the updates were added, so the owner was never told of a new version there and Update now had none
test("the emergency page has everything the normal address has: this PC's version too, and Update now is the owner's", { skip: skip || noShopNetwork }, async () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-main-")), key = "the key of a whole shop PC, long enough to be taken";
  const free = async () => { const s = createTcp(); await new Promise<void>((r) => s.listen(0, r)); const p = (s.address() as { port: number }).port; await new Promise((r) => s.close(r)); return p; };
  const normal = await free(), door = await free();
  writeFileSync(join(dir, "local-key"), key);
  writeFileSync(join(dir, "release-key.pub"), "only read when a release list arrives");
  // the copy of the tests above, at work for its business again, as this PC's own; its name is one nobody has, so it is never found
  const built = (await ownDatabase(shopAdmin).read()).built;
  const owner = Number((await shop.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id);
  await shop.query("BEGIN");
  await shop.query("SET LOCAL session_replication_role = replica");
  await shop.query("UPDATE public.business SET sync_type = 'hybrid', organization_slug = 'the-door-test' WHERE id = 1");
  await shop.query("UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false, id_local_server = $1 WHERE id_business = 1", [pcId(pcSecret(key, built))]);
  await shop.query("COMMIT");
  const said: string[] = [];
  const pc = spawn(process.execPath, [join(import.meta.dirname, "..", "main.ts")], { env: { PATH: process.env.PATH, FASOLYA_DB_URL: shopUrl, FASOLYA_ADMIN_DB_URL: shopAdmin,
    FASOLYA_DATA_DIR: dir, FASOLYA_INSTALL_DIR: dir, FASOLYA_VERSION: "1.0.0", FASOLYA_PLATFORM: "linux-x64", FASOLYA_PORT: String(normal), FASOLYA_EMERGENCY_PORT: String(door), FASOLYA_EMERGENCY_LOOK_MS: "200",
    FASOLYA_HTTPS_PORT: "0", FASOLYA_CLOUD_URL: "http://127.0.0.1:1", FASOLYA_CLOUD_KEY: "k" } });   // no internet
  for (const out of [pc.stdout, pc.stderr]) out.on("data", (d) => said.push(String(d)));
  const ended = new Promise((r) => pc.on("exit", r));
  try {
    const ask = async (port: number, path: string, staff: number, method = "GET") => {
      const login = await signJwt({ ...claimsFor(1, staff, Math.floor(Date.now() / 1000), randomUUID()), ...(port === door ? { door: "emergency" } : {}) }, key);
      const r = await fetch(`http://127.0.0.1:${port}/setup/v1/${path}`, { method, redirect: "manual", headers: { authorization: `Bearer ${login}` } });
      return { status: r.status, body: r.status === 302 ? null : await r.json() as { version?: string; code?: string } };
    };
    let open = false;
    for (let i = 0; i < 120 && !open && pc.exitCode === null; i++) {
      open = await ask(door, "updates", owner).then((a) => a.status === 200, () => false);
      if (!open) await new Promise((r) => setTimeout(r, 250));
    }
    assert.ok(open, `the emergency page opened: ${said.join("")}`);
    const there = await ask(door, "updates", owner);
    assert.equal(there.body?.version, "1.0.0", "the owner sees this PC's version on the emergency page");
    assert.deepEqual(there, await ask(normal, "updates", owner), "the same as at the normal address");
    assert.equal((await ask(door, "update-now", 1000, "POST")).body?.code, "OWNER_ONLY", "a waiter never updates it");
    assert.equal((await ask(door, "update-now", owner, "POST")).body?.code, "NO_UPDATE", "the owner's tap arrives; nothing is downloaded yet");
  } finally {
    pc.kill("SIGTERM");
    await ended;
    rmSync(dir, { recursive: true, force: true });
  }
});

// the address and QR code the setup page shows staff (owner, 2026-12-05), from the whole program's own status as the staff app reads
// it (its adapter): the https name while the name is not yet given up on, the PC's number on the Wi-Fi once the emergency door is
// open. Its name is one nobody has, so it is never found: an outage as the PC sees it. Before: the page showed only the emergency
// address, also on a normal day, and a new waiter who scanned it could not install the app.
test("the setup page's address follows the internet: the https name, then the PC's number once the emergency door opens", { skip: skip || noShopNetwork }, async () => {
  const key = "the key of a whole shop PC, long enough to be taken";
  const free = async () => { const s = createTcp(); await new Promise<void>((r) => s.listen(0, r)); const p = (s.address() as { port: number }).port; await new Promise((r) => s.close(r)); return p; };
  const built = (await ownDatabase(shopAdmin).read()).built;
  const owner = Number((await shop.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id);
  await shop.query("BEGIN");
  await shop.query("SET LOCAL session_replication_role = replica");
  await shop.query("UPDATE public.business SET sync_type = 'hybrid', organization_slug = 'the-door-test' WHERE id = 1");
  await shop.query("UPDATE public.business_sync SET is_replaced = false, is_lockdown_mode = false, id_local_server = $1 WHERE id_business = 1", [pcId(pcSecret(key, built))]);
  await shop.query("COMMIT");
  /** Starts the program as the launcher does, looking at its name every `lookMs`, and reads its status until `until` holds. */
  const run = async (lookMs: number, until: (a: ReturnType<typeof appAddress>) => boolean) => {
    const dir = mkdtempSync(join(tmpdir(), "fasolya-address-")), normal = await free(), door = await free();
    writeFileSync(join(dir, "local-key"), key);
    const said: string[] = [];
    const pc = spawn(process.execPath, [join(import.meta.dirname, "..", "main.ts")], { env: { PATH: process.env.PATH, FASOLYA_DB_URL: shopUrl, FASOLYA_ADMIN_DB_URL: shopAdmin,
      FASOLYA_DATA_DIR: dir, FASOLYA_PORT: String(normal), FASOLYA_EMERGENCY_PORT: String(door), FASOLYA_EMERGENCY_LOOK_MS: String(lookMs),
      FASOLYA_HTTPS_PORT: "0", FASOLYA_CLOUD_URL: "http://127.0.0.1:1", FASOLYA_CLOUD_KEY: "k" } });   // no internet
    for (const out of [pc.stdout, pc.stderr]) out.on("data", (d) => said.push(String(d)));
    const ended = new Promise((r) => pc.on("exit", r));
    try {
      const login = await signJwt(claimsFor(1, owner, Math.floor(Date.now() / 1000), randomUUID()), key);
      // the setup calls go to the address the page was opened on: here the PC's own, as a tablet on the Wi-Fi opens it
      const adapter = supabaseShopPc(createClient("http://127.0.0.1:1", "k"), `http://127.0.0.1:${normal}`, () => undefined,
        { base: `http://127.0.0.1:${normal}`, token: async () => login });
      let seen = null as Awaited<ReturnType<typeof adapter.setupStatus>> | null;
      for (let i = 0; i < 160 && pc.exitCode === null && !(seen?.emergency && until(appAddress(seen))); i++) {
        seen = await adapter.setupStatus().catch(() => null);
        if (!(seen?.emergency && until(appAddress(seen)))) await new Promise((r) => setTimeout(r, 250));
      }
      assert.ok(seen?.emergency, `the program answered with its emergency door: ${said.join("")}`);
      return seen;
    } finally {
      pc.kill("SIGTERM");
      await ended;
      rmSync(dir, { recursive: true, force: true });
    }
  };

  // one look a minute: the first failed look never opens the door, so this is a normal day for the page
  const normalDay = await run(60_000, (a) => a !== null);
  assert.equal(normalDay.slug, "the-door-test", "the slug is the business's, from this PC's own database");
  assert.equal(normalDay.emergency?.state, "closed");
  assert.deepEqual(appAddress(normalDay), { down: false, link: "https://the-door-test.local.fasolya.com/",
    shown: "https://the-door-test.local.fasolya.com", also: null }, "the address tablets install the app from");

  // a look every 200 ms: three failed looks in a row and the door opens
  const outage = await run(200, (a) => !!a?.down);
  const e = outage.emergency!;
  assert.equal(e.state, "open");
  assert.ok(e.address, "the PC knows its address on the Wi-Fi");
  assert.deepEqual(appAddress(outage), { down: true, link: `http://${e.address}/`, shown: `http://${e.address}`, also: `http://${e.name}` },
    "the PC's number, which works without the internet's names, and its announced name beside it");
});

test("GUARD: what the ways in get is whole before the first is made: nothing is added to it later", () => {
  const main = readFileSync(join(import.meta.dirname, "..", "main.ts"), "utf8");
  assert.match(main, /const handlerDeps: Readonly<Parameters<typeof createHandler>\[0\]> = \{/);
  assert.doesNotMatch(main, /handlerDeps\.\w+\s*=[^=]|Object\.assign\(handlerDeps/);
});
