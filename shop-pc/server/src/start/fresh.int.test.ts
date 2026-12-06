// shop-pc/server/src/start/fresh.int.test.ts — TRYING HYBRID AGAIN (fresh.ts): the PC's database is emptied the way a fresh install
// starts (a new one in its place, the same owner and settings), whole also when the power goes out, and never a system database. Runs against this computer's
// development Postgres when FASOLYA_DEV_ADMIN_URL is set; a throwaway database of its own (fasolya_fresh_test).
import { test } from "node:test";
import assert from "node:assert/strict";
import pg from "pg";
import { dropLeftovers, emptyDatabase } from "./fresh.ts";

const ADMIN = process.env.FASOLYA_DEV_ADMIN_URL;
const skip = !ADMIN ? "set FASOLYA_DEV_ADMIN_URL (scripts/dev-setup.sh)" : false;
const swap = (url: string, db: string) => { const u = new URL(url); u.pathname = `/${db}`; return u.toString(); };

test("emptied: the same database, empty, with its owner and its settings", { skip }, async () => {
  const admin = new pg.Client({ connectionString: swap(ADMIN!, "postgres") });
  await admin.connect();
  await admin.query("DROP DATABASE IF EXISTS fasolya_fresh_test WITH (FORCE)");
  await admin.query("CREATE DATABASE fasolya_fresh_test");
  await admin.query("ALTER DATABASE fasolya_fresh_test SET app.origin = 'local'");
  await admin.query("ALTER DATABASE fasolya_fresh_test SET timezone = 'UTC'");
  const owner = (await admin.query("SELECT pg_get_userbyid(datdba) AS o FROM pg_database WHERE datname = 'fasolya_fresh_test'")).rows[0].o;
  const old = new pg.Client({ connectionString: swap(ADMIN!, "fasolya_fresh_test") });
  await old.connect();
  await old.query("CREATE TABLE public.leftover (id int); INSERT INTO public.leftover VALUES (1)");
  old.on("error", () => undefined);   // its connection is ended by the emptying, as the program's own pools are
  await emptyDatabase(swap(ADMIN!, "fasolya_fresh_test"));
  const fresh = new pg.Client({ connectionString: swap(ADMIN!, "fasolya_fresh_test") });
  await fresh.connect();
  assert.equal((await fresh.query("SELECT to_regclass('public.leftover') AS r")).rows[0].r, null, "nothing left of the old data");
  assert.deepEqual((await fresh.query("SELECT current_setting('app.origin') AS o, current_setting('TimeZone') AS z")).rows[0], { o: "local", z: "UTC" },
    "the same settings");
  assert.equal((await admin.query("SELECT pg_get_userbyid(datdba) AS o FROM pg_database WHERE datname = 'fasolya_fresh_test'")).rows[0].o, owner, "the same owner");
  assert.equal((await fresh.query("SELECT pg_encoding_to_char(encoding) AS e FROM pg_database WHERE datname = current_database()")).rows[0].e, "UTF8",
    "it holds Arabic, Kurdish and Syriac");
  await fresh.end(); await old.end().catch(() => undefined);
  await admin.query("DROP DATABASE fasolya_fresh_test WITH (FORCE)");
  await admin.end();
});

// before, the old database was deleted first: stopped right after it, the PC had none and never started again
test("the power goes out after any step: the PC has a whole database, the old one or the new one", { skip }, async (t) => {
  const NAME = "fasolya_fresh_cut", admin = new pg.Client({ connectionString: swap(ADMIN!, "postgres") });
  await admin.connect();
  const names = async () => (await admin.query("SELECT datname AS n FROM pg_database WHERE datname LIKE 'fasolya\\_fresh\\_cut%' ORDER BY 1")).rows.map((r) => r.n as string);
  const clear = async () => { for (const n of await names()) await admin.query(`DROP DATABASE ${n} WITH (FORCE)`); };
  const real = pg.Client.prototype.query, seen = new Set<string>();
  t.after(async () => { pg.Client.prototype.query = real; await clear(); await admin.end(); });
  let finished = false;
  for (let steps = 0; !finished; steps++) {
    assert.ok(steps < 60, "it ends");
    await clear();
    await admin.query(`CREATE DATABASE ${NAME}`);
    await admin.query(`ALTER DATABASE ${NAME} SET app.origin = 'local'`);
    const old = new pg.Client({ connectionString: swap(ADMIN!, NAME) });
    await old.connect();
    await old.query("CREATE TABLE public.leftover (id int)");
    await old.end();
    // only so many steps reach PostgreSQL; then the PC is off
    let left = steps, cut = false;
    pg.Client.prototype.query = function (this: pg.Client, ...a: unknown[]) {
      if (left-- > 0) return (real as (...x: unknown[]) => unknown).apply(this, a);
      cut = true;
      return Promise.reject(new Error("the power is out"));
    } as never;
    await emptyDatabase(swap(ADMIN!, NAME)).catch(() => undefined);
    pg.Client.prototype.query = real;
    finished = !cut;
    // the next start
    const pc = new pg.Client({ connectionString: swap(ADMIN!, NAME) });
    await pc.connect();
    const r = (await pc.query("SELECT current_setting('app.origin', true) AS o, to_regclass('public.leftover') IS NOT NULL AS old")).rows[0];
    await pc.end();
    assert.equal(r.o, "local", `stopped after ${steps} steps: the program refuses this database`);
    seen.add(r.old ? "old" : "new");
    await dropLeftovers(swap(ADMIN!, NAME));
    assert.deepEqual(await names(), [NAME], "nothing is left beside it");
  }
  assert.deepEqual([...seen], ["old", "new"], "stopped before and after the swap");
});

test("the program's own connections come back all the time: emptied all the same", { skip }, async (t) => {
  const NAME = "fasolya_fresh_busy", url = swap(ADMIN!, NAME), admin = new pg.Client({ connectionString: swap(ADMIN!, "postgres") });
  await admin.connect();
  await admin.query(`DROP DATABASE IF EXISTS ${NAME} WITH (FORCE)`);
  await admin.query(`CREATE DATABASE ${NAME}`);
  let on = true, came = 0;
  const loops = Array.from({ length: 4 }, async () => {
    while (on) {
      const c = new pg.Client({ connectionString: url });
      c.on("error", () => undefined);
      try { await c.connect(); came++; await c.query("SELECT pg_sleep(0.05)"); } catch { /* ended by the emptying */ }
      await c.end().catch(() => undefined);
    }
  });
  t.after(async () => { on = false; await Promise.all(loops); await admin.query(`DROP DATABASE IF EXISTS ${NAME} WITH (FORCE)`); await admin.end(); });
  const before = (await admin.query("SELECT oid FROM pg_database WHERE datname = $1", [NAME])).rows[0].oid;
  while (came < 4) await new Promise((r) => setTimeout(r, 10));
  await emptyDatabase(url);
  assert.notEqual((await admin.query("SELECT oid FROM pg_database WHERE datname = $1", [NAME])).rows[0].oid, before);
});

test("never a system database", { skip }, async () => {
  for (const db of ["postgres", "template1"]) await assert.rejects(emptyDatabase(swap(ADMIN!, db)), /refusing/);
});
