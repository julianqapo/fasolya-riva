// apps/customer/app/login/login.test.ts — the customer login sends people back only inside the app and checks the nickname
// the way the database does. When Face ID signs in or makes an account is tested in shared/services/supabase/passkey.test.ts;
// signing up with the email code then the name on real rows in shared/services/supabase/customer.int.test.ts (NO DUMMY DATA
// RULE).
import { test } from "node:test";
import assert from "node:assert/strict";
import { nextPage, nicknameOk } from "./login.next.ts";
import { profileComplete } from "@fasolya/services/customer";

test("after logging in: back to a page of this app only", () => {
  assert.equal(nextPage("?next=/riva"), "/riva");
  assert.equal(nextPage(""), "/");
  assert.equal(nextPage("?next=/riva/table%3Ftab%3Dchat%26chat%3D5"), "/riva/table?tab=chat&chat=5", "with what it asked for");
  // a tab, a line end or a dot hides the second slash from a check of the first letters; the browser still reads //evil.example
  for (const bad of ["?next=https://evil.example", "?next=//evil.example", "?next=/\\evil.example", "?next=/%09/evil.example", "?next=/%0A/evil.example",
    "?next=/%0D%5Cevil.example", "?next=/.//evil.example", "?next=/x/..//evil.example", "?next=%09//evil.example", "?next=javascript:alert(1)", "?next=//"])
    assert.equal(nextPage(bad), "/", bad);
});

test("a nickname is at most 30 characters, as register_customer says", () => {
  assert.ok(nicknameOk(""));
  assert.ok(nicknameOk("x".repeat(30)));
  assert.ok(!nicknameOk("x".repeat(31)));
});


test("the name step is done only with a name and a nickname, neither blank (0291): before it every page sends here", () => {
  const base = { id: "a", email: "", colorMode: "system", language: null, photoChoice: "default", photoPath: null, enableChat: true } as const;
  assert.ok(profileComplete({ ...base, name: "Sara Haddad", nickname: "Sara" }));
  assert.ok(!profileComplete(null), "signed in, no account yet (Face ID or email before the step)");
  assert.ok(!profileComplete({ ...base, name: "Sara Haddad", nickname: null }), "an account kept from before with no nickname");
  assert.ok(!profileComplete({ ...base, name: null as unknown as string, nickname: "Sara" }), "an account made with Face ID before 0291, no name");
  assert.ok(!profileComplete({ ...base, name: " \t", nickname: "Sara" }), "spaces are no name, as the database says");
  assert.ok(!profileComplete({ ...base, name: "Sara", nickname: "  " }), "spaces are no nickname");
});
