// shared/services/supabase/menu.int.test.ts — the Menu service on real rows (NO DUMMY DATA RULE): Riva's owner builds a new
// section on the development shop PC database with a soup made in the kitchen and a bottled drink, prices them, gives the
// soup a cost, a description and photos, and takes it all away again, as the owner would; the database's rules answer
// (a request key counts once, a name in one language at least, the unit locks once there is a cost, a section is removed
// only when empty, at most 3 photos). Each run makes its own section and removes it. Skipped without the development
// database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { boughtProduct } from "./bought-product.int.ts";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseMenu } from "./menu.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import type { MenuDb, MenuProduct } from "../menu.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
let dev: DevServer, owner: MenuDb, waiter: MenuDb, adam: MenuDb;
let section = 0, soup = 0, drink = 0;
const product = async (id: number, db = owner) => (await db.load()).products.find((p) => p.id === id) as MenuProduct;
/** A photo as the phone sends it after shrinking: a small real WebP file. */
const photo = () => {
  const body = Buffer.concat([Buffer.from("WEBPVP8 "), randomBytes(200)]), head = Buffer.alloc(8);
  head.write("RIFF", 0, "latin1"); head.writeUInt32LE(body.length, 4);
  return new Blob([Buffer.concat([head, body])], { type: "image/webp" });
};

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  owner = supabaseMenu(await dev.owner(1), () => {}, true); // a shop PC: its photos wait there, never uploaded in this test
  waiter = supabaseMenu(await dev.waiter("riva"), () => {}, true);
  adam = supabaseMenu(await dev.owner(2), () => {}, true);
});
after(async () => { if (!skip) await dev.close(); });

test("a section and its products: saved once per tap, a name in one language is enough, owner only, Adam never sees them", { skip }, async () => {
  assert.equal(await code(owner.addSection(newRequestKey(), { en: " ", ar: "\t" })), "NAME_REQUIRED");
  assert.equal(await code(waiter.addSection(newRequestKey(), { en: "Soups" })), "NO_PERMISSION");
  const key = newRequestKey(), name = { en: `Soups ${Date.now()}` };
  section = await owner.addSection(key, name);
  assert.equal(await owner.addSection(key, name), section, "a Try again saves nothing twice");
  assert.equal(await code(owner.addSection(key, { en: "Other" })), "REQUEST_KEY_REUSED", "the same key for something else is refused");
  await owner.renameSection(section, { en: `Soups ${Date.now()}`, ku: "شۆربا" });
  assert.equal(await code(owner.addProduct(newRequestKey(), { idMenu: section, name: {}, unit: "portion" })), "NAME_REQUIRED");
  const soupKey = newRequestKey();
  soup = await owner.addProduct(soupKey, { idMenu: section, name: { en: "Lentil soup" }, unit: "portion" });
  assert.equal(await owner.addProduct(soupKey, { idMenu: section, name: { en: "Lentil soup" }, unit: "portion" }), soup);
  drink = (await boughtProduct(await dev.owner(1), section, { ar: "عصير" }, "piece")).id;   // bought: on a paper only (0357)
  assert.equal((await product(drink)).isPrepared, false);
  assert.equal((await product(soup)).isPrepared, true, "the Menu always adds a dish made here (MENU MAKES PREPARED RULE)");
  const s = await product(soup);
  assert.deepEqual([s.name.en, s.price, s.cost, s.locked], ["Lentil soup", null, null, false], "not sold until it has a price");
  assert.equal(await product(soup, adam), undefined);
});

test("prices and costs: 0 or more, a cost only for a kitchen dish, and a cost locks the unit and kind", { skip }, async () => {
  assert.equal(await code(owner.setPrice(soup, -1)), "NEGATIVE_VALUE");
  await owner.setPrice(soup, 4000);
  await owner.setPrice(drink, 0);   // free
  assert.equal(await code(owner.setCost(drink, 500)), "NOT_FOUND", "a drink sold from stock has no kitchen cost");
  assert.equal(await code(owner.setPrice(999999, 1)), "NOT_FOUND");
  assert.equal(await code(waiter.setPrice(soup, 1)), "NO_PERMISSION");
  // a price but no kitchen cost: not on sale, so the waiter's Bill never shows it (owner, 2026-12-13)
  assert.equal((await product(soup, waiter)).onSale, false, "a kitchen dish with no cost is not on the Bill");
  assert.equal((await product(drink, waiter)).onSale, false, "a drink with none in stock is not on the Bill");
  const why = async (id: number) => (await owner.list({ idMenu: section, search: "", sort: "name", descending: false, language: "en", offset: 0, onSale: null }))
    .rows.find((r) => r.id === id)?.reasons;
  assert.deepEqual([await why(soup), await why(drink)], [["no_cost"], ["no_stock"]], "Menu says why each is not on sale");
  const before = await product(soup);
  await owner.updateProduct(soup, { idMenu: section, name: before.name, unit: "tray", isPrepared: true, isActive: true });   // no cost yet: free to change
  await owner.setCost(soup, 1500);
  const s = await product(soup);
  assert.deepEqual([s.price, s.cost, s.unit, s.locked], [4000, 1500, "tray", true]);
  assert.equal((await product(soup, waiter)).onSale, true, "with its cost, the waiter's Bill shows it");
  const on = (onSale: boolean) => owner.list({ idMenu: section, search: "", sort: "name", descending: false, language: "en", offset: 0, onSale });
  assert.deepEqual([(await on(true)).rows.map((r) => r.id), (await on(false)).rows.map((r) => r.id)], [[soup], [drink]], "the filter, by the database");
  assert.equal(await code(owner.updateProduct(soup, { idMenu: section, name: s.name, unit: "portion", isPrepared: true, isActive: true })), "PRODUCT_LOCKED");
  await owner.updateProduct(soup, { idMenu: section, name: { en: "Red lentil soup" }, unit: "tray", isPrepared: true, isActive: false });
  assert.equal((await product(soup)).isActive, false, "other changes still work");
});

test("the Menu table: the database finds, sorts and counts a section's products", { skip }, async () => {
  const page = await owner.list({ idMenu: section, search: "", sort: "price", descending: true, language: "en", offset: 0, onSale: null });
  assert.equal(page.total, 2);
  assert.deepEqual(page.rows.map((r) => r.id), [soup, drink]);
  assert.equal(page.costsSeen, true);
  const found = await owner.list({ idMenu: null, search: "red lentil", sort: "name", descending: false, language: "en", offset: 0, onSale: null });
  assert.ok(found.rows.some((r) => r.id === soup));
  assert.equal(await code(waiter.list({ idMenu: section, search: "", sort: "cost", descending: false, language: "en", offset: 0, onSale: null })), "NO_PERMISSION");
  assert.equal((await owner.sections()).sections.find((x) => x.id === section)?.count, 2);
});

test("a description: trimmed, cleared by nothing, refused over 120 characters without saving", { skip }, async () => {
  await owner.setDescription(soup, { en: "  With lemon and cumin ", ar: "  " });
  assert.deepEqual((await product(soup)).description, { en: "With lemon and cumin" });
  assert.equal(await code(owner.setDescription(soup, { en: "x".repeat(121) })), "DESCRIPTION_TOO_LONG");
  assert.deepEqual((await product(soup)).description, { en: "With lemon and cumin" });
  await owner.setDescription(soup, null);
  assert.equal((await product(soup)).description, null);
});

test("photos: at most 3, the first is the main one, a removed one is gone", { skip }, async () => {
  for (let i = 0; i < 3; i++) await owner.addPhoto(soup, photo());
  assert.equal(await code(owner.addPhoto(soup, photo())), "MAX_IMAGES");
  const list = await owner.photos(soup);
  assert.deepEqual(list.map((p) => p.isMain), [true, false, false]);
  // the Bill's dish square: the main photo, for a waiter too (load)
  assert.equal((await product(soup, waiter)).photo, list[0].url);
  assert.ok(list.every((p) => p.url && !p.lost));
  await owner.removePhoto(list[1].id);
  assert.equal((await owner.photos(soup)).length, 2);
  assert.equal(await code(owner.removePhoto(list[1].id)), "NOT_FOUND", "a second tap on Remove");
  await owner.removePhoto(list[0].id);
  assert.equal((await product(soup)).photo, undefined, "a removed main photo leaves its square to the icon");
  assert.equal(await code(waiter.addPhoto(soup, photo())), "NO_PERMISSION");
});

test("removing: a section only when empty, a removed product is never brought back, nothing goes into a removed section", { skip }, async () => {
  const sec = (await owner.load()).sections.find((x) => x.id === section)!;
  assert.equal(await code(owner.removeSection(sec)), "SECTION_NOT_EMPTY");
  for (const p of await owner.photos(soup)) await owner.removePhoto(p.id);
  const s = await product(soup);
  await owner.removeProduct(s);
  await owner.removeProduct(await product(drink));
  assert.equal(await product(soup), undefined);
  assert.equal(await code(owner.updateProduct(soup, { idMenu: section, name: s.name, unit: s.unit, isPrepared: true, isActive: true })), "INVALID_VALUE");
  await owner.removeSection(sec);
  assert.equal((await owner.load()).sections.some((x) => x.id === section), false);
  assert.equal(await code(owner.addProduct(newRequestKey(), { idMenu: section, name: { en: "x" }, unit: "piece" })), "NOT_FOUND");
});

// The Bill's menu reads the batches past their expiry date beside the dishes; read as it should, it brings no expiredError, so
// the Bill shows no "could not be read" line (2026-12-15: a failed read no longer answers "nothing expired"; the failure itself
// is guarded in apps/staff/app/(restaurant)/bill/bill.expired.test.ts)
test("the menu read with its expired batches: no expiredError, for the owner and a waiter", { skip }, async () => {
  for (const db of [owner, waiter]) assert.equal((await db.load()).expiredError, undefined);
});
