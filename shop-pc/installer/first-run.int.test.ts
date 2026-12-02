// shop-pc/installer/first-run.int.test.ts — the first-run setup's database part (first-run.ts) on this computer's test
// PostgreSQL (the one sql_test/run.sh uses): a new database made as a local one, every local migration, the program's own
// login; run again (a repair), it keeps the business's data. Runs when FASOLYA_TEST_ADMIN_URL is set (a superuser on this
// computer, e.g. postgres://postgres@127.0.0.1:54329); skipped otherwise.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync, statSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import pg from "pg";
import { prepareDatabase, secret, writeConfig } from "./first-run.ts";
import { readEnvFile } from "./run.mjs";

const ADMIN = process.env.FASOLYA_TEST_ADMIN_URL;
const skip = !ADMIN || !/@(127\.0\.0\.1|localhost)[:/]/.test(ADMIN) ? "set FASOLYA_TEST_ADMIN_URL to a superuser on this computer" : false;
const DB = "fasolya_install_test";
const migrations = new URL("../../sql/migrations", import.meta.url).pathname;

test("secrets: 32 letters and digits, never twice the same", () => {
  const a = secret(), b = secret();
  assert.match(a, /^[A-Za-z0-9]{32}$/);
  assert.notEqual(a, b);
});

test("config.env: written for its owner only, read back whole by the launcher", () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-cfg-"));
  try {
    writeConfig(join(dir, "config.env"), { FASOLYA_DB_URL: "postgres://fasolya_server:abc@127.0.0.1:54320/fasolya", FASOLYA_PORT: "3400" });
    assert.deepEqual(readEnvFile(readFileSync(join(dir, "config.env"), "utf8")), { FASOLYA_DB_URL: "postgres://fasolya_server:abc@127.0.0.1:54320/fasolya", FASOLYA_PORT: "3400" });
    if (process.platform !== "win32") assert.equal(statSync(join(dir, "config.env")).mode & 0o777, 0o600, "nobody else reads the passwords");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("the database: made as a local one, migrated, the program's login; a second run keeps the data", { skip }, async () => {
  const server = ADMIN!.replace(/\/[^/@]*$/, "").replace(/\/$/, "");
  const drop = async () => { const c = new pg.Client({ connectionString: `${server}/postgres` }); await c.connect();
    await c.query(`DROP DATABASE IF EXISTS ${DB} WITH (FORCE)`); await c.end(); };
  await drop();
  try {
    const pw = secret();
    const adminUrl = await prepareDatabase(server, DB, migrations, pw);
    const a = new pg.Client({ connectionString: adminUrl });
    await a.connect();
    try {
      assert.equal((await a.query("SELECT current_setting('app.origin') AS o")).rows[0].o, "local");
      const n = Number((await a.query("SELECT count(*) AS n FROM public.schema_migration")).rows[0].n);
      assert.ok(n > 150, "every migration recorded");
      assert.equal(Number((await a.query("SELECT count(*) AS n FROM public.schema_migration WHERE status = 'applied' AND runs_on = 'cloud'")).rows[0].n), 0,
        "no cloud migration ran here");
      await a.query("CREATE TABLE public.kept_by_repair (x int); INSERT INTO public.kept_by_repair VALUES (1)");   // the business's data, as far as this test cares
    } finally { await a.end(); }
    const s = new pg.Client({ connectionString: adminUrl.replace(/\/\/[^@]+@/, `//fasolya_server:${pw}@`) });
    await s.connect();
    assert.equal((await s.query("SELECT current_user AS u")).rows[0].u, "fasolya_server", "the program's own login works");
    await s.end();
    // a repair: the same steps again, a new password for the program, the data kept
    const pw2 = secret();
    await prepareDatabase(server, DB, migrations, pw2);
    const b = new pg.Client({ connectionString: adminUrl });
    await b.connect();
    assert.equal((await b.query("SELECT count(*) AS n FROM public.kept_by_repair")).rows[0].n, "1", "the data kept");
    await b.end();
    // (the old password's refusal is not tried here: this computer's test PostgreSQL trusts every local login)
  } finally { await drop(); }
});
