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
