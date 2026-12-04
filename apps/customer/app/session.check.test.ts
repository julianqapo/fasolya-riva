// apps/customer/app/session.check.test.ts — "could not be checked" is never "signed out": a customer who opens the app with no
// signal is not asked for their email and a code again. Which answers count as which: shared/services/sign-in.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("guard: the session is read only through checkSignIn, and the gate shows a failed check instead of the login", () => {
  const read = (f: string) => readFileSync(new URL(f, import.meta.url), "utf8");
  assert.match(read("./session.tsx"), /checkSignIn\(\(\) => auth\.current\(\)\)/);
  assert.equal(read("./session.tsx").match(/auth\.current\(\)/g)?.length, 1);
  assert.match(read("./gate.tsx"), /if \(failed\) return <NotCheckedPage/);
});

test("guard: a place's page sends only a known visitor to the login, and keeps how they order for the way back", () => {
  const page = readFileSync(new URL("./[slug]/[slug].logic.ts", import.meta.url), "utf8");
  assert.equal(page.match(/\/login/g)?.length, 1, "one way to the login");
  assert.ok(page.indexOf("if (!ready)") > 0 && page.indexOf("if (!ready)") < page.indexOf("o.keepKind();"));
  assert.ok(page.indexOf("o.keepKind();") < page.indexOf("/login"));
});
