// shop-pc/server/src/database/migrate.ts — runs the missing migrations on the local database at start, in number order, each in
// one transaction, and records every one in schema_migration: 'applied', or 'not_for_this_server' for a cloud migration
// (CLAUDE.md section 4, Migration rules; the same recording as sql_test/run.sh). Runs as the database owner's login.
// A failure rolls that migration back and stops: the caller starts nothing on a half-updated database (SCHEMA
// DEPLOYMENT RULE).
import { openClient } from "./db.ts";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

export type Migration = { version: number; name: string; runsOn: "both" | "cloud" | "local"; file: string };

/** Every migration file in the folder, in number order, with its RUNS ON line; a file without one stops everything. */
export function listMigrations(dir: string): Migration[] {
  return readdirSync(dir).filter((f) => /^\d{4}_.+\.sql$/.test(f)).sort().map((f) => {
    const text = readFileSync(join(dir, f), "utf8");
    const runsOn = /^-- RUNS ON:\s*(both|cloud|local)\b/m.exec(text)?.[1] as Migration["runsOn"] | undefined;
    if (!runsOn) throw new Error(`${f} has no RUNS ON line`);
    return { version: Number(f.slice(0, 4)), name: f.slice(5, -4), runsOn, file: join(dir, f) };
  });
}

/** Runs every migration this database has not recorded yet; returns the names it applied. */
export async function migrate(adminUrl: string, dir: string): Promise<string[]> {
  const client = openClient(adminUrl);
  await client.connect();
  try {
    const origin = (await client.query("SELECT pg_catalog.current_setting('app.origin', true) AS o")).rows[0].o;
    if (origin !== "local") throw new Error(`this database's app.origin is '${origin ?? ""}', not 'local': refusing to migrate it`);
    const tracked = (await client.query("SELECT pg_catalog.to_regclass('public.schema_migration') IS NOT NULL AS t")).rows[0].t;
    const done = new Set<number>(tracked ? (await client.query("SELECT version FROM public.schema_migration")).rows.map((r) => r.version) : []);
    const applied: string[] = [];
    for (const m of listMigrations(dir)) {
      if (done.has(m.version)) continue;
      const mine = m.runsOn === "both" || m.runsOn === "local";
      await client.query("BEGIN");
      try {
        if (mine) await client.query(readFileSync(m.file, "utf8"));
        await client.query("INSERT INTO public.schema_migration (version, name, runs_on, status) VALUES ($1, $2, $3, $4)",
          [m.version, m.name, m.runsOn, mine ? "applied" : "not_for_this_server"]);
        await client.query("COMMIT");
      } catch (e) {
        await client.query("ROLLBACK");
        throw new Error(`migration ${m.version}_${m.name} failed: ${(e as Error).message}`);
      }
      if (mine) applied.push(`${m.version}_${m.name}`);
    }
    return applied;
  } finally {
    await client.end();
  }
}
