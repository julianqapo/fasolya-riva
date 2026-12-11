// apps/customer/app/[slug]/[slug].visitor.test.ts — a visitor's Add on a place's page never fills a basket (owner,
// 2026-12-11), and a customer who is signed in is never asked to sign in ([slug].visitor.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { addAnswer } from "./[slug].visitor.ts";

test("a signed-in customer adds; a visitor is asked to sign in; a sign-in not read yet asks nobody", () => {
  assert.equal(addAnswer(true, true), "add");
  assert.equal(addAnswer(true, false), "add", "a signed-in customer is never held up");
  assert.equal(addAnswer(false, true), "ask_sign_in", "a visitor gets Sign in to order, nothing in a basket");
  assert.equal(addAnswer(false, false), "wait", "the sign-in is still being read: nobody is taken for a visitor");
});

// before, the menu's Add put dishes in a visitor's basket, and only Place order said an account was needed
test("the place's page gives its menu this Add, never the order's own, and shows Sign in to order on every screen", () => {
  const logic = readFileSync(new URL("./[slug].logic.ts", import.meta.url), "utf8");
  assert.match(logic, /addAnswer\(/, "the page decides with addAnswer");
  assert.match(logic, /o: \{ \.\.\.o, add \}/, "the menu parts get the page's Add");
  for (const v of ["desktop", "tablet", "phone"]) {
    const view = readFileSync(new URL(`./[slug].view.${v}.tsx`, import.meta.url), "utf8");
    assert.match(view, /<SignInWindow /, `${v}: the window is there`);
    assert.doesNotMatch(view, /o=\{s\.o\.(?!place)/, `${v}: no part is handed another order state`);
  }
});
