// shop-pc/server/src/fresh.int.test.ts — TRYING HYBRID AGAIN (fresh.ts): the PC's database is emptied the way a fresh install
// starts (dropped and made again, the same owner and settings), and never a system database. Runs against this computer's
// development Postgres when FASOLYA_DEV_ADMIN_URL is set; a throwaway database of its own (fasolya_fresh_test).
import { test } from "node:test";
import assert from "node:assert/strict";
import pg from "pg";
import { emptyDatabase } from "./fresh.ts";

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
  await fresh.end(); await old.end().catch(() => undefined);
  await admin.query("DROP DATABASE fasolya_fresh_test WITH (FORCE)");
  await admin.end();
});

test("never a system database", { skip }, async () => {
  for (const db of ["postgres", "template1"]) await assert.rejects(emptyDatabase(swap(ADMIN!, db)), /refusing/);
});
