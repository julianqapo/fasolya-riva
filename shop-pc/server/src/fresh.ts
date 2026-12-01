// shop-pc/server/src/fresh.ts — TRYING HYBRID AGAIN (sql/RULES.md, GO BACK TO CLOUD): empties this PC's database, the way a
// fresh install starts: the database is dropped and made again, empty, with the same owner and the same settings
// (app.origin = 'local', the time zone), and the caller runs every migration from 0001 on it (migrate.ts).
// Why not continue the old copy: the cloud took orders since and may have used the same ids (its bill 413 and this PC's
// bill 413), so the next sync would stop on the clash or count a bill twice. Why drop the database instead of deleting
// rows: the migrations also seed lists (permissions, cities), and one way to build a database means the install path is
// always the tested path (CLAUDE.md section 4).
// Only the database named in the owner's login (the installer's own) is ever dropped, never a system one.
import pg from "pg";

const SETTING = /^[a-zA-Z_][a-zA-Z0-9_.]*=/;

export async function emptyDatabase(adminUrl: string): Promise<void> {
  const url = new URL(adminUrl);
  const name = decodeURIComponent(url.pathname.replace(/^\//, ""));
  if (!name || ["postgres", "template0", "template1"].includes(name)) throw new Error(`refusing to empty the database "${name}"`);
  url.pathname = "/postgres";
  const client = new pg.Client({ connectionString: url.toString() });
  await client.connect();
  try {
    const q = async (text: string) => (await client.query("SELECT pg_catalog.quote_ident($1) AS i", [text])).rows[0].i as string;
    const db = await q(name);
    const owner = (await client.query("SELECT pg_catalog.pg_get_userbyid(datdba) AS o FROM pg_catalog.pg_database WHERE datname = $1", [name])).rows[0]?.o as string;
    if (!owner) throw new Error(`no database "${name}" to empty`);
    const settings = (await client.query(`SELECT pg_catalog.unnest(s.setconfig) AS kv FROM pg_catalog.pg_db_role_setting s
        JOIN pg_catalog.pg_database d ON d.oid = s.setdatabase WHERE d.datname = $1 AND s.setrole = 0`, [name])).rows
      .map((r) => String(r.kv)).filter((kv) => SETTING.test(kv));
    // every connection to it ends (the program's own pools reconnect to the new, empty one)
    await client.query(`DROP DATABASE ${db} WITH (FORCE)`);
    await client.query(`CREATE DATABASE ${db} OWNER ${await q(owner)}`);
    for (const kv of settings) {
      const at = kv.indexOf("=");
      const value = (await client.query("SELECT pg_catalog.quote_literal($1) AS v", [kv.slice(at + 1)])).rows[0].v;
      await client.query(`ALTER DATABASE ${db} SET ${kv.slice(0, at)} = ${value}`);
    }
  } finally {
    await client.end();
  }
}
