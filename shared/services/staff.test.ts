// shared/services/staff.test.ts — the password check the Staff page runs first (passwordProblem, passwordChecks) follows the
// STAFF PASSWORD RULE; password.int.test.ts checks it agrees with the database on every sample. The staff themselves are
// tested on real rows in supabase/staff.int.test.ts (NO DUMMY DATA RULE).
import { test } from "node:test";
import assert from "node:assert/strict";
import { passwordChecks, passwordProblem } from "./staff.ts";

test("the password rule: 8 or more, a letter in any language, a number, a special character", () => {
  assert.equal(passwordProblem("Sara#2026"), null);
  assert.equal(passwordProblem("سارة#2026"), null);
  assert.equal(passwordProblem("sara2026"), "WEAK_PASSWORD");
  assert.equal(passwordProblem("Sa#1"), "WEAK_PASSWORD");
  assert.equal(passwordProblem("Sara#abcd"), "WEAK_PASSWORD");
});

test("the checklist under a password field: each part on its own, as the person types", () => {
  const no = { length: false, letter: false, number: false, sign: false, fits: true };
  assert.deepEqual(passwordChecks(""), no);
  assert.deepEqual(passwordChecks("riva"), { ...no, letter: true });
  assert.deepEqual(passwordChecks("riva2026"), { ...no, letter: true, number: true, length: true });
  assert.deepEqual(passwordChecks("ريڤا٢٠٢٦؟"), { length: true, letter: true, number: true, sign: true, fits: true }, "Arabic digits and ؟ count");
  assert.deepEqual(passwordChecks("😀😀😀😀"), { ...no, letter: true }, "4 characters, not 8 (an emoji is one character)");
  assert.equal(passwordChecks("ا".repeat(36) + "1#").fits, false, "Arabic letters take 2 bytes each: 74 is over 72");
});
