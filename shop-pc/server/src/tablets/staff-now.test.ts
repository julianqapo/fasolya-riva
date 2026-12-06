// shop-pc/server/src/tablets/staff-now.test.ts — the rule that keeps itself: every door this PC answers itself asks whether the person
// may use the app NOW (server.ts: staff), never only whether the login's signature is good. What the doors answer a switched-off
// waiter is tested on a real database (server.int.test.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

/** The only places that may read a login by its signature alone, with the reason. */
const SIGNATURE_ONLY: Record<string, string> = {
  staff: "asks the database or the cloud next",
  mayReadStatus: "asks next; must also answer when neither can be asked",
  isOwner: "asks who the owner is next",
  handle: "the /rest door: the database checks the person in every read and every function (RLS, fn_staff_login)",
};

test("a login's signature alone opens no door of the shop PC", () => {
  const src = readFileSync(new URL("server.ts", import.meta.url), "utf8").split("\n");
  const where: string[] = [];
  let fn = "";
  for (const line of src) {
    fn = /^  (?:return )?(?:async )?function (\w+)/.exec(line)?.[1] ?? fn;
    if (/\blogin\(req\)/.test(line) && !/^\s*(\/\/|\*|\/\*)/.test(line)) where.push(fn);
  }
  assert.deepEqual(where.sort(), Object.keys(SIGNATURE_ONLY).sort(), "a new door calls staff(req) or staff(req, \"permission\")");
});
