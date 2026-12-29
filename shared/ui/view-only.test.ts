// shared/ui/view-only.test.ts — the view-only screen (a hybrid business on its cloud address, CLAUDE.md section 2) is held
// by the shared parts: the shared Button and Switch read it and disable themselves, the staff shell turns it on for a hybrid
// business and keeps the person's own look and Log out working; only the business location, showing it in Google, the
// business's own online payment accounts (ONLINE PAYMENT GATEWAY RULE: Change on each account and Add another), approving or rejecting a
// new shop PC, stopping a switch to it, moving back to the cloud (and cancelling that move) and the owner's new shop PC password stay enabled (viewOnlyOk;
// CLAUDE.md section 2: a dead shop PC is replaced from the cloud address, a copy that is stuck is stopped there, the move back is asked and cancelled only
// there, and a forgotten shop PC password can be set only there).
// A page's own plain <button> that writes must read it too: checked for the ones known to write.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (p: string) => readFileSync(p, "utf8");

test("the shared Button and Switch disable themselves on a view-only screen", () => {
  assert.match(src("shared/ui/components/Button.tsx"), /const viewOnly = useViewOnly\(\)/);
  assert.match(src("shared/ui/components/Button.tsx"), /\(viewOnly && !viewOnlyOk\)/);
  assert.match(src("shared/ui/components/Switch.tsx"), /disabled=\{disabled \|\| blocked\}/);
  assert.match(src("shared/ui/components/AppShell.tsx"), /<ViewOnlyProvider value=\{false\}>/);   // the look, the language, Log out
  assert.match(src("apps/staff/app/staff-shell.tsx"), /syncType === "hybrid"/);
});

// pc-download only opens the website's Download window, as link-copy only copies: neither changes data. A hybrid business whose
// shop PC died needs it exactly there, on the view-only cloud address (owner, 2026-12-21).
test("only the business location, the shop PC's approval, stopping a switch to it, the move back to the cloud and cancelling it, and the owner's new shop PC password stay enabled on a view-only screen", () => {
  const all = ["apps/staff/app/(shared)/settings/settings.sections.tsx"].map(src).join("\n");
  const ok = [...all.matchAll(/viewOnlyOk (?:loading=\{s\.busy\} )?data-help="([^"]+)"/g)].map((m) => m[1]).sort();
  // link-copy changes nothing: it copies the customers' link, which a hybrid owner on the cloud address needs too (owner, 2026-12-06)
  assert.deepEqual(ok, ["city-change", "link-copy", "link-search", "locate", "location-change", "location-save", "pay-change", "pay-online", "pay-save", "pay-setup", "pay-test", "pc-approve", "pc-approve-confirm", "pc-back", "pc-back-confirm",
    "pc-cancel-move", "pc-download", "pc-move", "pc-move-confirm", "pc-reject", "pc-retry", "pos-reset", "pos-reset-save"]);
});

test("a page's own plain buttons that write read the view-only screen", () => {
  for (const p of ["apps/staff/app/(restaurant)/kitchen/kitchen.sections.tsx", "apps/staff/app/(restaurant)/floor/floor.sections.tsx",
    "apps/staff/app/(restaurant)/bill/bill.windows.tsx", "apps/staff/app/(shared)/menu/menu.sections.tsx"])   // the notes' ✕ moved from Settings to the Menu (2026-12-13)
    assert.match(src(p), /disabled=\{viewOnly \|\|/, p);
});
