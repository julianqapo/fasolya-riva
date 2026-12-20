// shop-pc/server/src/cloud/errorlog.int.test.ts — the developer's error log across two shop PCs of one business (sql/RULES.md SYSTEM
// ERROR LOG SYNC RULE, THE NUMBERS CARRY ON), with the real cloud functions: a cloud database and a shop PC database, both
// built from the migrations on this computer (dropped and built again each run). A new PC, a PC that only prints for a cloud
// business (no first copy), and an emptied PC all reach the cloud's log, after the old PC's rows; a lost answer adds none twice.
// Runs only when FASOLYA_DEV_ADMIN_URL is set (this computer's development PostgreSQL, scripts/dev-setup.sh).
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { randomUUID } from "node:crypto";
import { fileURLToPath } from "node:url";
import pg from "pg";
import { migrate } from "../database/migrate.ts";
import { openDatabase, type Database } from "../database/db.ts";
import { downloadBusiness } from "../start/download.ts";
import { emptyDatabase } from "../start/fresh.ts";
import { logCertificateNotRenewed } from "./errorlog.ts";
import { startLogPush } from "./logs.ts";
import type { Cloud } from "./cloud.ts";

const DEV_ADMIN = process.env.FASOLYA_DEV_ADMIN_URL;
const skip = !DEV_ADMIN ? "set FASOLYA_DEV_ADMIN_URL (scripts/dev-setup.sh)" : false;
const ROOT = fileURLToPath(new URL("../../../../", import.meta.url)), MIGRATIONS = join(ROOT, "sql/migrations");
const CLOUD = "fasolya_errors_cloud_test", SHOP = "fasolya_errors_shop_test";
const at = (db: string) => { const u = new URL(DEV_ADMIN!); u.pathname = `/${db}`; return u.toString(); };
let admin: pg.Client, cloudDb: pg.Client, db: Database;

/** The cloud, for the shop PC `id`: its functions run on the cloud database with that PC's login, as PostgREST runs them. */
let active = "", loseAnswer = false;
const cloudFor = (id: string) => ({ rpc: async (name: string, body: Record<string, unknown>) => {
  const k = Object.keys(body);
  await cloudDb.query("BEGIN");
  try {
    await cloudDb.query("SELECT set_config('request.jwt.claims', $1, true)",
      [JSON.stringify({ role: "authenticated", login_kind: "server", id_business: 1, id_local_server: id })]);
    const r = (await cloudDb.query(`SELECT public.${name}(${k.map((x, i) => `${x} => $${i + 1}`).join(", ")}) AS r`,
      k.map((x) => (body[x] !== null && typeof body[x] === "object" ? JSON.stringify(body[x]) : body[x])))).rows[0].r;
    await cloudDb.query("COMMIT");
    if (loseAnswer && name === "push_system_errors") { loseAnswer = false; throw new Error("the answer was lost"); }
    return r;
  } catch (e) { await cloudDb.query("ROLLBACK"); throw e; }
} }) as unknown as Cloud;

/** The owner approved a new PC: the only one the cloud takes rows from. */
async function approve() {
  active = randomUUID();
  await cloudDb.query("SET session_replication_role = replica");
  await cloudDb.query("UPDATE public.business_sync SET id_local_server = $1 WHERE id_business = 1", [active]);
  await cloudDb.query("RESET session_replication_role");
}
const emptyPc = async () => { await emptyDatabase(at(SHOP)); await migrate(at(SHOP), MIGRATIONS); };
const warn = (why: string) => logCertificateNotRenewed(db, 1, 5, why);
const unsent = async () => db.asLogin("fasolya_local_server", {}, async (q) => (await q("SELECT jsonb_array_length(public.next_system_errors(1, 200)) AS n")).rows[0].n as number);
/** The real log worker until nothing waits. */
async function push() {
  const logs = startLogPush({ db, cloud: cloudFor(active), idBusiness: 1, log: () => undefined, sleepMs: 20 });
  for (let i = 0; i < 100 && (await unsent()) > 0; i++) await new Promise((r) => setTimeout(r, 20));
  await logs.stop();
  assert.equal(await unsent(), 0, "everything was sent");
}
const seen = async () => (await cloudDb.query(`SELECT counter::int AS c, error_details ->> 'reason' AS why FROM public.system_error_log
   WHERE origin = 'local' AND id_business = 1 ORDER BY counter`)).rows.map((r) => `${r.c} ${r.why}`);

before(async () => {
  if (skip) return;
  assert.ok(["127.0.0.1", "localhost", "[::1]"].includes(new URL(DEV_ADMIN!).hostname), "this computer only (DEVELOPMENT DATABASE RULE)");
  admin = new pg.Client({ connectionString: at("postgres") });
  await admin.connect();
  for (const [name, origin] of [[CLOUD, "cloud"], [SHOP, "local"]]) {
    await admin.query(`DROP DATABASE IF EXISTS ${name} WITH (FORCE)`);
    await admin.query(`CREATE DATABASE ${name}`);
    await admin.query(`ALTER DATABASE ${name} SET app.origin = '${origin}'`);
    await admin.query(`ALTER DATABASE ${name} SET timezone = 'UTC'`);
  }
  await migrate(at(SHOP), MIGRATIONS);
  cloudDb = new pg.Client({ connectionString: at(CLOUD) });
  await cloudDb.connect();
  for (const f of readdirSync(MIGRATIONS).filter((x) => /^\d{4}_/.test(x)).sort()) {
    const sql = readFileSync(join(MIGRATIONS, f), "utf8");
    if (/^-- RUNS ON:\s*local/m.test(sql)) continue;
    await cloudDb.query(`BEGIN;\n${sql}\n;COMMIT`);
  }
  for (const f of ["00_test_helpers.sql", "01_two_businesses.sql"])
    await cloudDb.query(readFileSync(join(ROOT, "sql_test", f), "utf8").replace(/^\\.*$/gm, ""));
  await cloudDb.query(`SET session_replication_role = replica; UPDATE public.business SET sync_type = 'hybrid' WHERE id = 1;
    INSERT INTO public.business_sync (id_business) VALUES (1) ON CONFLICT DO NOTHING; RESET session_replication_role`);
  db = openDatabase(at(SHOP));
});
after(async () => {
  await db?.close(); await cloudDb?.end();
  if (admin) { for (const name of [CLOUD, SHOP]) await admin.query(`DROP DATABASE IF EXISTS ${name} WITH (FORCE)`); await admin.end(); }
});

test("the first shop PC: its errors reach the cloud once, also when the cloud's answer is lost", { skip }, async () => {
  await approve();
  await warn("old a"); await warn("old b");
  loseAnswer = true;
  await push();
  assert.deepEqual(await seen(), ["1 old a", "2 old b"]);
});

test("a new shop PC after the first copy: its errors carry on after the old PC's (before: 'saved', and never seen)", { skip }, async () => {
  await emptyPc();
  await approve();
  await downloadBusiness({ adminUrl: at(SHOP), cloud: cloudFor(active), idBusiness: 1, idLocalServer: active, freeze: false });
  await warn("new a");
  await push();
  assert.deepEqual(await seen(), ["1 old a", "2 old b", "3 new a"]);
  await warn("new b");   // and the next ones too, with an answer lost on the way
  loseAnswer = true;
  await push();
  assert.deepEqual(await seen(), ["1 old a", "2 old b", "3 new a", "4 new b"]);
});

test("an emptied PC that only prints for a cloud business (no first copy), with more errors than the cloud holds", { skip }, async () => {
  await emptyPc();
  await approve();
  for (let i = 1; i <= 6; i++) await warn(`third ${i}`);
  await push();
  assert.deepEqual(await seen(), ["1 old a", "2 old b", "3 new a", "4 new b", ...[1, 2, 3, 4, 5, 6].map((i) => `${i + 4} third ${i}`)], "all of them, in order, no gap");
});

test("the PC tells the cloud its version once it starts (report_server_version), and none while developing", { skip }, async () => {
  await approve();
  const version = async () => (await cloudDb.query("SELECT server_version AS v FROM public.business_sync WHERE id_business = 1")).rows[0].v as string | null;
  await cloudDb.query("UPDATE public.business_sync SET server_version = NULL, server_version_at = NULL WHERE id_business = 1");
  let logs = startLogPush({ db, cloud: cloudFor(active), idBusiness: 1, log: () => undefined, sleepMs: 20 });   // developing: no version
  await new Promise((r) => setTimeout(r, 100));
  await logs.stop();
  assert.equal(await version(), null, "a PC with no version reports none");
  logs = startLogPush({ db, cloud: cloudFor(active), idBusiness: 1, version: "1.9.0", log: () => undefined, sleepMs: 20 });
  for (let i = 0; i < 100 && (await version()) === null; i++) await new Promise((r) => setTimeout(r, 20));
  await logs.stop();
  assert.equal(await version(), "1.9.0", "the admin app sees 1.9.0");
});
