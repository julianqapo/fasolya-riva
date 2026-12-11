// apps/staff/app/staff-shell.test.ts — the lines under the top bar (emergency, move, clock, update, printer, login) sit in
// one box that never shrinks (staff-shell.tsx). Why: in the page's column a short phone squeezed each sliding line, and
// on a 360×600 phone the Staff page's "Your login can't" line was squeezed to nothing (STRICT SCREEN RULES 22).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const dir = new URL(".", import.meta.url);
const shell = readFileSync(new URL("staff-shell.tsx", dir), "utf8");
const css = readFileSync(new URL("staff-shell.module.css", dir), "utf8");

test("every line under the top bar is inside the box that keeps its height", () => {
  const open = shell.indexOf("<div className={styles.lines}>"), close = shell.indexOf("</div>", open);
  assert.ok(open > 0, "the box is there");
  for (const line of ["<EmergencyNotice", "<MoveNotice", "<ClockProblem", "<UpdateNotice", "<PrintProblem", "<NotAllowedLine"]) {
    const at = shell.indexOf(line);
    assert.ok(at > open && at < close, `${line} sits in the box`);
  }
  assert.ok(shell.indexOf("{props.children}") > close, "the page itself is not in it");
});
test("the box never shrinks", () => {
  assert.match(css, /\.lines\s*\{\s*flex:\s*none;?\s*\}/);
});
