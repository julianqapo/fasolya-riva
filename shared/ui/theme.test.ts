// shared/ui/theme.test.ts — which theme the app shows, and the CSS it writes (CLAUDE.md section 6, Themes).
import { test } from "node:test";
import assert from "node:assert/strict";
import { resolveTheme, themesCss, TOKEN_NAMES } from "./theme.ts";
import staff from "../../apps/staff/themes/restaurant/index.ts";

test("a chosen theme is shown, whatever the device says", () => {
  assert.equal(resolveTheme(staff, "macbook-amber", "light", true).id, "macbook-amber");
});
test('"Automatic" follows the device', () => {
  assert.equal(resolveTheme(staff, "macbook-amber", "system", false).id, "macbook-light");
  assert.equal(resolveTheme(staff, null, "system", true).id, "macbook-space-gray");
});
test("a removed or unknown theme falls back to Automatic, never a broken screen", () => {
  assert.equal(resolveTheme(staff, "sapphire-champagne", "dark", true).id, "macbook-space-gray");
  assert.equal(resolveTheme(staff, "sapphire-champagne", "light", false).id, "macbook-light");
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
