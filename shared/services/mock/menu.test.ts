// shared/services/mock/menu.test.ts — the pretend menu answers like the database functions do (create_product,
// update_product with its PRODUCT_LOCKED guard, set_product_price, set_product_prep_cost, the request key), so the Menu
// page is built against the real rules and a test can trust them.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockMenu } from "./menu.ts";
import { errorCode } from "../errors.ts";

const db = () => mockMenu({ delayMs: 0 });
const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("a product is added once per tap, even when the tap is sent again", async () => {
  const d = db();
  const input = { idMenu: 1, name: { en: "Soup" }, unit: "portion" as const, isPrepared: true };
  const a = await d.addProduct("key-1", input);
  assert.equal(await d.addProduct("key-1", input), a);                     // "Try again" after a lost reply
  assert.notEqual(await d.addProduct("key-2", input), a);                  // a new tap is a new product
  const soup = (await d.load()).products.find((p) => p.id === a)!;
  assert.deepEqual(soup.name, { en: "Soup", ar: "", syr: "", ku: "" });    // all four languages, as the database needs
  assert.equal(soup.price, null);                                          // not sold until it has a price
});

test("a section is removed only when empty, and nothing goes into a removed one (SECTION EMPTY RULE)", async () => {
  const d = db();
  const s = (await d.load()).sections[1];
  assert.equal(await code(d.removeSection(s)), "SECTION_NOT_EMPTY");       // Tea, Cola and Orange juice are in it
  for (const p of (await d.load()).products.filter((x) => x.idMenu === s.id)) await d.removeProduct(p);
  await d.removeSection(s);
  assert.ok(!(await d.load()).sections.some((x) => x.id === s.id));
  assert.equal(await code(d.addProduct("k", { idMenu: s.id, name: { en: "x" }, unit: "piece", isPrepared: true })), "NOT_FOUND");
  const hummus = (await d.load()).products.find((p) => p.id === 3)!;
  assert.equal(await code(d.updateProduct(3, { ...hummus, idMenu: s.id })), "NOT_FOUND");   // nor moved into it
});

test("a name says something in at least one language (NAME FILLED RULE)", async () => {
  const d = db();
  assert.equal(await code(d.addSection("s1", { en: " ", ar: "\t" })), "NAME_REQUIRED");
  assert.equal(await code(d.addProduct("p1", { idMenu: 1, name: {}, unit: "piece", isPrepared: true })), "NAME_REQUIRED");
  const kebab = (await d.load()).products.find((p) => p.id === 2)!;
  assert.equal(await code(d.updateProduct(2, { ...kebab, name: { en: "" } })), "NAME_REQUIRED");
  assert.equal(await code(d.addSection("s2", { ku: "خواردنەوە" })), "OK");   // one language is enough
});

test("unit and kind lock once a product has stock, a cost or a sale; other changes still work", async () => {
  const d = db();
  const { products } = await d.load();
  const chicken = products.find((p) => p.id === 1)!;   // has a cost and a sale
  assert.ok(chicken.locked);
  assert.equal(await code(d.updateProduct(1, { ...chicken, unit: "kg" })), "PRODUCT_LOCKED");
  assert.equal(await code(d.updateProduct(1, { ...chicken, isActive: false, name: { en: "Chicken" } })), "OK");
  const hummus = products.find((p) => p.id === 3)!;
  assert.ok(!hummus.locked);
  assert.equal(await code(d.updateProduct(3, { ...hummus, unit: "kg" })), "OK");
  await d.setCost(3, 1200);
  assert.ok((await d.load()).products.find((p) => p.id === 3)!.locked);   // a cost locks it from now on
});

test("prices and costs are 0 or more; only a kitchen dish has a cost; removed products are gone", async () => {
  const d = db();
  assert.equal(await code(d.setPrice(3, -1)), "NEGATIVE_VALUE");
  assert.equal(await code(d.setPrice(3, 0)), "OK");                        // 0 = free
  assert.equal(await code(d.setCost(6, 500)), "INVALID_VALUE");            // the cola can is sold from stock
  assert.equal(await code(d.setPrice(999, 1)), "NOT_FOUND");
  const tea = (await d.load()).products.find((p) => p.id === 5)!;
  await d.removeProduct(tea);
  assert.ok(!(await d.load()).products.some((p) => p.id === 5));
  assert.equal(await code(d.updateProduct(5, tea)), "INVALID_VALUE");     // never brought back
});

test("a product has at most 3 photos, the first is the main one, and a removed one is gone (MAX_IMAGES)", async () => {
  const d = db();
  const file = new Blob([new Uint8Array(10)], { type: "image/webp" });
  for (let i = 0; i < 3; i++) await d.addPhoto(3, file);
  assert.equal(await code(d.addPhoto(3, file)), "MAX_IMAGES");
  const list = await d.photos(3);
  assert.deepEqual(list.map((p) => p.isMain), [true, false, false]);
  await d.removePhoto(list[1].id);
  assert.equal((await d.photos(3)).length, 2);
  assert.equal(await code(d.removePhoto(list[1].id)), "NOT_FOUND");    // a second tap on Remove
  assert.equal(await code(d.addPhoto(999, file)), "NOT_FOUND");        // a product that does not exist
});

test("a description is saved trimmed, cleared by nothing, and refused over 120 characters (set_product_description)", async () => {
  const m = db();
  const row = async () => (await m.load()).products.find((p) => p.id === 3)!;
  await m.setDescription(3, { en: "Chickpeas and tahini", ar: "  " });
  assert.deepEqual((await row()).description, { en: "Chickpeas and tahini" });
  assert.equal(await code(m.setDescription(3, { en: "x".repeat(121) })), "DESCRIPTION_TOO_LONG");
  assert.deepEqual((await row()).description, { en: "Chickpeas and tahini" });   // the refused one saved nothing
  await m.setDescription(3, null);
  assert.equal((await row()).description, null);
  assert.equal(await code(m.setDescription(999, null)), "NOT_FOUND");
});
