// shared/services/mock/staff.test.ts — the pretend staff answer like the database functions do, and the password check
// the page runs first matches the STAFF PASSWORD RULE.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockStaff } from "./staff.ts";
import { passwordProblem } from "../staff.ts";
import { errorCode } from "../errors.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("the password rule: 8 or more, a letter in any language, a number, a special character", () => {
  assert.equal(passwordProblem("Sara#2026"), null);
  assert.equal(passwordProblem("سارة#2026"), null);
  assert.equal(passwordProblem("sara2026"), "WEAK_PASSWORD");
  assert.equal(passwordProblem("Sa#1"), "WEAK_PASSWORD");
  assert.equal(passwordProblem("Sara#abcd"), "WEAK_PASSWORD");
});

test("a username is used once (capitals ignored); a weak password is refused", async () => {
  const d = mockStaff({ delayMs: 0 });
  assert.equal(await code(d.add("SARA", "Nour#2026")), "USERNAME_TAKEN");
  assert.equal(await code(d.add("nour", "nour2026")), "WEAK_PASSWORD");
  const id = await d.add("Nour", "Nour#2026");
  assert.equal((await d.load()).staff.find((s) => s.id === id)!.username, "nour");
});

test("the owner is never suspended, removed or given permissions; others are", async () => {
  const d = mockStaff({ delayMs: 0 });
  const [owner, sara] = (await d.load()).staff;
  assert.equal(await code(d.update(owner, { username: "riva", password: null, isActive: false, removed: false })), "ADMIN_LOCKED");
  assert.equal(await code(d.setPermission(owner.id, 2, false)), "ADMIN_LOCKED");
  await d.setPermission(sara.id, 22, true);
  await d.update(sara, { username: "sara", password: null, isActive: false, removed: false });
  const after = (await d.load()).staff.find((s) => s.id === sara.id)!;
  assert.equal(after.isActive, false);
  assert.ok(after.permissions.includes(22));
});
