// shop-pc/server/src/photos.int.test.ts — a hybrid business's photos on its shop PC (photos.ts, IMAGE SYNC RULE), against the
// development shop PC database (fasolya_dev, scripts/dev-setup.sh: Riva and Adam with the same ids) and a pretend cloud.
// The tablet's side goes through the staff app's own storage client (supabase-js), so the PC answers exactly what the app
// sends. Runs only when FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL are set; skipped otherwise.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import { randomBytes, randomUUID } from "node:crypto";
import { existsSync, mkdtempSync, rmSync, utimesSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import pg from "pg";
import { createClient } from "@supabase/supabase-js";
import { openDatabase, type Database } from "./db.ts";
import { readCatalog } from "./schema.ts";
import { createHandler } from "./server.ts";
import { claimsFor } from "../../../cloud/functions/staff-login/login.ts";
import { signJwt } from "./jwt.ts";
import { createPhotoLinks, createPhotoStore, startPhotoWorker, type PhotoStore } from "./photos.ts";
import type { Cloud } from "./cloud.ts";

const DB_URL = process.env.FASOLYA_DEV_DB_URL, ADMIN_URL = process.env.FASOLYA_DEV_ADMIN_URL;
const skip = !DB_URL || !ADMIN_URL ? "set FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL (scripts/dev-setup.sh)" : false;
const KEY = "test-local-key-".padEnd(48, "x");
let db: Database, server: Server, base = "", admin: pg.Client, dir = "", store: PhotoStore;
let owner = "", adam = "", waiter = "";

/** A small file that is a real WebP to the PC's check ("RIFF", size, "WEBP"). */
const webp = () => { const body = Buffer.concat([Buffer.from("WEBPVP8 "), randomBytes(200)]); const h = Buffer.alloc(8);
  h.write("RIFF", 0, "latin1"); h.writeUInt32LE(body.length, 4); return Buffer.concat([h, body]); };
const tablet = (token: string) => createClient(base, "shop-pc", { accessToken: async () => token }).storage.from("products");
const rpc = async (name: string, body: object, token: string) => fetch(`${base}/rest/v1/rpc/${name}`, { method: "POST",
  headers: { "content-type": "application/json", authorization: `Bearer ${token}` }, body: JSON.stringify(body) });
const addPhoto = async () => (await (await rpc("add_product_image", { p_id_product: 1001, p_is_main: false }, owner)).json()) as { id: number; cloud_path: string };
const row = async (id: number) => (await admin.query("SELECT local_path, is_uploaded FROM public.product_img WHERE id_business = 1 AND id = $1", [id])).rows[0];
const sent = (id: number) => admin.query("UPDATE public.sync_queue SET status = 'completed', completed_at = now() WHERE id_business = 1 AND table_name = 'product_img' AND record_id = $1", [id]);

before(async () => {
  if (skip) return;
  db = openDatabase(DB_URL!);
  admin = new pg.Client({ connectionString: ADMIN_URL });
  await admin.connect();
  await admin.query("DELETE FROM public.product_img WHERE id_business IN (1, 2)");   // earlier runs' photos (at most 3 per product)
  dir = mkdtempSync(join(tmpdir(), "fasolya-photos-"));
  store = createPhotoStore(dir);
  const catalog = await readCatalog(db.catalog);
  server = createServer(createHandler({ db, catalog, key: KEY, identity: () => ({ slug: "riva", type: "restaurant", ready: true }), appDir: "/nonexistent",
    photos: { store, links: createPhotoLinks() } }));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  const sign = async (b: number) => signJwt(claimsFor(b, Number((await admin.query("SELECT id FROM public.staff WHERE id_business = $1 AND is_admin", [b])).rows[0].id),
    Math.floor(Date.now() / 1000), randomUUID()), KEY);
  owner = await sign(1); adam = await sign(2);
  waiter = (await (await fetch(`${base}/functions/v1/staff-login`, { method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ slug: "riva", username: "waiter", password: "Waiter#2026" }) })).json()).token;
});
after(async () => {
  if (skip) return;
  await admin.query("DELETE FROM public.product_img WHERE id_business IN (1, 2)");
  server.close(); await db.close(); await admin.end(); rmSync(dir, { recursive: true, force: true });
});

test("a photo added on a tablet: kept here, its file arrived, shown with a link to this business only", { skip }, async () => {
  const p = await addPhoto();
  const file = webp();
  const up = await tablet(owner).upload(p.cloud_path, new Blob([new Uint8Array(file)], { type: "image/webp" }), { contentType: "image/webp", upsert: true });
  assert.equal(up.error, null, "the app's own upload");
  assert.deepEqual(store.read(p.cloud_path), file, "kept here as it came");
  const marked = await rpc("mark_product_image_uploaded", { p_id_product_img: p.id }, owner);
  assert.deepEqual(await marked.json(), { id: p.id }, "the app's next step answered by the PC: the file is here");
  assert.equal((await row(p.id)).is_uploaded, false, "not uploaded: the cloud has not got it yet");
  const links = await tablet(owner).createSignedUrls([p.cloud_path, "2/products/1001/1.webp"], 3600);
  assert.ok(links.data?.[0].signedUrl, "a link for its own photo");
  assert.equal(links.data?.[1].signedUrl, null, "none for Adam's folder");
  const shown = await fetch(links.data![0].signedUrl!);
  assert.equal(shown.status, 200);
  assert.equal(shown.headers.get("content-type"), "image/webp");
  assert.deepEqual(Buffer.from(await shown.arrayBuffer()), file, "the tablet sees it, no internet needed");
  const forged = links.data![0].signedUrl!.replace(/token=[^&]+/, "token=1." + "A".repeat(43));
  assert.equal((await fetch(forged)).status, 400, "a made-up link shows nothing");
  assert.equal((await fetch(links.data![0].signedUrl!.replace(`/${p.id}.webp`, `/${p.id + 1}.webp`))).status, 400, "a link is for its own photo only");
  await admin.query("DELETE FROM public.product_img WHERE id_business = 1 AND id = $1", [p.id]);
});

test("refused: a login that may not add photos, another business, no login, not a WebP, a path not built by the database, a sent photo", { skip }, async () => {
  const p = await addPhoto();
  const blob = (b: Buffer) => new Blob([new Uint8Array(b)], { type: "image/webp" });
  assert.notEqual((await tablet(waiter).upload(p.cloud_path, blob(webp()), { upsert: true })).error, null, "a waiter without manage_menu");
  assert.equal(store.has(p.cloud_path), false, "nothing kept");
  // Adam's owner: Riva's folder is not his; his own folder with Riva's photo number holds no photo of his
  assert.notEqual((await tablet(adam).upload(p.cloud_path, blob(webp()), { upsert: true })).error, null, "another business's owner");
  assert.notEqual((await tablet(adam).upload(p.cloud_path.replace(/^1\//, "2/"), blob(webp()), { upsert: true })).error, null, "Riva's photo id in Adam's folder");
  assert.equal(store.has(p.cloud_path.replace(/^1\//, "2/")), false);
  assert.equal((await fetch(`${base}/storage/v1/object/products/${p.cloud_path}`, { method: "POST", body: new Blob([new Uint8Array(webp())]) })).status, 401, "no login");   // a Blob: fetch reads the body again on a 401
  const html = Buffer.from("<html><script>alert(1)</script></html>");
  assert.notEqual((await tablet(owner).upload(p.cloud_path, blob(html), { upsert: true })).error, null, "a page posing as a photo");
  assert.notEqual((await tablet(owner).upload(p.cloud_path, blob(Buffer.concat([webp(), randomBytes(1024 * 1024)])), { upsert: true })).error, null, "over 1 MB");
  assert.equal(store.has(p.cloud_path), false, "nothing kept");
  for (const bad of [`1/products/1001/../../../etc/${p.id}.webp`, `1/products/1001/${p.id}.svg`, "1/other/1001/1.webp"]) {
    const r = await fetch(`${base}/storage/v1/object/products/${bad}`, { method: "POST", headers: { authorization: `Bearer ${owner}` }, body: new Uint8Array(webp()) });
    assert.ok(r.status >= 400, `refused: ${bad}`);
  }
  const notYet = await rpc("mark_product_image_uploaded", { p_id_product_img: p.id }, owner);
  assert.equal(JSON.parse((await notYet.json()).details).code, "NOT_FOUND", "no file yet: not arrived");
  // sent to the cloud: its file is never replaced here
  await admin.query("UPDATE public.product_img SET is_uploaded = true WHERE id_business = 1 AND id = $1", [p.id]);
  assert.notEqual((await tablet(owner).upload(p.cloud_path, blob(webp()), { upsert: true })).error, null, "a photo already sent");
  await admin.query("DELETE FROM public.product_img WHERE id_business = 1 AND id = $1", [p.id]);
});

test("removing: the file goes only once its photo row is gone, and only this business's", { skip }, async () => {
  const p = await addPhoto();
  await tablet(owner).upload(p.cloud_path, new Blob([new Uint8Array(webp())]), { upsert: true });
  assert.deepEqual((await tablet(owner).remove([p.cloud_path])).data, [], "the photo still exists: its file stays");
  assert.ok(store.has(p.cloud_path));
  assert.deepEqual((await tablet(adam).remove([p.cloud_path])).data, [], "Adam takes nothing of Riva's");
  await rpc("delete_product_image", { p_id_product_img: p.id }, owner);
  assert.deepEqual((await tablet(owner).remove([p.cloud_path])).data, [{ name: p.cloud_path }], "removed with its photo");
  assert.equal(store.has(p.cloud_path), false);
});

test("removing a file: staff with manage_menu may; a waiter without it, or a login switched off, removes nothing", { skip }, async () => {
  const p = await addPhoto(), kept = await addPhoto();
  const file = webp();
  await tablet(owner).upload(p.cloud_path, new Blob([new Uint8Array(webp())]), { upsert: true });
  await tablet(owner).upload(kept.cloud_path, new Blob([new Uint8Array(file)]), { upsert: true });
  const del = (token: string, paths: string[]) => fetch(`${base}/storage/v1/object/products`, { method: "DELETE",
    headers: { "content-type": "application/json", authorization: `Bearer ${token}` }, body: JSON.stringify({ prefixes: paths }) });
  // a menu manager, made the way the owner makes one: a new staff member, then the manage_menu permission
  const username = `menu${randomBytes(4).toString("hex")}`, password = `Menu#${randomBytes(6).toString("hex")}`;
  const made = await (await rpc("add_staff", { p_username: username, p_password: password }, owner)).json() as { id: number };
  const manageMenu = Number((await admin.query("SELECT id FROM public.access_list WHERE code = 'manage_menu'")).rows[0].id);
  assert.equal((await rpc("set_staff_permission", { p_id_staff: made.id, p_id_access_list: manageMenu, p_is_active: true }, owner)).status, 200);
  const manager = (await (await fetch(`${base}/functions/v1/staff-login`, { method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ slug: "riva", username, password }) })).json()).token as string;
  try {
    // a waiter without manage_menu: refused, even for a file whose photo is gone
    await rpc("delete_product_image", { p_id_product_img: p.id }, owner);
    assert.equal((await del(waiter, [p.cloud_path])).status, 403, "a waiter without manage_menu");
    assert.ok(store.has(p.cloud_path), "nothing removed");
    // the menu manager: a removed photo's file goes, a photo that still exists keeps its file
    const r = await del(manager, [p.cloud_path, kept.cloud_path]);
    assert.equal(r.status, 200);
    assert.deepEqual(await r.json(), [{ name: p.cloud_path }], "only the removed photo's file");
    assert.equal(store.has(p.cloud_path), false);
    // switched off by the owner while their login still lasts: RLS now shows that login no photo rows, so before the fix
    // every photo looked removed and its file was deleted
    assert.equal((await rpc("update_staff", { p_id_staff: made.id, p_username: username, p_password: null, p_is_active: false, p_is_deleted: false }, owner)).status, 200);
    assert.equal((await del(manager, [kept.cloud_path])).status, 401, "a switched-off login");
    assert.deepEqual(store.read(kept.cloud_path), file, "the photo's file is still here");
  } finally {
    await rpc("update_staff", { p_id_staff: made.id, p_username: username, p_password: null, p_is_active: false, p_is_deleted: true }, owner);
    await admin.query("DELETE FROM public.product_img WHERE id_business = 1 AND id = ANY($1::bigint[])", [[p.id, kept.id]]);
  }
});

test("the worker: sends a photo after its row, marks it; fetches what it lacks; marks a lost one; removes left files here and in the cloud", { skip }, async () => {
  let clock = Date.now();
  const puts: string[] = [], removed: string[][] = [];
  const cloudFiles = new Map<string, Buffer>();
  let during: (() => void) | null = null;   // happens once, while a photo is being sent
  const cloud = { putPhoto: async (path: string, b: Buffer) => { during?.(); during = null; puts.push(path); cloudFiles.set(path, b); },
    getPhoto: async (path: string) => cloudFiles.get(path) ?? null,
    removePhotos: async (paths: string[]) => { removed.push(paths); },
    rpc: async (name: string) => (name === "list_orphan_product_images" ? ["1/products/1001/888888.webp"] : null) } as unknown as Cloud;
  let rounds = 0;
  const worker = startPhotoWorker({ db, cloud, idBusiness: 1, store, sleepMs: 3_600_000, now: () => clock, log: () => undefined, onRound: () => { rounds++; } });
  // two rounds after now: at least one of them started after the change the test just made (a round already running when
  // woken does not see it)
  const round = async () => { const n = rounds; while (rounds < n + 2) { worker.wake(); await new Promise((r) => setTimeout(r, 10)); } };
  try {
    while (rounds === 0) await new Promise((r) => setTimeout(r, 20));
    assert.deepEqual(removed, [["1/products/1001/888888.webp"]], "the cloud's left files: removed at the first round");
    // a new photo: its row is still on its way, so its file waits
    const a = await addPhoto();
    store.write(a.cloud_path, webp());
    await round();
    assert.deepEqual(puts, [], "its row has not reached the cloud: the file waits");
    await sent(a.id);
    await round();
    assert.deepEqual(puts, [a.cloud_path], "sent once its row is there");
    assert.equal((await row(a.id)).is_uploaded, true, "and marked: customers see it once that reaches the cloud");
    await round();
    assert.deepEqual(puts, [a.cloud_path], "never sent twice");
    // a photo the cloud has and this PC lacks (a new PC): fetched
    const b = await addPhoto();
    await admin.query("UPDATE public.product_img SET is_uploaded = true WHERE id_business = 1 AND id = $1", [b.id]);
    cloudFiles.set(b.cloud_path, webp());
    await round();
    assert.deepEqual(store.read(b.cloud_path), cloudFiles.get(b.cloud_path), "fetched from the cloud");
    // a photo whose file never came: lost after 10 minutes, never before
    await admin.query("DELETE FROM public.product_img WHERE id_business = 1 AND id = $1", [b.id]);
    const c = await addPhoto();
    await sent(c.id);
    await round();
    clock += 9 * 60_000;
    await round();
    assert.notEqual((await row(c.id)).local_path, null, "9 minutes: maybe still on its way");
    clock += 2 * 60_000;
    await round();
    assert.equal((await row(c.id)).local_path, null, "11 minutes: lost (the Menu page says so, the move back to the cloud does not wait)");
    assert.equal((await admin.query("SELECT count(*)::int AS n FROM public.system_error_log WHERE id_business = 1 AND error_code = 'IMAGE_LOST' AND record_id = $1",
      [c.id])).rows[0].n, 1, "one IMAGE_LOST row for the developer");
    // a file with no photo row: removed once it is old; one just written is kept (its photo may be in the middle of Save)
    const left = "1/products/1001/777777.webp", fresh = "1/products/1001/777778.webp";
    store.write(left, webp()); store.write(fresh, webp());
    const old = (clock - 20 * 60_000) / 1000;
    utimesSync(join(dir, "products/1001/777777.webp"), old, old);
    utimesSync(join(dir, "products/1001/777778.webp"), clock / 1000, clock / 1000);
    // half-saved photos a power cut left: the old one goes, one being saved now stays
    const half = join(dir, "products/1001/777779.webp.0a1b2c3d.part"), saving = join(dir, "products/1001/777779.webp.4e5f6a7b.part");
    writeFileSync(half, "half"); writeFileSync(saving, "half");
    utimesSync(half, old, old); utimesSync(saving, clock / 1000, clock / 1000);
    await round();
    assert.equal(existsSync(half), false, "a half-saved photo: gone");
    assert.equal(existsSync(saving), true, "one being saved: kept");
    assert.equal(store.has(left), false, "a removed photo's file: gone");
    assert.equal(store.has(fresh), true, "a file just written: kept");
    assert.equal(store.has(a.cloud_path), true, "a photo's own file: kept");
    // weak internet: one round takes 15 minutes, and a photo added in its second minute is not among the rows it read
    const slow = await addPhoto();
    store.write(slow.cloud_path, webp());
    await sent(slow.id);
    const meanwhile = "1/products/1001/777780.webp";
    during = () => {
      store.write(meanwhile, webp());
      utimesSync(join(dir, "products/1001/777780.webp"), clock / 1000 + 60, clock / 1000 + 60);
      clock += 15 * 60_000;
    };
    const n = rounds;
    worker.wake();
    while (rounds === n || during) await new Promise((r) => setTimeout(r, 10));
    assert.equal(store.has(meanwhile), true, "a photo added during a long round: kept");
  } finally {
    await worker.stop();
  }
});

test("the photo progress: fetched of those to fetch and sent of those to send, a photo the cloud lacks never holds the bar, the last report ends it", { skip }, async () => {
  await admin.query("DELETE FROM public.product_img WHERE id_business = 1");
  // a new PC: three photos the cloud has (marked uploaded), one of them with no file there any more
  const add = async (product: number) => (await (await rpc("add_product_image", { p_id_product: product, p_is_main: false }, owner)).json()) as { id: number; cloud_path: string };
  const copied = [await add(1000), await add(1000), await add(1000)];
  await admin.query("UPDATE public.product_img SET is_uploaded = true WHERE id_business = 1 AND id = ANY($1)", [copied.map((c) => c.id)]);
  const cloudFiles = new Map(copied.slice(0, 2).map((c) => [c.cloud_path, webp()] as const));
  // and one new photo added here, to send
  const fresh = await add(1001);
  store.write(fresh.cloud_path, webp());
  await sent(fresh.id);
  const reports: { fetched: number; to_fetch: number; sent: number; to_send: number }[] = [];
  const cloud = { putPhoto: async () => undefined, getPhoto: async (p: string) => cloudFiles.get(p) ?? null, removePhotos: async () => undefined,
    rpc: async () => [] } as unknown as Cloud;
  let rounds = 0;
  const worker = startPhotoWorker({ db, cloud, idBusiness: 1, store, sleepMs: 3_600_000, log: () => undefined, onRound: () => { rounds++; },
    report: async (p) => { reports.push(p); } });
  try {
    while (rounds < 1) await new Promise((r) => setTimeout(r, 20));   // one round does it all
    assert.deepEqual(reports.at(-1), { fetched: 2, to_fetch: 2, sent: 1, to_send: 1 }, "the last report: all done (the card's bar ends)");
    assert.equal(worker.progress(), null, "nothing on the move any more: the setup page shows no bar");
    assert.ok(reports.every((r) => r.fetched <= r.to_fetch && r.sent <= r.to_send), "never more done than to do");
    assert.ok(store.has(copied[0].cloud_path) && store.has(copied[1].cloud_path), "both fetched");
    assert.equal(store.has(copied[2].cloud_path), false, "the one the cloud lacks: not here, and not counted");
  } finally {
    await worker.stop();
  }
});
