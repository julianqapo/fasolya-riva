// shared/ui/photo-edit.ts — the photo editor's maths (owner, 2026-12-13): a menu photo is turned, flipped, cropped to the
// square customers see it in (apps/customer/app/menu.module.css: aspect-ratio 1), zoomed, and given a look and light,
// colour and contrast, all in the browser before it is saved; a customer's own photo the same way. One matrix places the
// photo both in the window's preview (a CSS transform) and on the canvas that is saved, so what is saved is exactly what
// was shown. Used by the shared PhotoEditor, the Menu page (apps/staff/app/(shared)/menu/menu.photos.ts) and Account
// (apps/customer/app/account/account.logic.ts). Then canvasToWebp makes it small (IMAGE SYNC RULE).
import { canvasToWebp, fitSize } from "./to-webp.ts";

/** The looks offered, each a CSS filter (the canvas takes the same words, so preview and saved photo match). */
export const LOOKS = {
  original: "",
  warm: "sepia(0.25) saturate(1.2) hue-rotate(-8deg)",
  cool: "saturate(0.95) hue-rotate(12deg) brightness(1.03)",
  vivid: "saturate(1.45) contrast(1.08)",
  mono: "grayscale(1) contrast(1.1)",
  retro: "sepia(0.5) contrast(0.9) brightness(1.05) saturate(0.85)",
} as const;
export type Look = keyof typeof LOOKS;

/** turn: quarter turns clockwise; flip: mirrored left to right (after turning); zoom 1–4 (1: the largest square the
 *  photo holds); cx, cy: the square's centre as a share of the turned photo's width and height; light, contrast, color:
 *  0.5–1.5, 1 unchanged. */
export type PhotoEdit = { turn: 0 | 1 | 2 | 3; flip: boolean; zoom: number; cx: number; cy: number; light: number; contrast: number; color: number; look: Look };
export const NO_EDIT: PhotoEdit = { turn: 0, flip: false, zoom: 1, cx: 0.5, cy: 0.5, light: 1, contrast: 1, color: 1, look: "original" };
export const MAX_ZOOM = 4;

/** The photo's size once turned. */
export const turned = (w: number, h: number, turn: number) => (turn % 2 ? { W: h, H: w } : { W: w, H: h });
/** The crop square's side, in the photo's own pixels. */
export const side = (w: number, h: number, e: PhotoEdit) => { const { W, H } = turned(w, h, e.turn); return Math.min(W, H) / e.zoom; };
const clampTo = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

/** The edit kept inside the photo: zoom 1–4, the square never past an edge. */
export function clamp(w: number, h: number, e: PhotoEdit): PhotoEdit {
  const zoom = clampTo(e.zoom, 1, MAX_ZOOM);
  const { W, H } = turned(w, h, e.turn), S = Math.min(W, H) / zoom;
  return { ...e, zoom, cx: clampTo(e.cx, S / 2 / W, 1 - S / 2 / W), cy: clampTo(e.cy, S / 2 / H, 1 - S / 2 / H) };
}

/** A quarter turn (dir 1 clockwise, -1 the other way), keeping the same part of the photo in the square. */
export function turn(w: number, h: number, e: PhotoEdit, dir: 1 | -1): PhotoEdit {
  // the mirror comes after the turn, so on a mirrored photo the same turn on screen is the other way round in `turn`
  const step = e.flip ? -dir : dir;
  const t = (((e.turn + step) % 4) + 4) % 4 as PhotoEdit["turn"];
  return clamp(w, h, { ...e, turn: t, ...(dir === 1 ? { cx: 1 - e.cy, cy: e.cx } : { cx: e.cy, cy: 1 - e.cx }) });
}
export const flip = (w: number, h: number, e: PhotoEdit) => clamp(w, h, { ...e, flip: !e.flip, cx: 1 - e.cx });

/** The square moved by a drag of dx, dy screen pixels in a preview `view` pixels wide (the photo follows the finger). */
export function pan(w: number, h: number, e: PhotoEdit, dx: number, dy: number, view: number): PhotoEdit {
  const { W, H } = turned(w, h, e.turn), k = view / side(w, h, e);
  return clamp(w, h, { ...e, cx: e.cx - dx / k / W, cy: e.cy - dy / k / H });
}

/** [a, b, c, d, e, f] taking a pixel (u, v) of the photo as picked to its place in a square `out` pixels wide:
 *  x = a·u + c·v + e, y = b·u + d·v + f (the order of CSS matrix() and canvas setTransform). */
export function matrix(w: number, h: number, e: PhotoEdit, out: number): [number, number, number, number, number, number] {
  const { W, H } = turned(w, h, e.turn), S = side(w, h, e), k = out / S;
  const [cos, sin] = [[1, 0], [0, 1], [-1, 0], [0, -1]][e.turn];
  const fx = e.flip ? -1 : 1;
  // centre the photo, turn it, mirror it, move it into the turned photo, then to the square and its size
  const a = fx * cos * k, b = sin * k, c = -fx * sin * k, d = cos * k;
  const ox = W / 2 - (e.cx * W - S / 2), oy = H / 2 - (e.cy * H - S / 2);
  return [a, b, c, d, (ox - (a / k) * w / 2 - (c / k) * h / 2) * k, (oy - (b / k) * w / 2 - (d / k) * h / 2) * k];
}

/** The CSS filter of the look and the three sliders ("none" when nothing is changed). */
export function filterOf(e: PhotoEdit): string {
  const parts: string[] = [LOOKS[e.look]];
  if (e.light !== 1) parts.push(`brightness(${e.light})`);
  if (e.contrast !== 1) parts.push(`contrast(${e.contrast})`);
  if (e.color !== 1) parts.push(`saturate(${e.color})`);
  return parts.filter(Boolean).join(" ") || "none";
}

/** Whether this browser's canvas can apply a filter (Safari before 18 cannot): without it the looks and sliders are
 *  hidden, so nobody picks a colour that would not be saved. */
export function canFilter(): boolean {
  if (typeof document === "undefined") return false;
  const ctx = document.createElement("canvas").getContext("2d");
  if (!ctx || !("filter" in ctx)) return false;
  ctx.filter = "blur(1px)";
  return ctx.filter === "blur(1px)";
}

/** The square's size when saved: its own pixels, at most 1280 (never made bigger). */
export const outSize = (w: number, h: number, e: PhotoEdit) => fitSize(Math.round(side(w, h, e)), 1).w;

/** The edited photo as WebP, the size the menu needs. Throws IMAGE_UNREADABLE (not a picture, or no WebP) and IMAGE_TOO_BIG (canvasToWebp). */
export async function renderEdit(file: Blob, e: PhotoEdit): Promise<Blob> {
  let bitmap: ImageBitmap;
  try { bitmap = await createImageBitmap(file); } catch { throw Object.assign(new Error("not a picture"), { code: "IMAGE_UNREADABLE" }); }
  const out = outSize(bitmap.width, bitmap.height, e);
  const canvas = document.createElement("canvas");
  canvas.width = out; canvas.height = out;
  const ctx = canvas.getContext("2d")!;
  if (canFilter()) ctx.filter = filterOf(e);
  ctx.setTransform(...matrix(bitmap.width, bitmap.height, e, out));
  ctx.drawImage(bitmap, 0, 0);
  bitmap.close();
  return canvasToWebp(canvas);
}
