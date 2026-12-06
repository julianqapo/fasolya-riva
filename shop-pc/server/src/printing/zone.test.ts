// shop-pc/server/src/printing/zone.test.ts — the business's time zone for a PC with no copy of the business (zone.ts): asked from the
// cloud, asked again until it answers, then kept; a name this program does not know is never used. The PC's own copy is tried
// in shoppc.int.test.ts, and what the cloud shows a PC in sql_test/attack/49_printing.sql.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createBusinessZone } from "./zone.ts";

const cloud = (answers: (string | null)[]) => {
  const asked: string[] = [];
  return { asked, read: async (table: string, search: URLSearchParams) => {
    asked.push(`${table}?${search}`);
    const a = answers.shift();
    if (a === null || a === undefined) throw new Error("CLOUD_UNREACHABLE");
    return { status: 200, contentRange: null, body: a };
  } };
};

test("a PC that only prints for a cloud business: the cloud says the time zone; out of reach, asked again; then kept", async () => {
  const c = cloud([null, "[]", '[{"timezone":"Asia/Baghdad"}]']);
  const zone = createBusinessZone({ adminUrl: "", cloud: c });
  assert.equal(await zone(), null, "the cloud is out of reach: the computer's own meanwhile");
  assert.equal(await zone(), null, "not paired yet: no business shown");
  assert.equal(await zone(), "Asia/Baghdad");
  assert.equal(await zone(), "Asia/Baghdad");
  assert.deepEqual(c.asked, Array(3).fill("business?select=timezone"), "kept: not asked on every ticket");
});

test("a name this program does not know is not used; no cloud at all: null", async () => {
  assert.equal(await createBusinessZone({ adminUrl: "", cloud: cloud(['[{"timezone":"posix/Nowhere"}]']) })(), null);
  assert.equal(await createBusinessZone({ adminUrl: "", cloud: null })(), null);
});
