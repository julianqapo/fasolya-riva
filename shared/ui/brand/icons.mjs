// shared/ui/brand/icons.mjs — makes each app's icon files from the logo SVGs in this folder (ui-instructions.txt
// section 1, the logo lines). Run by make.py; never edit a written file by hand.
// Each app gets the same set, from its own logo: the brand (coffee beans) for the customer app and the website, and each business
// type's own logo for that type's folder in the staff app (public/types/<type>/, chosen by the address: vercel.json); the
// staff app's public/brand/ has the brand too, for a shop PC that does not know its business type yet.
//   icon.svg              the browser tab and inside the app (the install window): rounded corners
//   icon-192.png, -512    the installed app on a computer (manifest "any"): rounded, Chrome and Edge show it as drawn
//   icon-maskable-512.png Android's home screen (manifest "maskable"): a full square, Android cuts its own shape
//   apple-touch-icon.png  iPhone and iPad: a full square, iOS rounds it and fills see-through corners with black
//   badge.png             Android's status bar, for a notification: the logo's shape, white on see-through, 96px
//   favicon.ico           the first place a browser or an icon service looks (Google Password Manager's showed a grey globe
//                         for go.fasolya.com, whose /favicon.ico opened a page, owner 2026-12-12): rounded, 16, 32 and 48px
// Setup.exe for Windows has the brand too (shop-pc/installer/windows/; owner, 2026-12-22: "the shortcut icon was not my logo"):
//   fasolya.ico           Setup.exe itself, the desktop shortcut, Windows' list of apps: rounded, 16 to 256px
//   side.bmp              the panel beside the welcome and last pages; header.bmp, header-rtl.bmp: the top of the page between them
import { copyFileSync, existsSync, mkdirSync, readdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import sharp from "sharp";

const brand = join("shared", "ui", "brand");

/** An .ico file holding PNG pictures (every browser and Windows since Vista reads them): a 6-byte header, a 16-byte entry
 *  per picture (its size, then where its bytes start), then the PNGs one after another. */
function ico(pngs) {
  const head = Buffer.alloc(6 + 16 * pngs.length);
  head.writeUInt16LE(0, 0); head.writeUInt16LE(1, 2); head.writeUInt16LE(pngs.length, 4);   // reserved, 1 = icon, count
  let at = head.length;
  pngs.forEach(({ size, data }, i) => {
    const e = 6 + 16 * i;
    head.writeUInt8(size >= 256 ? 0 : size, e); head.writeUInt8(size >= 256 ? 0 : size, e + 1);   // width, height (0 = 256)
    head.writeUInt16LE(1, e + 4); head.writeUInt16LE(32, e + 6);   // planes, bits per pixel
    head.writeUInt32LE(data.length, e + 8); head.writeUInt32LE(at, e + 12);
    at += data.length;
  });
  return Buffer.concat([head, ...pngs.map((p) => p.data)]);
}

/** One picture as Windows' own programs store it (a DIB): 32-bit, from the bottom row up, then a mask of the see-through dots. */
function dib({ data, info: { width: w, height: h } }) {
  const maskRow = Math.ceil(w / 32) * 4, b = Buffer.alloc(40 + w * h * 4 + maskRow * h);
  b.writeUInt32LE(40, 0); b.writeInt32LE(w, 4); b.writeInt32LE(h * 2, 8); b.writeUInt16LE(1, 12); b.writeUInt16LE(32, 14);   // twice the height: the picture and its mask
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const from = ((h - 1 - y) * w + x) * 4, to = 40 + (y * w + x) * 4;
    b[to] = data[from + 2]; b[to + 1] = data[from + 1]; b[to + 2] = data[from]; b[to + 3] = data[from + 3];
    if (data[from + 3] === 0) b[40 + w * h * 4 + y * maskRow + (x >> 3)] |= 0x80 >> (x & 7);
  }
  return b;
}

/** A plain 24-bit .bmp in the old 40-byte format: the only one Setup's pages can show. */
function bmp({ data, info: { width: w, height: h, channels: c } }) {
  const row = Math.ceil((w * 3) / 4) * 4, b = Buffer.alloc(54 + row * h);
  b.write("BM", 0, "latin1"); b.writeUInt32LE(b.length, 2); b.writeUInt32LE(54, 10);
  b.writeUInt32LE(40, 14); b.writeInt32LE(w, 18); b.writeInt32LE(h, 22); b.writeUInt16LE(1, 26); b.writeUInt16LE(24, 28);
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const from = ((h - 1 - y) * w + x) * c, to = 54 + y * row + x * 3;
    b[to] = data[from + 2]; b[to + 1] = data[from + 1]; b[to + 2] = data[from];
  }
  return b;
}

/** Setup.exe's icon and pictures (shop-pc/installer/fasolya.nsi). No words in them: Setup's own words are in two languages. */
async function setupFor(logo, dir) {
  mkdirSync(dir, { recursive: true });
  const square = join(brand, `${logo}-light.svg`), rounded = join(brand, `${logo}-light-rounded.svg`);
  const at = (src, size) => sharp(src, { density: 300 }).resize(size, size);
  // the small ones as DIBs, 256 as a PNG: what every Windows program and Setup's own maker read
  writeFileSync(join(dir, "fasolya.ico"), ico(await Promise.all([16, 24, 32, 48, 64, 128, 256].map(async (size) =>
    ({ size, data: size === 256 ? await at(rounded, size).png().toBuffer() : dib(await at(rounded, size).ensureAlpha().raw().toBuffer({ resolveWithObject: true })) })))));
  const paper = "#F4EDE2";   // the logo's own background (make.py: COFFEE.w), so the beans lie on the panel itself
  const picture = async (width, height, background, size, src, left, top, name) => writeFileSync(join(dir, name),
    bmp(await sharp({ create: { width, height, channels: 3, background } }).composite([{ input: await at(src, size).png().toBuffer(), left, top }]).removeAlpha().raw().toBuffer({ resolveWithObject: true })));
  await picture(164, 314, paper, 148, square, 8, 83, "side.bmp");
  await picture(150, 57, "#FFFFFF", 41, rounded, 101, 8, "header.bmp");        // English: the logo at the right edge
  await picture(150, 57, "#FFFFFF", 41, rounded, 8, 8, "header-rtl.bmp");      // Arabic: at the left edge
  console.log(`${dir}: ${logo}`);
}

async function iconsFor(logo, dir) {
  const square = join(brand, `${logo}-light.svg`), rounded = join(brand, `${logo}-light-rounded.svg`);
  copyFileSync(rounded, join(dir, "icon.svg"));
  const png = (src, size, name) => sharp(src, { density: 300 }).resize(size, size).png().toFile(join(dir, name));
  await png(rounded, 192, "icon-192.png");
  await png(rounded, 512, "icon-512.png");
  await png(square, 512, "icon-maskable-512.png");
  await png(square, 180, "apple-touch-icon.png");
  await png(join(brand, `${logo}-badge.svg`), 96, "badge.png");
  const sizes = [16, 32, 48];
  writeFileSync(join(dir, "favicon.ico"), ico(await Promise.all(sizes.map(async (size) =>
    ({ size, data: await sharp(rounded, { density: 300 }).resize(size, size).png().toBuffer() })))));
  console.log(`${dir}: ${logo}`);
}

await setupFor("brand", join("shop-pc", "installer", "windows"));
await iconsFor("brand", join("apps", "customer", "public"));
// the product website (fasolya.com) shows the brand too (apps/website/public/: the browser tab and the shared AppLogo)
const website = join("apps", "website");
if (existsSync(website)) {
  mkdirSync(join(website, "public"), { recursive: true });
  await iconsFor("brand", join(website, "public"));
}
// the staff app's neutral icons (public/brand/): what a shop PC shows before it knows its business, or for a type whose
// folder is not built yet (shop-pc/server/src/tablets/static.ts). Why: it showed the restaurant's icons to a hotel's PC
mkdirSync(join("apps", "staff", "public", "brand"), { recursive: true });
await iconsFor("brand", join("apps", "staff", "public", "brand"));
// only the types already built have a folder; a new type gets its icons once its folder exists
const types = join("apps", "staff", "public", "types");
for (const type of readdirSync(types)) {
  if (!existsSync(join(brand, `${type}-light.svg`))) throw new Error(`no logo for the business type "${type}" in make.py`);
  await iconsFor(type, join(types, type));
}
