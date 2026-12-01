// shop-pc/server/src/ticket.test.ts — a ticket (ticket.ts): drawn as a picture, then ESC/POS raster bytes: the raster
// command's size matches the picture; cancelled lines never print; an Arabic name is chosen first; a long note wraps.
import { test } from "node:test";
import assert from "node:assert/strict";
import { dishName, drawTicket, escpos, type TicketLine } from "./ticket.ts";

const line = (over: Partial<TicketLine> = {}): TicketLine => ({ id: 1, product: { ar: "شاورما", en: "Shawarma" }, quantity: "2.000", note: null,
  customer_number: null, gift_place: null, waiter: "sara", cancelled: false, created_at: "2026-12-01T19:30:00Z", ...over });

test("the ESC/POS bytes: reset, one raster block the size of the picture, feed and cut", () => {
  const img = drawTicket({ place: 5, order_type: "on_site", lines: [line()] });
  assert.equal(img.width, 576);
  const b = escpos(img);
  assert.deepEqual([...b.subarray(0, 6)], [0x1b, 0x40, 0x1d, 0x76, 0x30, 0x00]);
  assert.equal(b[6] + b[7] * 256, 72, "72 bytes a row for 576 dots");
  assert.equal(b[8] + b[9] * 256, img.height);
  assert.equal(b.length, 10 + 72 * img.height + 7);
  assert.deepEqual([...b.subarray(b.length - 3)], [0x56, 0x42, 0x00], "cut at the end");
  assert.ok(img.dots.some((d) => d === 1), "something is printed");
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
