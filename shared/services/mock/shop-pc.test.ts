// shared/services/mock/shop-pc.test.ts — the pretend shop PC answers like the real one: a wrong password asks nothing, the
// PC waits until the owner approves exactly it, approving and switching need a fresh email login, and switching needs the
// owner's POS login and an approved PC.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockShopPc } from "./shop-pc.ts";
import { DbError } from "../errors.ts";

const code = async (p: Promise<unknown>) => { try { await p; return "ok"; } catch (e) { return e instanceof DbError ? e.code : String(e); } };

test("ask, wait, approve exactly the PC shown, then switch", async () => {
  const pc = mockShopPc({ delayMs: 0 });
  assert.equal(await code(pc.ask("riva", "ali", "wrong")), "WRONG_LOGIN");
  assert.equal((await pc.ask("Riva", "Ali", "Right#2026")).stage, "waiting");
  const card = await pc.status();
  assert.equal(card.pending?.requestedBy, "ali");
  assert.equal(await code(pc.approve("another-pc")), "SERVER_NOT_PENDING");
  await pc.approve(card.pending!.id);
  assert.equal((await pc.setupStatus()).stage, "approved");
  await pc.switchToShopPc();
  assert.equal((await pc.status()).switchRequestedTo, "hybrid");
  assert.equal((await pc.setupStatus()).stage, "preparing");
});

test("no fresh email login, no approval; a rejected PC may ask again", async () => {
  const stale = mockShopPc({ delayMs: 0, fresh: false });
  await stale.ask("riva", "ali", "Right#2026");
  assert.equal(await code(stale.approve((await stale.status()).pending!.id)), "REAUTH_NEEDED");
  await stale.reject();
  assert.equal((await stale.setupStatus()).stage, "request_gone");
  assert.equal((await stale.startOver()).stage, "unpaired");
  assert.equal(await code(stale.switchToShopPc()), "REAUTH_NEEDED");
});

test("moving back to the cloud: only a business on its shop PC, with a fresh email login", async () => {
  assert.equal(await code(mockShopPc({ delayMs: 0 }).moveToCloud()), "INVALID_VALUE", "a business on the cloud has nothing to move");
  assert.equal(await code(mockShopPc({ delayMs: 0, hybrid: true, fresh: false }).moveToCloud()), "REAUTH_NEEDED");
  const pc = mockShopPc({ delayMs: 0, hybrid: true });
  await pc.moveToCloud();
  const card = await pc.status();
  assert.equal(card.switchRequestedTo, "cloud");
  assert.deepEqual(card.move, { sent: 0, toSend: 40 }, "the card follows the move");
  assert.equal((await pc.setupStatus()).move?.stage, "moving", "and so does the shop PC's own screen");
  assert.equal(await code(pc.moveToCloud()), "INVALID_VALUE", "asked once");
});

test("the list of changes never sent exists only on a switched-off PC", async () => {
  assert.equal(await code(mockShopPc({ delayMs: 0 }).unsentChanges()), "INVALID_VALUE");
});

test("starting a switched-off PC again: only the owner, and only once told about the changes never sent", async () => {
  assert.equal(await code(mockShopPc({ delayMs: 0 }).startAgain("owner", "Right#2026", true)), "INVALID_VALUE", "a PC still working");
  const pc = mockShopPc({ delayMs: 0, switchedOff: 3 });
  assert.equal(await code(pc.startAgain("owner", "wrong", true)), "WRONG_LOGIN");
  assert.equal(await code(pc.startAgain("ali", "Right#2026", true)), "OWNER_ONLY");
  assert.equal(await code(pc.startAgain("owner", "Right#2026", false)), "UNSENT_CHANGES");
  assert.equal((await pc.startAgain("owner", "Right#2026", true)).stage, "waiting", "emptied, it asks again");
});
