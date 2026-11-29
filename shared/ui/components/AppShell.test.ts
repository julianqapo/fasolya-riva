// shared/ui/components/AppShell.test.ts — More (the phone's menu window) scrolls as one piece. Why: the page list inside
// it kept the side menu's own scrolling with overscroll-behavior: contain, so a swipe on the list moved nothing, and the
// theme, notifications and Log out under it were out of reach (owner, 2026-11-29). Reads the files: the shell needs a
// browser to draw, and this is what broke.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const tsx = readFileSync(new URL("./AppShell.tsx", import.meta.url), "utf8");
const css = readFileSync(new URL("./AppShell.module.css", import.meta.url), "utf8");
const rule = (name: string) => css.match(new RegExp(`\\.${name}\\s*\\{([^}]*)\\}`))?.[1] ?? "";

test("the list inside More is drawn as part of the window, not as its own scroller", () => {
  const menu = tsx.slice(tsx.indexOf("const menu ="), tsx.indexOf("const content ="));
  assert.match(menu, /links\(false, true\)/, "More must draw the list with inSheet");
  assert.match(rule("navSheet"), /overflow:\s*visible/);
  assert.match(rule("navSheet"), /overscroll-behavior:\s*auto/);
});
test("the side menu's list still scrolls by itself", () => {
  assert.match(rule("nav"), /overflow-y:\s*auto/);
});
