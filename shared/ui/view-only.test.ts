// shared/ui/view-only.test.ts — the view-only screen (a hybrid business on its cloud address, CLAUDE.md section 2) is held
// by the shared parts: the shared Button and Switch read it and disable themselves, the staff shell turns it on for a hybrid
// business and keeps the person's own look and Log out working; only the business location stays enabled (viewOnlyOk).
// A page's own plain <button> that writes must read it too: checked for the ones known to write.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (p: string) => readFileSync(p, "utf8");

test("the shared Button and Switch disable themselves on a view-only screen", () => {
  assert.match(src("shared/ui/components/Button.tsx"), /useViewOnly\(\) && !viewOnlyOk/);
  assert.match(src("shared/ui/components/Switch.tsx"), /disabled=\{disabled \|\| blocked\}/);
  assert.match(src("shared/ui/components/AppShell.tsx"), /<ViewOnlyProvider value=\{false\}>/);   // the look, the language, Log out
  assert.match(src("apps/staff/app/staff-shell.tsx"), /syncType === "hybrid"/);
});

test("only the business location stays enabled on a view-only screen", () => {
  const all = ["apps/staff/app/(shared)/settings/settings.sections.tsx"].map(src).join("\n");
  const ok = [...all.matchAll(/viewOnlyOk data-help="([^"]+)"/g)].map((m) => m[1]).sort();
  assert.deepEqual(ok, ["city-change", "locate", "location-change"]);
  assert.match(all, /viewOnlyOk loading=\{s\.busy\} data-help="location-save"/);
});

test("a page's own plain buttons that write read the view-only screen", () => {
  for (const p of ["apps/staff/app/(restaurant)/kitchen/kitchen.sections.tsx", "apps/staff/app/(restaurant)/floor/floor.sections.tsx",
    "apps/staff/app/(restaurant)/bill/bill.windows.tsx", "apps/staff/app/(shared)/settings/settings.sections.tsx"])
    assert.match(src(p), /disabled=\{viewOnly \|\|/, p);
});
