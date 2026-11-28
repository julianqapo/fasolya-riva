// shared/ui/qr.test.ts — the QR encoder (qr.ts) picks the right size and draws the fixed patterns. That every code
// really reads was checked once in Chrome with its own QR reader (BarcodeDetector), versions 1 to 10 and Arabic text;
// this guards the parts a change could quietly break.
import { test } from "node:test";
import assert from "node:assert/strict";
import { qrMatrix } from "./qr.ts";

const finderAt = (m: boolean[][], x: number, y: number) =>
  [0, 1, 2, 3, 4, 5, 6].every((i) => m[y][x + i] && m[y + 6][x + i] && m[y + i][x] && m[y + i][x + 6]) && m[y + 3][x + 3] && !m[y + 1][x + 1];

test("a join link fits a small code, with its three corner squares", () => {
  const m = qrMatrix("https://go.fasolya.com/riva/join/1162/e1807fd0-c294-427e-aac1-bdd7b26519be");
  assert.equal(m.length, 37);   // 75 bytes: version 5 (37 squares a side) holds up to 84 at level M
  assert.ok(m.every((r) => r.length === m.length));
  const n = m.length;
  assert.ok(finderAt(m, 0, 0) && finderAt(m, n - 7, 0) && finderAt(m, 0, n - 7));
  assert.equal(m[n - 8][8], true);   // the always-dark module
});

test("the size grows with the text, and a text past version 10 is refused", () => {
  assert.equal(qrMatrix("a").length, 21);
  assert.equal(qrMatrix("x".repeat(213)).length, 57);
  assert.throws(() => qrMatrix("x".repeat(214)), /QR_TOO_LONG/);
});
