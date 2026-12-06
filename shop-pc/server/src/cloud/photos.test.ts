// shop-pc/server/src/cloud/photos.test.ts — the photo folder of a shop PC (photos.ts) and its photos' public addresses (server.ts),
// without a database: only paths the database builds reach the folder, a file is written whole, and a photo shows at its
// public address with no login and no link that ends, also after the program started again.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { Readable } from "node:stream";
import { createPhotoStore, isWebp } from "./photos.ts";
import { createHandler } from "../tablets/server.ts";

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

// before, the tablets saw photos through links this PC signed with a key made at each start, so every link a tablet held
// stopped at a restart. Example: the owner taps Update now at 8 pm; the dishes a waiter scrolled to afterwards showed no photo
test("a photo at its public address: no login, no link that ends, the same after the program started again", async () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-public-"));
  try {
    const store = createPhotoStore(dir);
    store.write("1/products/1001/5.webp", webp);
    const make = (cloud?: boolean) => createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent", photos: { store },
      identity: () => ({ slug: "riva", type: "restaurant", ready: true }),
      ...(cloud ? { cloud: { url: "https://cloud.example/", key: "pk", verify: () => null } } : {}) });
    const get = (h: ReturnType<typeof make>, url: string, method = "GET") => new Promise<{ status: number; headers: Record<string, unknown>; body: Buffer }>((resolve) => {
      const req = Object.assign(Readable.from([]), { method, url, headers: { host: "riva.local.fasolya.com" }, socket: { remoteAddress: "192.168.1.50" } });
      let status = 0, headers: Record<string, unknown> = {};
      const res = { headersSent: false, writeHead(s: number, h?: Record<string, unknown>) { status = s; headers = h ?? {}; return res; }, setHeader() { return res; },
        end(b?: Buffer | string) { resolve({ status, headers, body: Buffer.from(b ?? "") }); } };
      void h(req as never, res as never);
    });
    const at = "/storage/v1/object/public/products/1/products/1001/5.webp";
    const first = await get(make(), at);
    assert.deepEqual([first.status, first.headers["Content-Type"], first.headers["Cache-Control"]], [200, "image/webp", "public, max-age=3600"], "no login");
    assert.deepEqual(first.body, webp);
    assert.deepEqual((await get(make(), at)).body, webp, "the program started again: the same address still shows it");
    assert.deepEqual([(await get(make(), at, "HEAD")).status, (await get(make(), at, "HEAD")).body.length], [200, 0]);
    assert.deepEqual((await get(make(), "/storage/v1/object/sign/products/1/products/1001/5.webp?token=1.old")).body, webp,
      "a link an app on the version before holds, made before the restart");
    // not here yet (a new PC still fetching): the cloud's own public address; with no cloud set, not found
    const later = await get(make(true), "/storage/v1/object/public/products/1/products/1001/6.webp");
    assert.deepEqual([later.status, later.headers.Location], [302, "https://cloud.example/storage/v1/object/public/products/1/products/1001/6.webp"]);
    assert.equal((await get(make(), "/storage/v1/object/public/products/1/products/1001/6.webp")).status, 404);
    for (const bad of ["1/products/1001/../../../x.webp", "1/products/1001/5.svg", "..%2F..%2Fetc%2Fpasswd", "1/products/1001/5.webp%00"]) {
      const r = await get(make(true), `/storage/v1/object/public/products/${bad}`);
      assert.equal(r.status, 404, `${bad}: never a file outside the folder, never sent on`);
    }
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("only a real WebP of 1 MB at most is a photo", () => {
  assert.equal(isWebp(webp), true);
  assert.equal(isWebp(Buffer.from("<svg onload=alert(1)>")), false);
  assert.equal(isWebp(Buffer.concat([webp, Buffer.alloc(1024 * 1024)])), false);
});

// before, a product's folder that was gone or not a folder when the list reached it threw, and the worker's whole round failed and
// reached the developer as a fault. Here a file stands under a product's name, as a folder removed at that moment leaves nothing
test("listing the photos: a product folder that is gone or not a folder is skipped, the rest are listed", () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-photos-"));
  try {
    const s = createPhotoStore(dir);
    const webp = Buffer.concat([Buffer.from("RIFF"), Buffer.alloc(4), Buffer.from("WEBP"), Buffer.alloc(8)]);
    s.write("1/products/6/7.webp", webp);
    writeFileSync(join(dir, "products", "5"), "not a folder");
    assert.deepEqual(s.list().map((f) => f.local), ["products/6/7.webp"]);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});
