// shop-pc/server/src/emergency.test.ts — emergency mode's door (emergency.ts): open while the normal name does not answer
// this PC's address, "back" for 5 minutes once it does again, then shut; shut, its pages send staff to the normal https
// address and its calls are refused; open, it is the staff app.
import { test } from "node:test";
import assert from "node:assert/strict";
import { nameWorks, nextState, startEmergency } from "./emergency.ts";

test("open while the name fails; back for 5 minutes once it works again; then shut", () => {
  let s = nextState("closed", false, null, 0);
  assert.equal(s.state, "open");
  s = nextState(s.state, true, s.backSince, 1000);
  assert.deepEqual(s, { state: "back", backSince: 1000 }, "the name works again: not shut at once");
  assert.equal(nextState(s.state, true, s.backSince, 1000 + 4 * 60_000).state, "back", "4 minutes later: still open for what is typed");
  assert.equal(nextState(s.state, true, s.backSince, 1000 + 5 * 60_000).state, "closed", "5 minutes later: shut");
  assert.equal(nextState("back", false, 1000, 2000).state, "open", "the name fails again: open again");
  assert.equal(nextState("closed", true, null, 0).state, "closed", "a normal day: shut");
});

test("the name works only when the router answers this PC's own address", async () => {
  assert.equal(await nameWorks("riva.local.fasolya.com", "192.168.1.20", async () => ["192.168.1.20"]), true);
  assert.equal(await nameWorks("riva.local.fasolya.com", "192.168.1.20", async () => ["192.168.1.99"]), false, "another address (a router's block, an old record)");
  assert.equal(await nameWorks("riva.local.fasolya.com", "192.168.1.20", async () => { throw new Error("ENOTFOUND"); }), false, "no internet");
  assert.equal(await nameWorks("riva.local.fasolya.com", null, async () => ["192.168.1.20"]), false);
});

test("shut, the door sends pages to the normal address and refuses calls; open, it is the staff app", async () => {
  let works = true;
  const port = 20080 + Math.floor(Math.random() * 1000);
  const e = startEmergency({ slug: "riva", port, mdns: false, address: () => "192.168.1.20", log: () => undefined, everyMs: 60_000,
    works: async () => works, handler: (_req, res) => res.end("the staff app"), upgrade: () => undefined });
  await e.look();
  const page = await fetch(`http://127.0.0.1:${port}/floor/`, { redirect: "manual" });
  assert.equal(page.status, 302);
  assert.equal(page.headers.get("location"), "https://riva.local.fasolya.com/");
  const call = await fetch(`http://127.0.0.1:${port}/rest/v1/rpc/send_order`, { method: "POST" });
  assert.equal(call.status, 403);
  assert.equal((await call.json()).code, "EMERGENCY_CLOSED");
  assert.equal(e.open(), false);
  works = false;
  await e.look();
  assert.equal(e.open(), true);
  assert.equal(await (await fetch(`http://127.0.0.1:${port}/floor/`)).text(), "the staff app", "the internet is down: the app here");
  assert.deepEqual(e.status(), { name: "riva-fasolya.local", address: "192.168.1.20", state: "open" });
  works = true;
  await e.look();
  assert.equal(e.status().state, "back", "back: still the app, and the page says the internet is back");
  assert.equal(await (await fetch(`http://127.0.0.1:${port}/floor/`)).text(), "the staff app");
  await e.stop();
});
