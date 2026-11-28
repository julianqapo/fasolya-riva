// apps/customer/app/login/login.test.ts — the customer login sends people back only inside the app, checks the
// nickname the way the database does, and signs up with the email code then the name (pretend services).
import { test } from "node:test";
import assert from "node:assert/strict";
import { nextPage, nicknameOk } from "./login.next.ts";
import { mockCustomerServices } from "../../../../shared/services/mock/customer.ts";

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

test("sign-up: the code signs in without an account, the name step makes it", async () => {
  const s = mockCustomerServices();
  await s.auth.sendCode("Lana@Example.com");
  assert.deepEqual(s.sentTo, ["lana@example.com"]);
  await assert.rejects(s.auth.verifyCode("lana@example.com", "000000"), { code: "WRONG_CODE" });
  const signedIn = await s.auth.verifyCode("lana@example.com", "123456");
  assert.equal(signedIn.profile, null);
  const p = await s.auth.register("Lana Aziz", "Lana");
  assert.equal(p.nickname, "Lana");
  assert.equal((await s.auth.current())?.profile?.name, "Lana Aziz");
});
