// shared/ui/qr-image.ts — a QR code as a PNG image to save and print: the staff Menu page's Download (owner, 2026-12-11:
// the menu's QR printed for the tables or the window). The squares come from qr.ts, the same as the QrCode on screen, so the
// saved code is the one staff see. Always black on white with a quiet margin of 4 squares, whatever the app's theme: paper
// is white, and a camera reads dark squares on light best. Runs in the browser only (it draws on a canvas).

import { qrMatrix } from "./qr.ts";

/** The QR code's squares as rows of 0 and 1 with the quiet margin of 4 around them: what the image draws (tested in
 *  qr-image.test.ts without a browser). */
export function qrGrid(text: string): number[][] {
  const m = qrMatrix(text), n = m.length + 8;
  return Array.from({ length: n }, (_, y) => Array.from({ length: n }, (_, x) => (m[y - 4]?.[x - 4] ? 1 : 0)));
}

/** The PNG of a text's QR code, each square `square` pixels wide. Why 16: about 800 pixels for a shop's link, sharp when
 *  printed up to the size of an A5 card. Fails (rejects) only when the browser cannot draw it. */
export function qrPng(text: string, square = 16): Promise<Blob> {
  const grid = qrGrid(text), size = grid.length * square;
  const canvas = document.createElement("canvas");
  canvas.width = size; canvas.height = size;
  const g = canvas.getContext("2d");
  if (!g) return Promise.reject(new Error("CANVAS_UNAVAILABLE"));
  g.fillStyle = "#ffffff";
  g.fillRect(0, 0, size, size);
  g.fillStyle = "#000000";
  grid.forEach((row, y) => row.forEach((on, x) => { if (on) g.fillRect(x * square, y * square, square, square); }));
  return new Promise((resolve, reject) => canvas.toBlob((b) => (b ? resolve(b) : reject(new Error("CANVAS_UNAVAILABLE"))), "image/png"));
}

/** Saves a file the person keeps (a download), named `name`. Works on a plain http page too (the shop PC's emergency page). */
export function saveFile(blob: Blob, name: string): void {
  const url = URL.createObjectURL(blob), a = document.createElement("a");
  a.href = url; a.download = name;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10_000);   // after the browser has taken it
}
