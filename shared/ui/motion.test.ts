// shared/ui/motion.test.ts — the CSS and JavaScript motion tokens stay the same values (ui-instructions.txt section 6).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { duration, motionCss } from "./motion.ts";

test("every duration and easing reaches CSS with the same value", () => {
  const css = motionCss();
  for (const [k, v] of Object.entries(duration)) assert.ok(css.includes(`--dur-${k}:${v}ms;`), k);
  assert.ok(css.includes("--ease-out:cubic-bezier(0.22,1,0.36,1);"));
  assert.ok(css.includes("--ease-in-out:cubic-bezier(0.65,0,0.35,1);"));
});
test("base.css switches theme with the shared theme duration", () => {
  assert.match(readFileSync(new URL("./base.css", import.meta.url), "utf8"), /var\(--dur-theme\)/);
});
