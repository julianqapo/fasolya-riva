// Barcode reader file: the staff app serves public/zxing_reader.wasm itself (Suppliers → a supplier's Scan), never from
// the internet. This test checks it is the very file of the installed zxing-wasm, so a library update that is not copied
// again fails here, not on a waiter's camera. Page: (shared)/suppliers/supplier.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";

test("the served barcode reader is the installed zxing-wasm's own file", () => {
  // resolved from the staff app, wherever npm placed the package (hoisted or not)
  const require = createRequire(join(import.meta.dirname, "..", "package.json"));
  const lib = join(dirname(require.resolve("zxing-wasm/reader")), "..", "..", "reader", "zxing_reader.wasm");
  const served = readFileSync(join(import.meta.dirname, "..", "public", "zxing_reader.wasm"));
  assert.ok(served.equals(readFileSync(lib)), "copy node_modules/zxing-wasm/dist/reader/zxing_reader.wasm to apps/staff/public/");
});
