// shared/services/supabase/staff-token.test.ts — a staff login is kept only for its 12 hours.
import { test } from "node:test";
import assert from "node:assert/strict";
import { browserStaffToken } from "./staff-token.ts";

const memory = () => { const m = new Map<string, string>(); return { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => void m.set(k, v), removeItem: (k: string) => void m.delete(k) }; };

test("kept until it expires, then gone", () => {
  let t = 1_000_000;
  const s = browserStaffToken(memory(), () => t);
  s.set({ token: "x.y.z", expiresAt: 1000 + 60, isOwner: false });
  assert.equal(s.get()?.token, "x.y.z");
  t = (1000 + 60) * 1000;
  assert.equal(s.get(), null);
});
test("a broken value counts as no login", () => {
  const m = memory(); m.setItem("fasolya:staff-login", "{broken");
  assert.equal(browserStaffToken(m).get(), null);
});
