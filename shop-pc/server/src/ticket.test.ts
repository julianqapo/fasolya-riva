// shop-pc/server/src/ticket.test.ts — a ticket (ticket.ts): drawn as a picture, then ESC/POS raster bytes: the raster
// command's size matches the picture; cancelled lines never print; an Arabic name is chosen first; a long note wraps.
import { test } from "node:test";
import assert from "node:assert/strict";
import { dishName, drawTicket, escpos, type TicketLine } from "./ticket.ts";

const line = (over: Partial<TicketLine> = {}): TicketLine => ({ id: 1, product: { ar: "شاورما", en: "Shawarma" }, quantity: "2.000", note: null,
  customer_number: null, gift_place: null, waiter: "sara", cancelled: false, created_at: "2026-12-01T19:30:00Z", ...over });

/** The raster blocks of ESC/POS bytes: each GS v 0 command's bytes a row and rows, in order. */
function blocks(b: Buffer): { perRow: number; rows: number }[] {
  const out: { perRow: number; rows: number }[] = [];
  let at = 2;   // after ESC @
  while (b[at] === 0x1d && b[at + 1] === 0x76) {
    const perRow = b[at + 4] + b[at + 5] * 256, rows = b[at + 6] + b[at + 7] * 256;
    out.push({ perRow, rows });
    at += 8 + perRow * rows;
  }
  return out;
}

test("the ESC/POS bytes: reset, the picture's raster blocks, feed and cut", () => {
  const img = drawTicket({ place: 5, order_type: "on_site", lines: [line()] });
  assert.equal(img.width, 576);
  const b = escpos(img);
  assert.deepEqual([...b.subarray(0, 6)], [0x1b, 0x40, 0x1d, 0x76, 0x30, 0x00]);
  const bl = blocks(b);
  assert.ok(bl.every((x) => x.perRow === 72), "72 bytes a row for 576 dots");
  assert.equal(bl.reduce((n, x) => n + x.rows, 0), img.height, "every row of the picture, once");
  assert.equal(b.length, 2 + 8 * bl.length + 72 * img.height + 7);
  assert.deepEqual([...b.subarray(b.length - 3)], [0x56, 0x42, 0x00], "cut at the end");
  assert.ok(img.dots.some((d) => d === 1), "something is printed");
});

test("a big order: every dish is on the ticket, nothing is printed black, each raster block at most 256 rows", () => {
  const n = 80;
  const one = drawTicket({ place: 5, order_type: "on_site", lines: [line()] });
  const two = drawTicket({ place: 5, order_type: "on_site", lines: [line(), line({ id: 2 })] });
  const big = drawTicket({ place: 5, order_type: "on_site", lines: Array.from({ length: n }, (_, i) => line({ id: i + 1, note: i % 3 ? null : "بدون بصل" })) });
  const perDish = two.height - one.height;
  assert.ok(big.height > 4000, "taller than the old fixed canvas");
  assert.ok(big.height >= one.height + (n - 1) * perDish, "the ticket grew by every dish");
  // the old canvas left the rows past 4000 transparent, which print as solid black rows
  const row = (y: number) => big.dots.subarray(y * big.width, (y + 1) * big.width);
  for (let y = 0; y < big.height; y++) assert.ok(row(y).some((d) => d === 0), `row ${y} is not solid black`);
  // the last dish is drawn: ink in its own rows, just above the bottom margin
  let lastInk = -1;
  for (let y = big.height - 1; y >= 0 && lastInk < 0; y--) if (row(y).some((d) => d === 1)) lastInk = y;
  assert.ok(lastInk > big.height - perDish - 12, "the last dish has its ink at the bottom");
  const bl = blocks(escpos(big));
  assert.ok(bl.every((x) => x.rows >= 1 && x.rows <= 256), "no block over 256 rows");
  assert.equal(bl.reduce((s, x) => s + x.rows, 0), big.height);
});

test("a cancelled line prints nothing; a long note wraps (the ticket grows, never wider)", () => {
  const one = drawTicket({ place: 5, order_type: "on_site", lines: [line()] });
  const withCancelled = drawTicket({ place: 5, order_type: "on_site", lines: [line(), line({ id: 2, cancelled: true })] });
  assert.equal(withCancelled.height, one.height, "the cancelled line added nothing");
  const longNote = drawTicket({ place: 5, order_type: "on_site", lines: [line({ note: "بدون بصل ".repeat(30) })] }, { width: 384 });
  assert.equal(longNote.width, 384);
  assert.ok(longNote.height > one.height + 100, "the note wraps onto more lines");
});

test("the Arabic name first, else the first one it has", () => {
  assert.equal(dishName({ ar: "شاورما", en: "Shawarma" }), "شاورما");
  assert.equal(dishName({ ar: "", en: "Shawarma" }), "Shawarma");
  assert.equal(dishName(null), "");
});
