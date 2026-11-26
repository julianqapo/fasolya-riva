// apps/staff/app/auth-gate.test.ts — a device that is not signed in sees only the login page.
import { test } from "node:test";
import assert from "node:assert/strict";
import { isOpenPage } from "./auth-gate.paths.ts";

test("only the login page is open", () => {
  for (const open of ["/login", "/login/"]) assert.ok(isOpenPage(open), open);
  for (const closed of ["/", "/online-orders/", "/design/", "/design/motion/", "/loginx/", "/no-such-page/"]) assert.ok(!isOpenPage(closed), closed);
});
