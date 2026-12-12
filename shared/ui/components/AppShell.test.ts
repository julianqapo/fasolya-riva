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

// pages below the side menu's edge are hinted: its bottom fades while more is below (2026-12-11: on a 1366x768 laptop the
// menu ended at Staff, and Reports, Change history, Printers and Settings were hidden with nothing to say so)
test("the side menu fades its bottom edge while more pages are below", () => {
  assert.match(tsx, /nav\.dataset\.more = String\(nav\.scrollTop \+ nav\.clientHeight < nav\.scrollHeight/, "AppShell marks a menu with pages below");
  assert.match(css, /\.nav\[data-more="true"\] \{ mask-image:/, "and the style fades that menu's bottom");
});
