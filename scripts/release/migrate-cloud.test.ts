// scripts/release/migrate-cloud.test.ts — the cloud migration runner (migrate-cloud.ts) starts on an empty database, as a new
// production project is: 0001 makes schema_migration, so the runner must not read it before. Runs on the throwaway PostgreSQL
// sql_test/ uses (127.0.0.1:54329, or the PG* variables); skipped on a machine without it (CLAUDE.md section 0, point 12).
import { test } from "node:test";
import assert from "node:assert/strict";
import pg from "pg";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { migrateCloud } from "./migrate-cloud.ts";

const base = { host: process.env.PGHOST ?? "127.0.0.1", port: Number(process.env.PGPORT ?? 54329), user: process.env.PGUSER ?? "postgres" };
const admin = new pg.Client({ ...base, database: "postgres" });
const reachable = await admin.connect().then(() => true, () => false);

test("an empty database: every cloud migration runs from the first, a local one is recorded, a second run finds nothing", { skip: !reachable && "no PostgreSQL on " + base.port }, async () => {
  const db = `fasolya_migrate_cloud_${process.pid}`;
  await admin.query(`DROP DATABASE IF EXISTS ${db}`);
  await admin.query(`CREATE DATABASE ${db}`);
  try {
    const dir = mkdtempSync(join(tmpdir(), "migrate-cloud-"));
    writeFileSync(join(dir, "0001_tracking.sql"), "-- RUNS ON: both\nCREATE TABLE public.schema_migration (version int PRIMARY KEY, name text, runs_on text, status text);\n");
    writeFileSync(join(dir, "0002_cloud_table.sql"), "-- RUNS ON: cloud\nCREATE TABLE public.cloud_thing (id int);\n");
    writeFileSync(join(dir, "0003_local_table.sql"), "-- RUNS ON: local\nCREATE TABLE public.local_thing (id int);\n");
    const url = `postgres://${base.user}@${base.host}:${base.port}/${db}`;
    assert.deepEqual(await migrateCloud(url, dir), ["1_tracking", "2_cloud_table"]);
    assert.deepEqual(await migrateCloud(url, dir), []);
    const c = new pg.Client({ connectionString: url });
    await c.connect();
    const rows = (await c.query("SELECT version, status FROM public.schema_migration ORDER BY version")).rows;
    const local = (await c.query("SELECT pg_catalog.to_regclass('public.local_thing') AS t")).rows[0].t;
    await c.end();
    assert.deepEqual(rows, [{ version: 1, status: "applied" }, { version: 2, status: "applied" }, { version: 3, status: "not_for_this_server" }]);
    assert.equal(local, null);
  } finally {
    await admin.query(`DROP DATABASE IF EXISTS ${db}`);
  }
});

test.after(() => reachable && admin.end());
