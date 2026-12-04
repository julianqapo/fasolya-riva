// shop-pc/server/src/photos.test.ts — the photo folder and the photo links of a shop PC (photos.ts), without a database:
// only paths the database builds reach the folder, a file is written whole, a link shows only its own photo until it ends.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { createPhotoLinks, createPhotoStore, isWebp } from "./photos.ts";

const webp = Buffer.concat([Buffer.from("RIFF"), Buffer.from([4, 0, 0, 0]), Buffer.from("WEBPVP8 ")]);

test("the folder takes only the paths the database builds, written whole", () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-store-"));
  try {
    const s = createPhotoStore(dir);
    s.write("1/products/1001/5.webp", webp);
    assert.deepEqual(s.read("1/products/1001/5.webp"), webp);
    assert.equal(s.businessOf("1/products/1001/5.webp"), 1);
    assert.deepEqual(s.list().map((f) => f.local), ["products/1001/5.webp"]);
    assert.deepEqual(readdirSync(join(dir, "products/1001")), ["5.webp"], "no half-written file left beside it");
    for (const bad of ["1/products/1001/../../x.webp", "../products/1/2.webp", "1/products/1001/5.svg", "1/products/a/5.webp",
      "/1/products/1/2.webp", "1/products/1/2.webp/x", "x/products/1/2.webp"]) {
      assert.equal(s.businessOf(bad), null, bad);
      assert.equal(s.has(bad), false, bad);
      assert.throws(() => s.write(bad, webp), bad);
    }
    // a half-saved photo (the power went out): found, and only such a name beside a photo is removed
    const part = "products/1001/5.webp.0a1b2c3d.part", other = "products/1001/notes.txt";
    for (const f of [part, other]) writeFileSync(join(dir, f), "half");
    assert.ok(s.list().some((f) => f.local === part), "the clean-up finds it");
    for (const bad of [`1/${other}`, "1/products/1001/../../x.0a1b2c3d.part", "1/products/1001/notes.txt.0a1b2c3d.part"]) s.remove(bad);
    s.remove(`1/${part}`);
    assert.deepEqual(readdirSync(join(dir, "products/1001")).sort(), ["5.webp", "notes.txt"], "the half one is gone, the photo and anything else stay");
    rmSync(join(dir, other));
    s.remove("1/products/1001/5.webp");
    assert.equal(s.has("1/products/1001/5.webp"), false);
    s.write("1/products/7/8.webp", webp);
    s.clear();
    assert.deepEqual(s.list(), [], "emptied with the PC (TRYING HYBRID AGAIN)");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("a photo link shows its own photo only, until it ends", () => {
  let now = 1_000_000_000_000;
  const links = createPhotoLinks(() => now);
  const t = links.sign("1/products/1/2.webp", 3600);
  assert.equal(links.check("1/products/1/2.webp", t), true);
  assert.equal(links.check("1/products/1/3.webp", t), false, "another photo");
  assert.equal(links.check("1/products/1/2.webp", t.replace(/^\d+/, (e) => String(Number(e) + 99999))), false, "a later end written in");
  assert.equal(links.check("1/products/1/2.webp", "garbage"), false);
  assert.equal(createPhotoLinks(() => now).check("1/products/1/2.webp", t), false, "another start of the program: links end");
  now += 3601_000;
  assert.equal(links.check("1/products/1/2.webp", t), false, "after an hour");
});

test("only a real WebP of 1 MB at most is a photo", () => {
  assert.equal(isWebp(webp), true);
  assert.equal(isWebp(Buffer.from("<svg onload=alert(1)>")), false);
  assert.equal(isWebp(Buffer.concat([webp, Buffer.alloc(1024 * 1024)])), false);
});
