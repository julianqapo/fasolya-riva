// shared/services/mock/push.test.ts — push on this device answers like the real one: an iPhone in the browser must install
// first, a "no" in the browser's question is final, and the device follows whoever is signed in.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockPush } from "./push.ts";
import { errorCode } from "../errors.ts";
import { isAppleMobile, keyBytes } from "../push.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("turned on, it is saved in the person's language; refreshed, saved again", async () => {
  const p = mockPush();
  await p.turnOn("ar");
  assert.equal(await p.state(), "on");
  await p.refresh("ku");
  assert.deepEqual(p.saved, ["ar", "ku"]);
  await p.turnOff();
  assert.equal(await p.state(), "off");
});

test("each device that cannot is told why", async () => {
  assert.equal(await code(mockPush({ start: "needs_install" }).turnOn("en")), "NEEDS_INSTALL");
  assert.equal(await code(mockPush({ start: "unsupported" }).turnOn("en")), "PUSH_UNSUPPORTED");
  const no = mockPush({ permission: "no" });
  assert.equal(await code(no.turnOn("en")), "PUSH_BLOCKED");
  assert.equal(await no.state(), "blocked");
});

test("an iPad that says it is a Mac is an Apple mobile; the push key becomes bytes", () => {
  assert.equal(isAppleMobile("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", 5), true);
  assert.equal(isAppleMobile("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", 0), false);
  assert.deepEqual([...keyBytes("AQID")], [1, 2, 3]);
  assert.deepEqual([...keyBytes("-_8")], [251, 255]);
});
