// shared/ui/qr-image.test.ts — the QR image staff download from the Menu page (qr-image.ts) holds exactly the code shown on
// screen (qr.ts), with the quiet margin of 4 squares cameras need, and works for any business's link.
import { test } from "node:test";
import assert from "node:assert/strict";
import { qrMatrix } from "./qr.ts";
import { qrGrid } from "./qr-image.ts";

test("the downloaded code is the code on screen, with 4 light squares all around", () => {
  const link = "https://go.fasolya.com/riva";
  const m = qrMatrix(link), g = qrGrid(link);
  assert.equal(g.length, m.length + 8);
  assert.ok(g.every((row) => row.length === g.length), "square");
  for (let y = 0; y < g.length; y++) for (let x = 0; x < g.length; x++) {
    const inside = x >= 4 && y >= 4 && x < m.length + 4 && y < m.length + 4;
    assert.equal(g[y][x], inside && m[y - 4][x - 4] ? 1 : 0, `square ${x},${y}`);
  }
});

test("the longest link name (40 letters) still fits a QR code", () => {
  assert.doesNotThrow(() => qrGrid(`https://go.fasolya.com/${"a".repeat(40)}`));
});
