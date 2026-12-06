// shop-pc/server/src/printing/ticket.test.ts — a ticket (ticket.ts): drawn as a picture, then ESC/POS raster bytes: the raster
// command's size matches the picture; cancelled lines never print; an Arabic name is chosen first; a long note wraps, also one
// written without spaces.
import { test } from "node:test";
import assert from "node:assert/strict";
import { dishName, drawTicket, escpos, type TicketLine } from "./ticket.ts";
import { ticketWords } from "../business-types/index.ts";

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

test("the ticket's words are its business type's (business-types/): a restaurant's by default, another type's when given", () => {
  const t = { place: 5, order_type: "on_site", lines: [line({ note: "بدون بصل", customer_number: 2, gift_place: 3 })] };
  const same = (a: { dots: Uint8Array }, b: { dots: Uint8Array }) => Buffer.from(a.dots).equals(Buffer.from(b.dots));
  assert.ok(same(drawTicket(t), drawTicket(t, { words: ticketWords("restaurant") })), "none given: the restaurant's, as before");
  // a type's own words, e.g. a hotel's "Room" where a restaurant says "Table"
  const room = { ...ticketWords("restaurant"), place: "غرفة" };
  assert.ok(!same(drawTicket(t), drawTicket(t, { words: room })), "another type's words reach the paper");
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

test("a word wider than the paper goes on on the next line: every letter is printed, none past the edge, on both papers", () => {
  const ink = (t: ReturnType<typeof drawTicket>) => t.dots.reduce((n, d) => n + d, 0);
  const inMargins = (t: ReturnType<typeof drawTicket>) => t.dots.reduce((n, d, i) => n + (d && (i % t.width < 6 || i % t.width >= t.width - 6) ? 1 : 0), 0);
  for (const [what, note, joined] of [["Latin", "noonionnotomatoextragarlicsauce".repeat(3), false], ["Arabic", "بدونبصلبدونطماطمثومزيادة".repeat(5), true],
    ["letters with marks", "e\u0301".repeat(90), false]] as const) {
    const at = (width: number) => drawTicket({ place: 5, order_type: "on_site", lines: [line({ note })] }, { width });
    const whole = at(6000), short = drawTicket({ place: 5, order_type: "on_site", lines: [line({ note: "x" })] }, { width: 6000 });
    // the rule under the header is as wide as the paper: it is not the note's
    const noteInk = (t: ReturnType<typeof drawTicket>) => ink(t) - 3 * (t.width - 24);
    for (const width of [576, 384]) {
      const t = at(width);
      assert.equal(inMargins(t), 0, `${what}, ${width}: nothing runs off the paper`);
      assert.ok(t.height > short.height + 30, `${what}, ${width}: it goes on on the next line`);
      // joined letters take their end form where a word is split, so their ink differs a little
      assert.ok(Math.abs(noteInk(t) / noteInk(whole) - 1) < (joined ? 0.1 : 0.02), `${what}, ${width}: all of it is printed (${noteInk(t)} of ${noteInk(whole)} dots)`);
    }
  }
  // a long word after a short one, and one that just fits, are not torn
  const fits = drawTicket({ place: 5, order_type: "on_site", lines: [line({ note: "onion garlic" })] }, { width: 384 });
  assert.equal(fits.height, drawTicket({ place: 5, order_type: "on_site", lines: [line({ note: "x" })] }, { width: 384 }).height, "a normal note stays on its line");
});

test("the Arabic name first, else the first one it has", () => {
  assert.equal(dishName({ ar: "شاورما", en: "Shawarma" }), "شاورما");
  assert.equal(dishName({ ar: "", en: "Shawarma" }), "Shawarma");
  assert.equal(dishName(null), "");
});
