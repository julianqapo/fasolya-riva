// shop-pc/server/src/database/connections.test.ts — every database connection of the program is opened by db.ts (openClient,
// openDatabase), which gives it its 'error' listener. Why a guard: one `new pg.Client` without it, and a PostgreSQL restart
// stops the whole shop PC program (pg reports the lost connection as an 'error' event; with no listener Node exits).
// Also: a database that never answers the connection is told within the pool's wait (db.ts: CONNECT_MS).
import { test } from "node:test";
import { createServer } from "node:net";
import { DatabaseAway, openDatabase } from "./db.ts";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

test("no connection is opened outside db.ts", () => {
  const dir = join(dirname(fileURLToPath(import.meta.url)), "..");   // the whole program, every folder
  const bad = readdirSync(dir, { recursive: true, encoding: "utf8" })
    .filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts") && f !== "database/db.ts")
    .filter((f) => /new\s+pg\.(Client|Pool)\s*\(|new\s+(Client|Pool)\s*\(/.test(readFileSync(join(dir, f), "utf8")));
  assert.deepEqual(bad, [], "open it with openClient (db.ts)");
});

// before, the pool had no wait limit: a firewall that drops the database's packets left every tablet spinning until the system gave
// up on the connection, up to 2 minutes. The stand-in is a port that takes the connection and never says a word, as such a database
test("a database that never answers the connection: DATABASE_AWAY within the wait, never an endless spinner", async (t) => {
  const sockets: import("node:net").Socket[] = [];
  const silent = createServer((s) => { sockets.push(s); });
  await new Promise<void>((r) => silent.listen(0, "127.0.0.1", r));
  t.after(() => { for (const s of sockets) s.destroy(); silent.close(); });
  const db = openDatabase(`postgres://nobody@127.0.0.1:${(silent.address() as { port: number }).port}/none`, undefined, 300);
  const started = Date.now();
  await assert.rejects(db.asLogin("fasolya_local_server", {}, (q) => q("SELECT 1")),
    (e: Error) => e instanceof DatabaseAway && (e as DatabaseAway).code === "DATABASE_AWAY", "away, not busy: nothing was at work");
  assert.ok(Date.now() - started < 2000, `told after ${Date.now() - started} ms`);
  await db.close();
});
