// shop-pc/server/src/connections.test.ts — every database connection of the program is opened by db.ts (openClient,
// openDatabase), which gives it its 'error' listener. Why a guard: one `new pg.Client` without it, and a PostgreSQL restart
// stops the whole shop PC program (pg reports the lost connection as an 'error' event; with no listener Node exits).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

test("no connection is opened outside db.ts", () => {
  const dir = dirname(fileURLToPath(import.meta.url));
  const bad = readdirSync(dir, { recursive: true, encoding: "utf8" })
    .filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts") && f !== "db.ts")
    .filter((f) => /new\s+pg\.(Client|Pool)\s*\(|new\s+(Client|Pool)\s*\(/.test(readFileSync(join(dir, f), "utf8")));
  assert.deepEqual(bad, [], "open it with openClient (db.ts)");
});
