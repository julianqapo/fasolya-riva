// shared/services/request-key.test.ts — request keys (request-key.ts): a valid version-4 UUID, never the same twice; and the
// guard that no app or service code calls crypto.randomUUID, which a plain http page (the emergency page) does not have.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";
import { newRequestKey } from "./request-key.ts";

test("a version-4 UUID, a new one each time", () => {
  const a = newRequestKey(), b = newRequestKey();
  assert.match(a, /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
  assert.notEqual(a, b);
});

test("GUARD: no app or service code uses crypto.randomUUID (missing on the plain emergency page)", () => {
  const files = [...globSync("apps/*/app/**/*.{ts,tsx}"), ...globSync("shared/**/*.{ts,tsx}")].filter((f) => !f.endsWith(".test.ts") && !f.includes("node_modules"));
  const users = files.filter((f) => /crypto\.randomUUID\(/.test(readFileSync(f, "utf8")));
  assert.deepEqual(users, []);
});
