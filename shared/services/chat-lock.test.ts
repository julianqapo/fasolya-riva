// shared/services/chat-lock.test.ts — locking chats on the phone (CHAT ENCRYPTION RULE): only the two phones open a message,
// a third phone or a changed text opens nothing, and both phones show the same six pictures.
import { test } from "node:test";
import assert from "node:assert/strict";
import { lock, myKeys, open, publicText, safetyCode, type KeyStore } from "./chat-lock.ts";

/** A phone's key storage for the test: what IndexedDB keeps in a browser (no business data). */
const phone = (): KeyStore => { const m = new Map<string, CryptoKeyPair>(); return { get: async (n) => m.get(n) ?? null, put: async (n, p) => { m.set(n, p); } }; };

test("the two phones open the message; a third phone and the database cannot", async () => {
  const lana = await myKeys(phone(), "lana"), sara = await myKeys(phone(), "sara"), eve = await myKeys(phone(), "eve");
  const [L, S, E] = await Promise.all([publicText(lana), publicText(sara), publicText(eve)]);
  assert.match(L, /^B[A-Za-z0-9+/]{86}=$/, "the shape the database checks");
  const locked = await lock(lana, S, 7, "سلام from table 4");
  assert.ok(!locked.ciphertext.includes("table"), "the database holds no readable text");
  const saved = { ...locked, senderKey: L, receiverKey: S };
  assert.equal(await open(sara, S, 7, saved), "سلام from table 4");
  assert.equal(await open(lana, L, 7, saved), "سلام from table 4", "the sender reads their own message");
  assert.equal(await open(eve, E, 7, saved), null, "a phone that is neither");
  assert.equal(await open(eve, E, 7, { ...saved, receiverKey: E }), null, "a key swapped in afterwards opens nothing");
  assert.equal(await open(sara, S, 8, saved), null, "moved to another chat");
  const bad = locked.ciphertext.slice(0, -4) + (locked.ciphertext.endsWith("AAAA") ? "BBBB" : "AAAA");
  assert.equal(await open(sara, S, 7, { ...saved, ciphertext: bad }), null, "a changed text");
});

test("the same phone keeps its key; another device of the account makes its own", async () => {
  const store = phone();
  const a = await publicText(await myKeys(store, "lana")), b = await publicText(await myKeys(store, "lana"));
  assert.equal(a, b);
  assert.notEqual(a, await publicText(await myKeys(phone(), "lana")));
});

test("both phones show the same six pictures; another key shows others", async () => {
  const [L, S, E] = await Promise.all(["l", "s", "e"].map(async (n) => publicText(await myKeys(phone(), n))));
  const code = await safetyCode(L, S);
  assert.equal(code.length, 6);
  assert.deepEqual(await safetyCode(S, L), code, "whichever phone works it out");
  assert.notDeepEqual(await safetyCode(L, E), code);
});
