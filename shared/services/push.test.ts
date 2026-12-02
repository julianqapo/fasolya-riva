// shared/services/push.test.ts — the two plain helpers of push on this device: an iPad that says it is a Mac is still an
// Apple mobile (it must install the app first), and the push key becomes the bytes the browser wants. What the cloud does
// with a device is tested on real rows in supabase/push.int.test.ts (NO DUMMY DATA RULE).
import { test } from "node:test";
import assert from "node:assert/strict";
import { isAppleMobile, keyBytes } from "./push.ts";

test("an iPad that says it is a Mac is an Apple mobile; the push key becomes bytes", () => {
  assert.equal(isAppleMobile("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", 5), true);
  assert.equal(isAppleMobile("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", 0), false);
  assert.equal(isAppleMobile("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", 5), true);
  assert.deepEqual([...keyBytes("AQID")], [1, 2, 3]);
  assert.deepEqual([...keyBytes("-_8")], [251, 255]);
});
