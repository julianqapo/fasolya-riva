// shared/ui/to-webp.ts — makes a photo the person picked small enough for the menu before it is uploaded (sql/RULES.md,
// IMAGE SYNC RULE: at most 1280px on its long side, WebP, aimed under 300 KB; the 'products' bucket refuses anything
// that is not WebP or is over 1 MB). Runs in the browser (a canvas); used by the Menu page (through its photo editor, photo-edit.ts) and the customer's Account photo.

/** The long side and the quality steps tried until the file is under the target. */
const MAX_SIDE = 1280;
const TARGET = 300 * 1024;
const LIMIT = 1024 * 1024;

/** The new size of a w×h photo whose long side is at most `max` (never made bigger). */
export function fitSize(w: number, h: number, max = MAX_SIDE) {
  const k = Math.min(1, max / Math.max(w, h));
  return { w: Math.max(1, Math.round(w * k)), h: Math.max(1, Math.round(h * k)) };
}

/** The photo as WebP of at most 1280px, lowering the quality until it is under 300 KB. Throws IMAGE_UNREADABLE for a
 *  file that is not a picture the browser can open, and IMAGE_TOO_BIG when it stays over the bucket's 1 MB. */
export async function toWebp(file: Blob): Promise<Blob> {
  let bitmap: ImageBitmap;
  try { bitmap = await createImageBitmap(file); } catch { throw Object.assign(new Error("not a picture"), { code: "IMAGE_UNREADABLE" }); }
  const { w, h } = fitSize(bitmap.width, bitmap.height);
  const canvas = document.createElement("canvas");
  canvas.width = w; canvas.height = h;
  canvas.getContext("2d")!.drawImage(bitmap, 0, 0, w, h);
  bitmap.close();
  return canvasToWebp(canvas);
}

/** A canvas already at its final size, as WebP, lowering the quality until it is under 300 KB (the photo editor draws
 *  its own canvas, photo-edit.ts). Same codes as toWebp. */
export async function canvasToWebp(canvas: HTMLCanvasElement): Promise<Blob> {
  let out: Blob | null = null;
  for (const q of [0.82, 0.7, 0.55, 0.4]) {
    out = await new Promise<Blob | null>((r) => canvas.toBlob(r, "image/webp", q));
    // a browser without WebP output (old Safari) answers PNG: the bucket would refuse it, so say so plainly
    if (!out || out.type !== "image/webp") throw Object.assign(new Error("no webp"), { code: "IMAGE_UNREADABLE" });
    if (out.size <= TARGET) return out;
  }
  if (out!.size > LIMIT) throw Object.assign(new Error("too big"), { code: "IMAGE_TOO_BIG" });
  return out!;
}
