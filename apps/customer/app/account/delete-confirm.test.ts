// apps/customer/app/account/delete-confirm.test.ts — Delete my account opens only with the account's own email typed and
// "I understand" ticked (delete-confirm.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { canDelete, confirmWord, emailMatches } from "./delete-confirm.ts";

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

test("an account made with Face ID and no email confirms with its name (PASSKEY SIGN-UP RULE)", () => {
  assert.equal(confirmWord({ email: "sara@example.com" }, "Delete"), "sara@example.com");
  assert.equal(confirmWord({ email: "" }, "Delete"), "Delete", "a Face ID account with no email, and perhaps no name");
  assert.equal(confirmWord(null, "Delete"), null);
  assert.ok(canDelete(" delete ", confirmWord({ email: "" }, "Delete"), true));
  assert.ok(canDelete("احذف", confirmWord({ email: "" }, "احذف"), true), "the word of their own language");
  assert.ok(!canDelete("", confirmWord({ email: "" }, "Delete"), true));   // never an empty word matching an empty email
});
