// apps/customer/app/login/login.test.ts — the customer login sends people back only inside the app, checks the
// nickname the way the database does. Signing up with the email code then the name is tested on real rows in
// shared/services/supabase/customer.int.test.ts (NO DUMMY DATA RULE).
import { test } from "node:test";
import assert from "node:assert/strict";
import { nextPage, nicknameOk } from "./login.next.ts";

test("after logging in: back to a page of this app only", () => {
  assert.equal(nextPage("?next=/riva"), "/riva");
  assert.equal(nextPage(""), "/");
  for (const bad of ["?next=https://evil.example", "?next=//evil.example", "?next=/\\evil.example"]) assert.equal(nextPage(bad), "/");
});

test("a nickname is at most 30 characters, as register_customer says", () => {
  assert.ok(nicknameOk(""));
  assert.ok(nicknameOk("x".repeat(30)));
  assert.ok(!nicknameOk("x".repeat(31)));
});

