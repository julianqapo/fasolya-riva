// shared/ui/components/SearchField.test.ts — the staff app's search fields and Backs are the shared SearchField and
// BackLink, never built by a page (CLAUDE.md section 1; owner, 2026-12-09). Why: six pages each built a search field and
// twelve a Back; the copies drifted (corners of 7 and 8px, one Back lighter than the rest) and none took a 48px touch on
// a phone, so Back often took two tries.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const root = join(import.meta.dirname, "..", "..", "..");
const files = (dir: string, out: string[] = []) => {
  for (const e of readdirSync(join(root, dir), { withFileTypes: true })) {
    const rel = `${dir}/${e.name}`;
    if (e.isDirectory()) { if (e.name !== "node_modules" && !e.name.startsWith(".") && e.name !== "out") files(rel, out); }
    else if (e.name.endsWith(".tsx")) out.push(rel);
  }
  return out;
};
const staff = files("apps/staff/app");

test("no staff page builds its own search field", () => {
  const own = staff.filter((f) => /<input\b[^>]*type="search"/.test(readFileSync(join(root, f), "utf8")));
  assert.deepEqual(own, [], "use SearchField from shared/ui/components/SearchField.tsx");
});

test("no staff page draws its own Back arrow", () => {
  const own = staff.filter((f) => /\bArrowLeft\b/.test(readFileSync(join(root, f), "utf8")));
  assert.deepEqual(own, [], "use BackLink from shared/ui/components/BackLink.tsx");
});

test("both take a 48px touch under a finger that does not show", () => {
  for (const css of ["SearchField.module.css", "BackLink.module.css"]) {
    const src = readFileSync(join(import.meta.dirname, css), "utf8");
    const coarse = src.slice(src.indexOf("@media (pointer: coarse)"));
    assert.ok(src.includes("@media (pointer: coarse)"), `${css}: a touch area under a finger`);
    assert.match(coarse, /::after \{[^}]*height: 48px/, `${css}: 48px tall`);
  }
});
