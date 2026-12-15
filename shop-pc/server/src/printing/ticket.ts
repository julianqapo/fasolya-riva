// shop-pc/server/src/printing/ticket.ts — one kitchen or bar ticket (PRINT TICKET RULE): drawn as a picture, then sent as ESC/POS
// raster bytes, so Arabic, Kurdish and Syriac dish names print joined and right to left on any ESC/POS receipt printer
// (owner, 2026-12-01: most printers cannot print joined Arabic letters as text). The ticket's own words are in Arabic, the
// app's default language, and come from the business type's file (business-types/<type>.ts: a restaurant's "Table 5", later a
// hotel's "Room 12"); each dish shows its Arabic name, or the first name it has.
// Layout: where (Table 5 / Takeaway / Delivery) big, the time and who sent it, then each line "2 × name" with its note,
// customer number and, for a gift, where to serve it; a cancelled line never prints (the worker only marks it). The
// ticket is as long as its order: a big table's 80 dishes all print, one after the other, on one ticket.
// Also the test print of the Printers page (drawTest): the printer's name, big, in a frame as wide as its paper. The bills
// printer's bills and receipts (bill.ts) are drawn with the same fonts and painter.
import { createCanvas, GlobalFonts } from "@napi-rs/canvas";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { ticketWords, type TicketWords } from "../business-types/index.ts";

export type TicketLine = { id: number; product: Record<string, string> | null; quantity: number | string; note: string | null;
  customer_number: number | null; gift_place: number | null; waiter: string | null; cancelled: boolean; created_at: string;
  /** cancelled after its ticket printed: it waits for a "cancelled" ticket (CANCEL TICKET RULE, 0337) */
  cancel_ticket?: boolean };
/** Dots across a printer's paper (PRINTER RULE: printer.paper_mm): 80 mm or 58 mm. */
export const dotsOf = (paperMm: number) => (paperMm === 58 ? 384 : 576);
/** cancelled: a "cancelled" ticket (CANCEL TICKET RULE, 0337): its title says so, above the place, and its lines are the dishes
 *  cancelled after their ticket printed. Why its own ticket: a cook reading "1 × Grill" on a ticket like any other would cook it
 *  again. */
export type Ticket = { place: number | null; order_type: string; lines: TicketLine[]; cancelled?: boolean };

let fontsReady = false;
/** Noto Sans, Noto Sans Arabic and Noto Sans Syriac as one family, so every script on a ticket has its letters. */
export function fonts() {
  if (fontsReady) return;
  const req = createRequire(import.meta.url);
  const dir = (pkg: string) => dirname(req.resolve(`${pkg}/package.json`));
  for (const [pkg, file] of [["@expo-google-fonts/noto-sans", "700Bold/NotoSans_700Bold.ttf"],
    ["@expo-google-fonts/noto-sans-arabic", "700Bold/NotoSansArabic_700Bold.ttf"],
    ["@expo-google-fonts/noto-sans-syriac", "700Bold/NotoSansSyriac_700Bold.ttf"],
    ["@expo-google-fonts/noto-sans", "400Regular/NotoSans_400Regular.ttf"],
    ["@expo-google-fonts/noto-sans-arabic", "400Regular/NotoSansArabic_400Regular.ttf"]]) GlobalFonts.registerFromPath(join(dir(pkg), file), "Ticket");
  fontsReady = true;
}

/** A dish's name: Arabic, else the first one it has. */
export const dishName = (names: Record<string, string> | null) => (names ? (names.ar?.trim() || Object.values(names).find((x) => x?.trim()) || "") : "");
export const qty = (q: number | string) => { const n = Number(q); return Number.isInteger(n) ? String(n) : String(Number(n.toFixed(3))); };
const hhmm = (iso: string, zone: string | undefined) => new Date(iso).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: zone });

const LETTERS = new Intl.Segmenter();   // whole letters: one with its marks above and below is never torn apart
/** Wraps text to the width, word by word; a word wider than the paper goes on on the next line after the last letter that fits.
 *  Why: its end was not printed and the line still counted as printed. Example: "noonionnotomatoextragarlicsauce" on 58 mm paper. */
export function wrap(g: { measureText(t: string): { width: number } }, text: string, width: number): string[] {
  const out: string[] = [];
  let line = "";
  for (const word of text.split(/\s+/).filter(Boolean)) {
    const next = line ? `${line} ${word}` : word;
    if (g.measureText(next).width <= width) { line = next; continue; }
    if (line) out.push(line);
    line = word;
    if (g.measureText(word).width <= width) continue;
    line = "";
    for (const { segment } of LETTERS.segment(word)) {
      if (line && g.measureText(line + segment).width > width) { out.push(line); line = ""; }
      line += segment;
    }
  }
  if (line) out.push(line);
  return out;
}

/** One thing drawn on a ticket: a line of text whose baseline is at `y` (with, on a bill, an amount at the line's other
 *  end), or a rule across the paper. */
export type Mark = { text: string; font: string; y: number; end?: string } | { rule: true; y: number };
/** Rows drawn at a time. Why: the ticket is as tall as its dishes need, so it is drawn a band at a time instead of on
 *  one canvas. Example: on a fixed 4000-row canvas a table's 60 dishes lost their last 15 and the rest printed black,
 *  yet every line was marked printed. */
const DRAW_ROWS = 1024;
/** Rows per ESC/POS raster command. Why: many printers take at most 2303 rows (some cheaper ones less) in one command. */
const PRINT_ROWS = 256;

/** The ticket as a black-and-white picture, `width` dots wide (576 for 80 mm paper, 384 for 58 mm), exactly as tall as
 *  its lines: every dish of a big order is on it, however many. Its words are the business type's (none given: a restaurant's). */
export function drawTicket(t: Ticket, opts: { width?: number; zone?: string; words?: TicketWords } = {}): { width: number; height: number; dots: Uint8Array } {
  fonts();
  const WORDS = opts.words ?? ticketWords(null);
  const width = opts.width ?? 576, pad = 12, inner = width - pad * 2, zone = opts.zone;   // none (not known yet): this PC's own time zone
  const lines = t.lines.filter((l) => !l.cancelled);
  // lay it out (measuring needs only a context, not a tall canvas): where each line goes, and the real height
  const measure = createCanvas(width, 1).getContext("2d");
  const marks: Mark[] = [];
  let y = pad;
  const put = (text: string, size: number, bold = true) => {
    const font = `${bold ? "bold " : ""}${size}px Ticket`;
    measure.font = font;
    for (const part of wrap(measure, text, inner)) { y += size * 1.25; marks.push({ text: part, font, y }); }
  };
  if (t.cancelled) { put(`✕ ${WORDS.cancelled} ✕`, 56); y += 6; marks.push({ rule: true, y }); y += 6; }
  put(t.place !== null ? `${WORDS.place} ${t.place}` : t.order_type === "delivery" ? WORDS.delivery : WORDS.takeaway, 48);
  const first = lines[0];
  if (first) put(`${hhmm(first.created_at, zone)}${first.waiter ? ` · ${WORDS.by} ${first.waiter}` : ""}`, 24, false);
  y += 10; marks.push({ rule: true, y }); y += 6;
  for (const l of lines) {
    put(`${qty(l.quantity)} × ${dishName(l.product)}`, 36);
    if (l.customer_number !== null) put(`${WORDS.customer} ${l.customer_number}`, 24, false);
    if (l.gift_place !== null) put(`${WORDS.gift} ${l.gift_place}`, 26);
    if (l.note?.trim()) put(`${WORDS.note}: ${l.note.trim()}`, 28, false);
    y += 8;
  }
  return paint(width, Math.ceil(y + pad), marks);
}

/** The test print (Printers page): a frame around the whole width with the printer's name big and one line of text. Why the
 *  frame: on paper narrower than chosen its side is cut off, and staff see at once that the other width is right. */
export function drawTest(t: { name: string; text: string }, width: number): { width: number; height: number; dots: Uint8Array } {
  fonts();
  const measure = createCanvas(width, 1).getContext("2d"), marks: Mark[] = [];
  let y = 24;
  for (const [text, font, size] of [[t.name, "bold 56px Ticket", 56], [t.text, "26px Ticket", 26]] as const) {
    measure.font = font;
    for (const part of wrap(measure, text, width - 56)) { y += size * 1.25; marks.push({ text: part, font, y }); }
    y += 12;
  }
  const img = paint(width, Math.ceil(y + 24), marks, 28);
  for (let row = 0; row < img.height; row++) for (let x = 0; x < width; x++) {
    if (row < 4 || row >= img.height - 4 || x < 4 || x >= width - 4) img.dots[row * width + x] = 1;
  }
  return img;
}

/** The marks as dots, drawn a band at a time. */
export function paint(width: number, height: number, marks: Mark[], pad = 12): { width: number; height: number; dots: Uint8Array } {
  const inner = width - pad * 2;
  // each band shifted up to its own rows (a line across two bands is drawn in both halves)
  const dots = new Uint8Array(width * height);
  const g = createCanvas(width, DRAW_ROWS).getContext("2d");
  for (let top = 0; top < height; top += DRAW_ROWS) {
    const rows = Math.min(DRAW_ROWS, height - top);
    g.setTransform(1, 0, 0, 1, 0, 0);
    g.fillStyle = "#fff"; g.fillRect(0, 0, width, DRAW_ROWS); g.fillStyle = "#000";
    g.direction = "rtl"; g.textAlign = "right";
    g.translate(0, -top);
    for (const m of marks) {
      if ("rule" in m) g.fillRect(pad, m.y, inner, 3);
      else {
        g.font = m.font; g.fillText(m.text, width - pad, m.y);
        // an amount is numbers and Latin letters: drawn left to right at the line's other end, so "45,000 IQD" stays in order
        if (m.end) { g.direction = "ltr"; g.textAlign = "left"; g.fillText(m.end, pad, m.y); g.direction = "rtl"; g.textAlign = "right"; }
      }
    }
    const data = g.getImageData(0, 0, width, rows).data;
    for (let i = 0; i < width * rows; i++) dots[top * width + i] = data[i * 4] < 128 ? 1 : 0;   // dark enough: a printed dot
  }
  return { width, height, dots };
}

/** ESC/POS: reset, the picture as raster blocks of at most 256 rows each (GS v 0), feed, cut. */
export function escpos(img: { width: number; height: number; dots: Uint8Array }): Buffer {
  const bytesPerRow = Math.ceil(img.width / 8);
  const parts: Buffer[] = [Buffer.from([0x1b, 0x40])];
  for (let top = 0; top < img.height; top += PRINT_ROWS) {
    const rows = Math.min(PRINT_ROWS, img.height - top);
    const raster = Buffer.alloc(bytesPerRow * rows);
    for (let y = 0; y < rows; y++) for (let x = 0; x < img.width; x++) {
      if (img.dots[(top + y) * img.width + x]) raster[y * bytesPerRow + (x >> 3)] |= 0x80 >> (x & 7);
    }
    parts.push(Buffer.from([0x1d, 0x76, 0x30, 0x00, bytesPerRow & 0xff, bytesPerRow >> 8, rows & 0xff, rows >> 8]), raster);
  }
  parts.push(Buffer.from([0x1b, 0x64, 0x04, 0x1d, 0x56, 0x42, 0x00]));   // feed 4 lines, then a partial cut
  return Buffer.concat(parts);
}
