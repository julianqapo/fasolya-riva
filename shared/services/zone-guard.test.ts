// shared/services/zone-guard.test.ts — guard: no staff screen counts a time or a day on the device's clock. Every time is
// shown and every "today" counted in the business's own time zone (zone.ts); the device's zone is allowed only on the
// login page, where a new owner chooses their business's zone. Why: an owner abroad saw Erbil's bills on the wrong day.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

const root = join(new URL(".", import.meta.url).pathname, "../..");
const files = (dir: string): string[] => readdirSync(dir).flatMap((f) => {
  const p = join(dir, f);
  if (f === "node_modules" || f === ".next") return [];
  return statSync(p).isDirectory() ? files(p) : /\.tsx?$/.test(f) && !/\.test\.tsx?$/.test(f) ? [p] : [];
});
// the device's clock: its zone, or a Date's local day and hours
const DEVICE = /resolvedOptions\(\)\.timeZone|\.(getFullYear|getMonth|getDate|getHours|getMinutes|setHours|setDate|setMonth)\(/;
const ALLOWED = ["apps/staff/app/login/", "shared/services/zone.ts", "shared/services/mock/"];

test("no staff screen or service counts a time on the device's clock", () => {
  const found = [...files(join(root, "apps/staff/app")), ...files(join(root, "shared/services"))]
    .map((p) => p.slice(root.length + 1))
    .filter((p) => !ALLOWED.some((a) => p.startsWith(a)))
    .filter((p) => DEVICE.test(readFileSync(join(root, p), "utf8")));
  assert.deepEqual(found, [], "use businessZone(), startOfDay(), zonedParts() … from shared/services/zone.ts");
});
