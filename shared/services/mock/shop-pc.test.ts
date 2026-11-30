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
