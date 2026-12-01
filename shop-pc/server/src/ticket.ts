// shop-pc/server/src/ticket.ts — one kitchen or bar ticket (PRINT TICKET RULE): drawn as a picture, then sent as ESC/POS
// raster bytes, so Arabic, Kurdish and Syriac dish names print joined and right to left on any ESC/POS receipt printer
// (owner, 2026-12-01: most printers cannot print joined Arabic letters as text). The ticket's own words are in Arabic, the
// app's default language; each dish shows its Arabic name, or the first name it has.
// Layout: where (Table 5 / Takeaway / Delivery) big, the time and who sent it, then each line "2 × name" with its note,
// customer number and, for a gift, where to serve it; a cancelled line never prints (the worker only marks it).
import { createCanvas, GlobalFonts } from "@napi-rs/canvas";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";

export type TicketLine = { id: number; product: Record<string, string> | null; quantity: number | string; note: string | null;
  customer_number: number | null; gift_place: number | null; waiter: string | null; cancelled: boolean; created_at: string };
export type Ticket = { place: number | null; order_type: string; lines: TicketLine[] };

const WORDS = { table: "طاولة", takeaway: "سفري", delivery: "توصيل", note: "ملاحظة", customer: "زبون", gift: "هدية لطاولة", by: "من" };

let fontsReady = false;
/** Noto Sans, Noto Sans Arabic and Noto Sans Syriac as one family, so every script on a ticket has its letters. */
function fonts() {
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
const qty = (q: number | string) => { const n = Number(q); return Number.isInteger(n) ? String(n) : String(Number(n.toFixed(3))); };
const hhmm = (iso: string, zone: string | undefined) => new Date(iso).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: zone });

/** Wraps text to the width, word by word (a long note never runs off the paper). */
function wrap(g: { measureText(t: string): { width: number } }, text: string, width: number): string[] {
  const out: string[] = [];
  let line = "";
  for (const word of text.split(/\s+/).filter(Boolean)) {
    const next = line ? `${line} ${word}` : word;
    if (g.measureText(next).width <= width || !line) line = next; else { out.push(line); line = word; }
  }
  if (line) out.push(line);
  return out;
}

/** The ticket as a black-and-white picture, `width` dots wide (576 for 80 mm paper, 384 for 58 mm). */
export function drawTicket(t: Ticket, opts: { width?: number; zone?: string } = {}): { width: number; height: number; dots: Uint8Array } {
  fonts();
  const width = opts.width ?? 576, pad = 12, inner = width - pad * 2, zone = opts.zone;   // none: this PC's own time zone
  const lines = t.lines.filter((l) => !l.cancelled);
  // measure on a tall canvas first, then copy the used part
  const canvas = createCanvas(width, 4000), g = canvas.getContext("2d");
  g.fillStyle = "#fff"; g.fillRect(0, 0, width, 4000); g.fillStyle = "#000";
  g.direction = "rtl"; g.textAlign = "right";
  let y = pad;
  const put = (text: string, size: number, bold = true) => {
    g.font = `${bold ? "bold " : ""}${size}px Ticket`;
    for (const part of wrap(g, text, inner)) { y += size * 1.25; g.fillText(part, width - pad, y); }
  };
  put(t.place !== null ? `${WORDS.table} ${t.place}` : t.order_type === "delivery" ? WORDS.delivery : WORDS.takeaway, 48);
  const first = lines[0];
  if (first) put(`${hhmm(first.created_at, zone)}${first.waiter ? ` · ${WORDS.by} ${first.waiter}` : ""}`, 24, false);
  y += 10; g.fillRect(pad, y, inner, 3); y += 6;
  for (const l of lines) {
    put(`${qty(l.quantity)} × ${dishName(l.product)}`, 36);
    if (l.customer_number !== null) put(`${WORDS.customer} ${l.customer_number}`, 24, false);
    if (l.gift_place !== null) put(`${WORDS.gift} ${l.gift_place}`, 26);
    if (l.note?.trim()) put(`${WORDS.note}: ${l.note.trim()}`, 28, false);
    y += 8;
  }
  const height = Math.ceil(y + pad);
  const data = g.getImageData(0, 0, width, height).data;
  const dots = new Uint8Array(width * height);
  for (let i = 0; i < width * height; i++) dots[i] = data[i * 4] < 128 ? 1 : 0;   // dark enough: a printed dot
  return { width, height, dots };
}

/** ESC/POS: reset, the picture as one raster block (GS v 0), feed, cut. */
export function escpos(img: { width: number; height: number; dots: Uint8Array }): Buffer {
  const bytesPerRow = Math.ceil(img.width / 8);
  const raster = Buffer.alloc(bytesPerRow * img.height);
  for (let y = 0; y < img.height; y++) for (let x = 0; x < img.width; x++) {
    if (img.dots[y * img.width + x]) raster[y * bytesPerRow + (x >> 3)] |= 0x80 >> (x & 7);
  }
  const head = Buffer.from([0x1b, 0x40, 0x1d, 0x76, 0x30, 0x00, bytesPerRow & 0xff, bytesPerRow >> 8, img.height & 0xff, img.height >> 8]);
  const tail = Buffer.from([0x1b, 0x64, 0x04, 0x1d, 0x56, 0x42, 0x00]);   // feed 4 lines, then a partial cut
  return Buffer.concat([head, raster, tail]);
}
