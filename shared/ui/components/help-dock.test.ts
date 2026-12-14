// shared/ui/components/help-dock.test.ts — the window and the help panel side by side (help-dock.ts): they never overlap,
// stay on the screen, the window keeps its width first, and a screen too narrow for both moves nothing.
import { test } from "node:test";
import assert from "node:assert/strict";
import { dockLayout } from "./help-dock.ts";

test("side by side on every tablet and large screen, never overlapping, never off the screen", () => {
  for (const vw of [768, 820, 1024, 1180, 1280, 1366, 1440, 1920]) for (const full of [440, 760]) for (const side of [1, -1] as const) {
    const d = dockLayout(vw, full, 380, side);
    if (!d) { assert.ok(vw < 700, `${vw}: a screen this wide fits both`); continue; }
    const wl = vw / 2 + d.dx - d.windowW / 2, wr = wl + d.windowW;
    const [l, r] = side === 1 ? [wl, d.panelX + d.panelW] : [d.panelX, wr];
    assert.ok(l >= 16 - 0.01 && r <= vw - 16 + 0.01, `${vw}/${full}: inside the screen`);
    assert.ok(side === 1 ? d.panelX >= wr + 16 - 0.01 : d.panelX + d.panelW <= wl - 16 + 0.01, `${vw}/${full}: no overlap`);
    assert.ok(d.panelW >= 280 && d.windowW >= 320, `${vw}/${full}: both still usable`);
  }
});

test("the window keeps its full width when it can; the panel gives way", () => {
  assert.equal(dockLayout(768, 440, 380, 1)!.windowW, 440);
  assert.equal(dockLayout(768, 440, 380, 1)!.panelW, 280);
  assert.equal(dockLayout(1920, 760, 380, 1)!.panelW, 380);
});

test("too narrow for both: nothing moves", () => assert.equal(dockLayout(600, 440, 380, 1), null));
