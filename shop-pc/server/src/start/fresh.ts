// shop-pc/server/src/start/fresh.ts — TRYING HYBRID AGAIN (sql/RULES.md, GO BACK TO CLOUD): empties this PC's database, the way a
// fresh install starts: a new, empty database with the same owner and the same settings (app.origin = 'local', the time zone)
// takes its place, and the caller runs every migration from 0001 on it (migrate.ts).
// The new one is made whole beside the old one, the two swap names in one step, and only then is the old one deleted: whenever the
// power goes out, the PC has a whole database to start with. Why: the old one was deleted first. Example: the power went out as
// Riva tapped "Start again on this PC"; the program found no database at any start, and neither the setup page nor the kitchen's
// printing came back until Setup was run again.
// Why not continue the old copy: the cloud took orders since and may have used the same ids (its bill 413 and this PC's
// bill 413), so the next sync would stop on the clash or count a bill twice. Why drop the database instead of deleting
// rows: the migrations also seed lists (permissions, cities), and one way to build a database means the install path is
// always the tested path (CLAUDE.md section 4).
// Only the database named in the owner's login (the installer's own) is ever dropped, never a system one.
import { openClient } from "../database/db.ts";

const SETTING = /^[a-zA-Z_][a-zA-Z0-9_.]*=/;

/** The names beside the PC's own database: the new one while it is made, the old one until it is deleted. */
const beside = (name: string) => ({ making: `${name}_making`, emptied: `${name}_emptied` });

/** Runs on the server's own "postgres" database: the PC's cannot be renamed or deleted from inside itself. */
async function onServer(adminUrl: string, run: (client: ReturnType<typeof openClient>, name: string) => Promise<void>) {
  const url = new URL(adminUrl);
  const name = decodeURIComponent(url.pathname.replace(/^\//, ""));
  if (!name || ["postgres", "template0", "template1"].includes(name)) throw new Error(`refusing to empty the database "${name}"`);
  url.pathname = "/postgres";
  const client = openClient(url.toString());
  await client.connect();
  try { await run(client, name); } finally { await client.end(); }
}

/** Deletes what a stopped emptying left beside the PC's database (also asked at every start: main.ts); never without that one there. */
export const dropLeftovers = (adminUrl: string) => onServer(adminUrl, async (client, name) => {
  if (!(await client.query("SELECT 1 FROM pg_catalog.pg_database WHERE datname = $1", [name])).rowCount) return;
  for (const n of Object.values(beside(name))) await client.query(`DROP DATABASE IF EXISTS ${client.escapeIdentifier(n)} WITH (FORCE)`);
});

export async function emptyDatabase(adminUrl: string): Promise<void> {
  await dropLeftovers(adminUrl);
  await onServer(adminUrl, async (client, name) => {
    const { making, emptied } = beside(name), q = (n: string) => client.escapeIdentifier(n);
    const owner = (await client.query("SELECT pg_catalog.pg_get_userbyid(datdba) AS o FROM pg_catalog.pg_database WHERE datname = $1", [name])).rows[0]?.o as string;
    if (!owner) throw new Error(`no database "${name}" to empty`);
    const settings = (await client.query(`SELECT pg_catalog.unnest(s.setconfig) AS kv FROM pg_catalog.pg_db_role_setting s
        JOIN pg_catalog.pg_database d ON d.oid = s.setdatabase WHERE d.datname = $1 AND s.setrole = 0`, [name])).rows
      .map((r) => String(r.kv)).filter((kv) => SETTING.test(kv));
    // UTF8 as the installer makes it (first-run.ts), never the PC's default: a Windows default cannot hold an Arabic dish name
    await client.query(`CREATE DATABASE ${q(making)} OWNER ${q(owner)} ENCODING 'UTF8' TEMPLATE template0`);
    for (const kv of settings) {
      const at = kv.indexOf("=");
      await client.query(`ALTER DATABASE ${q(making)} SET ${kv.slice(0, at)} = ${client.escapeLiteral(kv.slice(at + 1))}`);
    }
    // a database in use keeps its name, and the program's own pools connect again at once: their connections are ended just before,
    // and again when one slipped in between (55006); they then find the new, empty one
    for (let tries = 1; ; tries++) {
      await client.query("SELECT pg_catalog.pg_terminate_backend(pid) FROM pg_catalog.pg_stat_activity WHERE datname = $1", [name]);
      try {
        await client.query("BEGIN");
        await client.query(`ALTER DATABASE ${q(name)} RENAME TO ${q(emptied)}`);
        await client.query(`ALTER DATABASE ${q(making)} RENAME TO ${q(name)}`);
        await client.query("COMMIT");
        break;
      } catch (e) {
        await client.query("ROLLBACK").catch(() => undefined);
        if ((e as { code?: string }).code !== "55006" || tries >= 10) throw e;
      }
    }
  });
  // emptied already: an old one that cannot be deleted now goes at the next start
  await dropLeftovers(adminUrl).catch((e) => console.error("the old database is not deleted yet:", (e as Error).message));
}
