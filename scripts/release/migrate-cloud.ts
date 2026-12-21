// scripts/release/migrate-cloud.ts — runs the missing migrations on a cloud database (CLAUDE.md section 2, Releases and
// updates, steps 1 and 2): the 'both' and 'cloud' ones run, each in one transaction, and the 'local' ones are recorded as
// not for this server, exactly as the shop PC records the cloud ones (shop-pc/server/src/database/migrate.ts). Run by the release
// workflow: first on the development project, then (after its tests pass) on production; and on the development project by
// every push to main that changes the database (.github/workflows/dev-database.yml, owner 2026-12-12).
// Usage: node scripts/release/migrate-cloud.ts <dev|production>        (the address from FASOLYA_DEV_DB_URL / FASOLYA_PROD_DB_URL)
// It refuses a development run on anything but the development project (DEVELOPMENT DATABASE RULE), and a database whose
// app.origin is 'local' (a shop PC's database). Why "not local" and not "= 'cloud'": hosted Supabase refuses ALTER DATABASE
// ... SET app.origin, so the cloud's is empty (sql/RULES.md, as every app.origin check there).
import pg from "pg";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { listMigrations } from "../../shop-pc/server/src/database/migrate.ts";

const DEV_REF = "ujnhhywkyiucczmmgtto";   // the development project, confirmed by the owner (2026-11-22)

export async function migrateCloud(url: string, dir: string): Promise<string[]> {
  const c = new pg.Client({ connectionString: url });
  await c.connect();
  try {
    const origin = (await c.query("SELECT pg_catalog.current_setting('app.origin', true) AS o")).rows[0].o;
    if (origin === "local") throw new Error("this is a shop PC's database (app.origin 'local'), not the cloud: refusing");
    // A new project has no schema_migration yet (0001 makes it), as the shop PC's first start (migrate.ts). Why: the
    // first release on a new production project failed with "relation public.schema_migration does not exist".
    const tracked = (await c.query("SELECT pg_catalog.to_regclass('public.schema_migration') IS NOT NULL AS t")).rows[0].t;
    const done = new Set<number>(tracked ? (await c.query("SELECT version FROM public.schema_migration")).rows.map((r) => r.version) : []);
    const applied: string[] = [];
    for (const m of listMigrations(dir)) {
      if (done.has(m.version)) continue;
      const mine = m.runsOn !== "local";
      await c.query("BEGIN");
      try {
        if (mine) await c.query(readFileSync(m.file, "utf8"));
        await c.query("INSERT INTO public.schema_migration (version, name, runs_on, status) VALUES ($1, $2, $3, $4)",
          [m.version, m.name, m.runsOn, mine ? "applied" : "not_for_this_server"]);
        await c.query("COMMIT");
        if (mine) applied.push(`${m.version}_${m.name}`);
      } catch (e) {
        await c.query("ROLLBACK");
        throw new Error(`migration ${m.version}_${m.name} failed: ${(e as Error).message}`);
      }
    }
    return applied;
  } finally { await c.end(); }
}

if (process.argv[1]?.endsWith("migrate-cloud.ts")) {
  const which = process.argv[2];
  const url = which === "dev" ? process.env.FASOLYA_DEV_DB_URL : which === "production" ? process.env.FASOLYA_PROD_DB_URL : undefined;
  if (!url) { console.error("usage: node scripts/release/migrate-cloud.ts <dev|production>, with its database address set"); process.exit(2); }
  if (which === "dev" && !url.includes(DEV_REF)) { console.error("refusing: FASOLYA_DEV_DB_URL is not the development project"); process.exit(2); }
  if (which === "production" && url.includes(DEV_REF)) { console.error("refusing: FASOLYA_PROD_DB_URL is the development project"); process.exit(2); }
  const dir = fileURLToPath(new URL("../../sql/migrations", import.meta.url));
  migrateCloud(url, dir).then((a) => console.log(`${which}: ${a.length ? a.join(", ") : "nothing new"}`), (e) => { console.error((e as Error).message); process.exit(1); });
}
