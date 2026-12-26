// shop-pc/server/src/start/download.test.ts — a cloud row with a field this PC's table does not have is named, so the copy
// can refuse it. The insert would drop that field and still succeed (download.ts: fieldThisPcLacks). Also checks the
// log_download_until cutoff helper (0410: logRowsUpTo) so newly synced local Log rows past the cutoff are ignored.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fieldThisPcLacks, logRowsUpTo } from "./download.ts";

test("a field this PC lacks is named; a field it has, or an empty row, is not", () => {
  const cols = new Set(["id", "name"]);
  assert.equal(fieldThisPcLacks("product", [{ id: 1, name: "grill", brand_new: 1 }], cols), "product.brand_new");
  assert.equal(fieldThisPcLacks("product", [{ id: 1, name: "grill" }], cols), null);
  assert.equal(fieldThisPcLacks("product", [null], cols), null);
});

test("logRowsUpTo keeps only old Log rows at or below the saved cutoff", () => {
  const rows = [{ id: 49999 }, { id: 50000 }, { id: 50001 }, { id: "50002" as unknown as number }];
  assert.deepEqual(logRowsUpTo(rows, 50000), [{ id: 49999 }, { id: 50000 }]);
  assert.deepEqual(logRowsUpTo(rows, 0), []);
});

test("GUARD: downloadBusiness clears cloud pos_reset_hash and pos_reset_at on local business_sync", () => {
  const src = readFileSync(new URL("./download.ts", import.meta.url), "utf8");
  const updates = [...src.matchAll(/UPDATE public\.business_sync SET[\s\S]*?WHERE id_business = \$1/g)].map((m) => m[0]);
  const copyUpdates = updates.filter((u) => u.includes("id_local_server = $2"));
  assert.equal(copyUpdates.length, 2, "initial and final business_sync updates in downloadBusiness");
  for (const u of copyUpdates) {
    assert.match(u, /pos_reset_hash\s*=\s*NULL/, "never keeps cloud pos_reset_hash locally");
    assert.match(u, /pos_reset_at\s*=\s*NULL/, "clears pos_reset_at so a waiting cloud reset is not treated as already applied");
  }
});
