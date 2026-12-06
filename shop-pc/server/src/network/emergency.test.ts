// shop-pc/server/src/network/emergency.test.ts — emergency mode's door (emergency.ts): open while the normal name does not answer
// this PC's address, "back" for 5 minutes once it does again, then shut; shut, its pages send staff to the normal https
// address and its calls are refused; open, it is the staff app. A name port another program holds is logged and tried again, never a crash. A door port busy at start opens at a later minute.
import { test } from "node:test";
import assert from "node:assert/strict";
import { nameWorks, nextState, startEmergency } from "./emergency.ts";
import { createSocket } from "node:dgram";
import { createServer } from "node:http";
import { promises as dns } from "node:dns";

test("open after 3 failed looks in a row; back for 5 minutes once it works again; then shut", () => {
  assert.equal(nextState("closed", 1, null, 0).state, "closed", "one answer the router dropped on a normal day: still shut");
  assert.equal(nextState("closed", 2, null, 0).state, "closed", "two in a row: still shut");
  let s = nextState("closed", 3, null, 0);
  assert.equal(s.state, "open", "the third in a row: an outage, open");
  s = nextState(s.state, 0, s.backSince, 1000);
  assert.deepEqual(s, { state: "back", backSince: 1000 }, "the name works again: not shut at once");
  assert.equal(nextState(s.state, 0, s.backSince, 1000 + 4 * 60_000).state, "back", "4 minutes later: still open for what is typed");
  assert.equal(nextState(s.state, 0, s.backSince, 1000 + 5 * 60_000).state, "closed", "5 minutes later: shut");
  assert.equal(nextState("back", 1, 1000, 2000).state, "open", "the name fails again while still open: open again");
  assert.equal(nextState("closed", 0, null, 0).state, "closed", "a normal day: shut");
});

test("a normal day: one failed look never opens the door, and a look that works starts the count again", async () => {
  // before: the first failed look opened the plain door, and with the 5 minutes after it stayed open 6 minutes
  const answers = [false, true, false, false, true, false, false, false];
  const said: string[] = [];
  const e = startEmergency({ slug: "riva", port: 0, mdns: false, address: () => "192.168.1.20", log: (m) => said.push(m), everyMs: 60_000,
    works: async () => answers.shift()!, handler: (_req, res) => res.end("app"), upgrade: () => undefined });
  await new Promise((r) => setTimeout(r, 50));   // the look at start: the first answer
  for (let i = 0; i < 6; i++) { assert.equal(e.status().state, "closed", `look ${i + 1}: shut`); await e.look(); }
  assert.equal(e.status().state, "closed", "look 7: two failed in a row, shut");
  await e.look();
  assert.equal(e.status().state, "open", "the third failed look in a row opens it");
  assert.ok(said.includes("riva.local.fasolya.com was not found (2 of 3 looks in a row before the door opens)"), said.join(" | "));
  await e.stop();
});

test("the name works only when the router answers this PC's own address", async () => {
  assert.equal(await nameWorks("riva.local.fasolya.com", "192.168.1.20", async () => ["192.168.1.20"]), true);
  assert.equal(await nameWorks("riva.local.fasolya.com", "192.168.1.20", async () => ["192.168.1.99"]), false, "another address (a router's block, an old record)");
  assert.equal(await nameWorks("riva.local.fasolya.com", "192.168.1.20", async () => { throw new Error("ENOTFOUND"); }), false, "no internet");
  assert.equal(await nameWorks("riva.local.fasolya.com", null, async () => ["192.168.1.20"]), false);
});

test("the shop's router is changed while the program runs: each look asks the one the PC uses now", async (t) => {
  const before = dns.getServers(), asked: string[][] = [];
  // the answer comes from whichever router is asked: only the PC's own one now, never the one remembered from the start
  t.mock.method(dns.Resolver.prototype, "resolve4", async function (this: InstanceType<typeof dns.Resolver>) {
    asked.push(this.getServers());
    if (this.getServers().includes("127.0.0.1:1")) throw new Error("ETIMEOUT");
    return ["192.168.0.20"];
  });
  dns.setServers(["127.0.0.1:1"]);   // the old router, as the program's shared lookup remembers it: nobody is there any more
  try {
    for (let i = 0; i < 2; i++) assert.equal(await nameWorks("riva.local.fasolya.com", "192.168.0.20"), true);
    assert.equal(asked.length, 2);
  } finally { dns.setServers(before); }
});

test("no address yet: the door stays shut, and opens once the card is known and the name fails", async () => {
  let ip: string | null = null;
  let looked = 0;
  const e = startEmergency({ slug: "riva", port: 0, mdns: false, address: () => ip, log: () => undefined, everyMs: 60_000,
    works: async () => { looked++; return false; }, handler: (_req, res) => res.end("app"), upgrade: () => undefined });
  await e.look();
  assert.equal(looked, 0, "the route is not known yet: not an outage");
  assert.equal(e.open(), false);
  ip = "192.168.1.20";
  for (let i = 0; i < 3; i++) await e.look();
  assert.equal(looked, 3, "a look with no address counted neither way");
  assert.equal(e.open(), true);
  await e.stop();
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
  await e.look();
  assert.equal(e.open(), false, "two failed looks: still shut");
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

test("the name port held by another program: logged, the program keeps running, and the name is announced once it is free", async () => {
  // another program holds the port to itself (no sharing), as some printer software does with 5353
  const other = createSocket({ type: "udp4", reuseAddr: false });
  await new Promise<void>((r) => other.bind(0, () => r()));
  const mdnsPort = other.address().port;
  const said: string[] = [];
  const e = startEmergency({ slug: "riva", port: 0, mdnsPort, address: () => "192.168.1.20", log: (m) => said.push(m), everyMs: 60_000,
    handler: () => undefined, upgrade: () => undefined, works: async () => true });
  await new Promise((r) => setTimeout(r, 2000));
  assert.ok(said.some((m) => m.startsWith("the name cannot be announced (tried again every minute)")), said.join(" | "));
  assert.ok(!said.some((m) => m.startsWith("announced as")), "never says it is announced when it is not");
  // the other program lets go: the next minute's look announces it
  await new Promise<void>((r) => other.close(() => r()));
  await e.look();
  for (let i = 0; i < 40 && !said.some((m) => m.startsWith("announced as")); i++) await new Promise((r) => setTimeout(r, 100));
  assert.ok(said.includes("announced as riva-fasolya.local"), said.join(" | "));
  await e.stop();
});

test("the door's port held by another program at start: logged, and the door opens at a later minute once it is free", async () => {
  // another program holds the door's port while the PC starts
  const other = createServer((_q, res) => res.end("another program"));
  await new Promise<void>((r) => other.listen(0, () => r()));   // every address, as the door listens
  const port = (other.address() as { port: number }).port;
  const said: string[] = [];
  const e = startEmergency({ slug: "riva", port, mdns: false, address: () => "192.168.1.20", log: (m) => said.push(m), everyMs: 60_000,
    handler: (_q, res) => res.end("the staff app"), upgrade: () => undefined, works: async () => false });
  try {
  for (let i = 0; i < 40 && !said.some((m) => m.startsWith("the door cannot open")); i++) await new Promise((r) => setTimeout(r, 25));
  assert.ok(said.some((m) => m.startsWith(`the door cannot open on port ${port} (tried again in a minute)`)), said.join(" | "));
  // the other program lets go: the next minute's look opens the door (before, it stayed shut until a restart)
  await new Promise<void>((r) => other.close(() => r()));
  await e.look();
  await e.look();   // the look at start and these two: 3 in a row, so it opens
  let text = "";
  for (let i = 0; i < 40 && text !== "the staff app"; i++) {
    text = await fetch(`http://127.0.0.1:${port}/floor/`).then((r) => r.text(), () => "");
    if (text !== "the staff app") await new Promise((r) => setTimeout(r, 25));
  }
  assert.equal(text, "the staff app", "open, and the internet is down: the staff app");
  } finally { other.close(); await e.stop(); }
});
