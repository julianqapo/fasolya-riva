// apps/customer/app/account/delete-confirm.test.ts — Delete my account opens only with the account's own email typed and
// "I understand" ticked (delete-confirm.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { canDelete, emailMatches } from "./delete-confirm.ts";

test("the account's own email matches, whatever its case or the spaces around it", () => {
  assert.ok(emailMatches("sara@example.com", "sara@example.com"));
  assert.ok(emailMatches("  Sara@Example.COM ", "sara@example.com"));
});

test("another email, part of it, or nothing does not match", () => {
  assert.ok(!emailMatches("sara@example.co", "sara@example.com"));
  assert.ok(!emailMatches("lana@example.com", "sara@example.com"));
  assert.ok(!emailMatches("", "sara@example.com"));
  assert.ok(!emailMatches("", null));   // an account read without an email never opens Delete
});

test("Delete needs both: the email and the box", () => {
  assert.ok(canDelete("sara@example.com", "sara@example.com", true));
  assert.ok(!canDelete("sara@example.com", "sara@example.com", false));
  assert.ok(!canDelete("lana@example.com", "sara@example.com", true));
});
