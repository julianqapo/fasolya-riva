// scripts/test-list.test.ts — guard: every test file in the repo is one `npm test` runs (package.json's "test" list), so the
// commit check (.githooks/pre-commit) runs it. Why: apps/staff/business-types/types.test.ts sat outside the list and failed
// unseen for days (owner, 2026-12-12); a test that never runs protects nothing.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const SKIP = new Set(["node_modules", ".next", "out", "dist", ".git", "parked", ".claude"]);   // not ours, built, or set aside
const walk = (dir: string): string[] => readdirSync(dir).flatMap((f) => {
  if (SKIP.has(f)) return [];
  const p = join(dir, f);
  return statSync(p).isDirectory() ? walk(p) : [relative(root, p)];
});

test("npm test runs every test file", () => {
  const script = (JSON.parse(readFileSync(join(root, "package.json"), "utf8")) as { scripts: { test: string } }).scripts.test;
  const patterns = [...script.matchAll(/"([^"]+\.test\.[a-z]+)"/g)].map((m) => m[1]);
  assert.ok(patterns.length > 0, "the test list is read");
  const run = new Set(patterns.flatMap((p) => globSync(p, { cwd: root })));
  const tests = walk(root).filter((f) => /\.test\.(ts|tsx|mts|js|mjs)$/.test(f));
  assert.ok(tests.length > 100, "the repo's tests are found");
  assert.deepEqual(tests.filter((f) => !run.has(f)), [], "add its folder to package.json's \"test\" list");
});
