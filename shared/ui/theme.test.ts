// shared/ui/theme.test.ts — which theme the app shows, and the CSS it writes (CLAUDE.md section 6, Themes).
import { test } from "node:test";
import assert from "node:assert/strict";
import { resolveTheme, themesCss, TOKEN_NAMES } from "./theme.ts";
import staff from "../../apps/staff/themes/restaurant/index.ts";

test("a chosen theme is shown, whatever the device says", () => {
  assert.equal(resolveTheme(staff, "light", "light", true).id, "light");
  assert.equal(resolveTheme(staff, "dark", "dark", false).id, "dark");
});
test('"Automatic" follows the device', () => {
  assert.equal(resolveTheme(staff, "dark", "system", false).id, "light");
  assert.equal(resolveTheme(staff, null, "system", true).id, "dark");
});
test("a removed or unknown theme falls back to Automatic, never a broken screen", () => {
  assert.equal(resolveTheme(staff, "sapphire-champagne", "dark", true).id, "dark");
  assert.equal(resolveTheme(staff, "sapphire-champagne", "light", false).id, "light");
  // the seven themes removed on 2026-11-27 (owner: one look, light and dark): a saved one follows the device
  for (const gone of ["violet", "violet-night", "stone", "charcoal", "macbook-light", "macbook-space-gray", "macbook-amber"])
    assert.equal(resolveTheme(staff, gone, "light", true).id, "dark", gone);
});
test("the CSS has one rule per theme with every token", () => {
  const css = themesCss(staff);
  for (const t of staff.themes) {
    const rule = css.split("\n").find((l) => l.includes(`[data-theme="${t.id}"]`));
    assert.ok(rule, t.id);
    for (const n of TOKEN_NAMES) assert.ok(rule.includes(`--${n}:${t.tokens[n]};`), `${t.id} ${n}`);
    assert.ok(rule.includes(`color-scheme:${t.scheme};`));
  }
});
