// shop-pc/server/src/hourly.test.ts — the rule that keeps itself: a database function whose header says the local server
// calls it is really called by this program. Why: run_daily_jobs, cleanup_sync_queue and the erasing of deleted customers were
// written and tested, and nothing on the shop PC ever called them (hourly.ts). What the hourly jobs do is tested on a real
// database in shoppc.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";

/** Said to be called by the local server, but not called yet, with the reason. */
const NOT_YET: Record<string, string> = {
  read_bill_joins: "the hybrid half of the DEBT FROM JOIN RULE is not built",
};

test("every database function the local server is said to call is called by this program", () => {
  const here = new URL(".", import.meta.url), rpc = new URL("../../../sql/rpc/", import.meta.url);
  const code = readdirSync(here).filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts"))
    .flatMap((f) => readFileSync(new URL(f, here), "utf8").split("\n")).filter((line) => !/^\s*(\/\/|\*|\/\*)/.test(line)).join("\n");
  const said = readdirSync(rpc).filter((f) => f.endsWith(".sql") && !f.startsWith("_"))
    .filter((f) => /^-- CALLED BY:(?:.*\n--  +)*.*\blocal server\b/m.test(readFileSync(new URL(f, rpc), "utf8"))).map((f) => f.slice(0, -4));
  assert.ok(said.includes("run_daily_jobs") && said.includes("list_deleted_customers"), "the headers are read");
  assert.deepEqual(said.filter((f) => !new RegExp(`\\b${f}\\b`).test(code)).sort(), Object.keys(NOT_YET).sort());
});
