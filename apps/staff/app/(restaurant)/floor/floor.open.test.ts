// apps/staff/app/(restaurant)/floor/floor.open.test.ts — a tap on a free table never sends a kept key (2026-12-23). The
// Floor kept the key of a tap whose answer was lost for as long as the page stayed open, and open_bill answers a known key
// with its first bill (request_key.result). Example: table 5's tap is lost but bill 412 was opened; another waiter closes it
// (reservation.is_discharged); the next guests' tap on this tablet sent the old key and showed closed bill 412, with no new
// bill, until the page was reloaded. A table needs no kept key: the table itself holds one open bill per place
// (reservation_open_place_idx; tried straight on the table in sql_test/attack/22_database_gate.sql, T10), and a second
// open_bill returns it (sql_test/10_bill_flow.sql). Takeaway has no place, so its key stays (REQUEST KEY RULE, 0106).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("./floor.logic.ts", import.meta.url), "utf8");

test("a table's bill is opened with a new key each tap; a takeaway keeps its own key until it is saved", () => {
  assert.match(src, /db\.bills\.openBill\(newRequestKey\(\), tile\.place\.id, "on_site"\)/);
  assert.doesNotMatch(src, /keyFor\(`open-/, "no key is kept for a table");
  assert.match(src, /db\.bills\.openBill\(keyFor\("takeaway"\), null, "takeaway"\)\);\n\s*keys\.current\.delete\("takeaway"\);/);
});
