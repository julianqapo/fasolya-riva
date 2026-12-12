// apps/customer/app/login/login.test.ts — the customer login sends people back only inside the app, checks the
// nickname the way the database does, and starts a Face ID account only when the phone has no passkey of ours. Signing up with the email code then the name is tested on real rows in
// shared/services/supabase/customer.int.test.ts (NO DUMMY DATA RULE).
import { test } from "node:test";
import assert from "node:assert/strict";
import { nextPage, nicknameOk, startsAccount } from "./login.next.ts";

test("after logging in: back to a page of this app only", () => {
  assert.equal(nextPage("?next=/riva"), "/riva");
  assert.equal(nextPage(""), "/");
  assert.equal(nextPage("?next=/riva/table%3Ftab%3Dchat%26chat%3D5"), "/riva/table?tab=chat&chat=5", "with what it asked for");
  // a tab, a line end or a dot hides the second slash from a check of the first letters; the browser still reads //evil.example
  for (const bad of ["?next=https://evil.example", "?next=//evil.example", "?next=/\\evil.example", "?next=/%09/evil.example", "?next=/%0A/evil.example",
    "?next=/%0D%5Cevil.example", "?next=/.//evil.example", "?next=/x/..//evil.example", "?next=%09//evil.example", "?next=javascript:alert(1)", "?next=//"])
    assert.equal(nextPage(bad), "/", bad);
});

test("Face ID: only 'no passkey on this phone' starts a new account, never a failure", () => {
  assert.ok(startsAccount("PASSKEY_CANCELLED"));
  // a person whose passkey was removed, a phone offline, or Face ID off on the project must not get a second, empty account
  for (const c of ["PASSKEY_NOT_FOUND", "PASSKEY_UNAVAILABLE", "PASSKEY_UNSUPPORTED", "PASSKEY_EXPIRED", "PASSKEY_FAILED", "LOGIN_BLOCKED",
    "OFFLINE", "TIMEOUT", "UNKNOWN"]) assert.equal(startsAccount(c), false, c);
});

test("a nickname is at most 30 characters, as register_customer says", () => {
  assert.ok(nicknameOk(""));
  assert.ok(nicknameOk("x".repeat(30)));
  assert.ok(!nicknameOk("x".repeat(31)));
});

