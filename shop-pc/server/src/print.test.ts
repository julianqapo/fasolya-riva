// shop-pc/server/src/print.test.ts — the print worker (print.ts, PRINT TICKET RULE) with pretend printers: one ticket per
// bill and per printer; lines marked only after every printer of their section took the ticket; a failed printer prints
// again later and never twice on the printer that already took it; a cancelled line is only marked; a line with no printer
// is never marked; the ticket's time is the business's, whatever this computer is set to.
import { test } from "node:test";
import assert from "node:assert/strict";
import { startPrinting } from "./print.ts";
import { drawTicket, escpos } from "./ticket.ts";
import { writeDevice } from "./printers.ts";
import { execFileSync } from "node:child_process";
import { closeSync, constants, mkdtempSync, openSync, rmSync } from "node:fs";
import { Socket } from "node:net";
import { join } from "node:path";
import { tmpdir } from "node:os";

const line = (id: number, printers: string[], over: object = {}) => ({ id, product: { ar: "شاورما" }, quantity: 1, note: null, customer_number: null,
  gift_place: null, waiter: "sara", cancelled: false, created_at: "2026-12-01T19:30:00Z", printers, ...over });

test("one ticket a printer; marked once every printer took it; a failed printer retries alone", async () => {
  let waiting = [{ id_reservation: 412, place: 5, order_type: "on_site",
    lines: [line(1, ["kitchen"]), line(2, ["kitchen", "bar"]), line(3, ["bar"]), line(4, [], {}), line(5, ["kitchen"], { cancelled: true })] }];
  const marked: number[][] = [], sent: string[] = [];
  let barWorks = false;
  const p = startPrinting({ zone: async () => null, sleepMs: 20, log: () => undefined,
    source: { jobs: async () => waiting, mark: async (ids) => { marked.push(ids); waiting = waiting.map((j) => ({ ...j, lines: j.lines.filter((l) => !ids.includes(l.id)) })); } },
    send: async (printer) => { if (printer === "bar" && !barWorks) throw new Error("paper out"); sent.push(printer); } });
  await new Promise((r) => setTimeout(r, 60));
  assert.deepEqual(marked[0]?.sort(), [1, 5], "the kitchen's own line, and the cancelled one; not the line the bar still owes");
  assert.equal(sent.filter((s) => s === "kitchen").length, 1, "one kitchen ticket");
  barWorks = true;
  await new Promise((r) => setTimeout(r, 80));
  await p.stop();
  assert.deepEqual(marked.flat().sort(), [1, 2, 3, 5], "the bar took it: its lines marked");
  assert.equal(sent.filter((s) => s === "kitchen").length, 1, "the kitchen never printed twice");
  assert.ok(!marked.flat().includes(4), "a line with no printer is never marked");
});

test("the move back to the cloud: a ticket printed while the business was locked is only marked on the cloud, never printed again", async () => {
  const job = { id_reservation: 412, place: 5, order_type: "on_site", lines: [line(1, ["kitchen"])] };
  const took = new Map<number, Set<string>>(), marked: number[][] = [];
  let sent = 0, cloudJobs = [job];
  const common = { took, zone: async () => null, sleepMs: 10, log: () => undefined, send: async () => { sent++; } };
  const local = startPrinting({ ...common, source: { jobs: async () => [job], mark: async () => { throw new Error("SYNC_LOCKDOWN"); } } });
  await new Promise((r) => setTimeout(r, 50));
  await local.stop();
  const cloud = startPrinting({ ...common, source: { jobs: async () => cloudJobs, mark: async (ids) => { marked.push(ids); cloudJobs = []; } } });
  await new Promise((r) => setTimeout(r, 50));
  await cloud.stop();
  assert.equal(sent, 1, "one ticket");
  assert.deepEqual(marked, [[1]], "marked on the cloud");
});

test("the ticket's time is the business's own, on a computer set to another country; not known yet, the ticket still prints", async () => {
  const before = process.env.TZ;
  process.env.TZ = "America/Los_Angeles";   // a mini-PC that came set to US time
  try {
    const job = { id_reservation: 412, place: 5, order_type: "on_site", lines: [line(1, ["kitchen"], { created_at: "2026-12-02T17:05:00Z" })] };
    const ticket = (zone?: string) => escpos(drawTicket(job, { zone }));
    assert.ok(!ticket("Asia/Baghdad").equals(ticket()), "20:05 in Baghdad is 09:05 on this computer: two different tickets");
    for (const [zone, want, why] of [[async () => "Asia/Baghdad", ticket("Asia/Baghdad"), "the business's time"],
      [async () => null, ticket(), "not known yet: the computer's own"], [async () => { throw new Error("no answer"); }, ticket(), "a failure never holds a ticket"]] as const) {
      const sent: Buffer[] = [];
      const p = startPrinting({ zone, sleepMs: 10_000, log: () => undefined, source: { jobs: async () => [job], mark: async () => undefined }, send: async (_p, b) => { sent.push(b); } });
      for (let i = 0; i < 100 && !sent.length; i++) await new Promise((r) => setTimeout(r, 10));
      await p.stop();
      assert.ok(sent[0]?.equals(want), why);
    }
  } finally { if (before === undefined) delete process.env.TZ; else process.env.TZ = before; }
});

test("a printer that fails slowly never holds back the others; it is not tried again in the same round", async () => {
  const waiting = [1, 2, 3].map((n) => ({ id_reservation: 400 + n, place: n, order_type: "on_site", lines: [line(n * 10, ["kitchen"]), line(n * 10 + 1, ["bar"])] }));
  const kitchenAt: number[] = [];
  let barTries = 0;
  const start = Date.now();
  const p = startPrinting({ zone: async () => null, sleepMs: 10_000, log: () => undefined, source: { jobs: async () => waiting, mark: async () => undefined },
    send: async (printer) => {
      if (printer === "bar") { barTries++; await new Promise((r) => setTimeout(r, 300)); throw new Error("paper out"); }
      kitchenAt.push(Date.now() - start);
    } });
  await new Promise((r) => setTimeout(r, 150));
  assert.equal(kitchenAt.length, 3, "the kitchen printed all three bills while the bar was still failing");
  assert.ok(kitchenAt.every((ms) => ms < 150));
  await new Promise((r) => setTimeout(r, 250));
  await p.stop();
  assert.equal(barTries, 1, "the bar failed once; its other tickets wait for the next round, not 10 seconds each");
});

test("a USB printer that takes nothing fails within its time, instead of waiting forever; one that reads gets every byte", async () => {
  // a named pipe stands in for /dev/usb/lp0: a reader that never reads is a printer out of paper
  const dir = mkdtempSync(join(tmpdir(), "fasolya-usb-"));
  const dev = join(dir, "lp0");
  execFileSync("mkfifo", [dev]);
  const bytes = Buffer.alloc(1024 * 1024, 0x41);   // more than the pipe holds
  try {
    const stuck = openSync(dev, constants.O_RDONLY | constants.O_NONBLOCK);
    const t0 = Date.now();
    await assert.rejects(writeDevice(dev, bytes, 300), /did not take the ticket/);
    assert.ok(Date.now() - t0 < 2000, "failed after its time, not never");
    closeSync(stuck);
    let got = 0;
    // a reader that keeps reading (a pipe with no writer reads as ended, so one more writer stays open meanwhile)
    const holder = openSync(dev, constants.O_RDWR);
    const reader = new Socket({ fd: openSync(dev, constants.O_RDONLY | constants.O_NONBLOCK), readable: true, writable: false });
    reader.on("data", (d: Buffer) => { got += d.length; });
    await writeDevice(dev, bytes, 5000);
    for (let i = 0; i < 100 && got < bytes.length; i++) await new Promise((r) => setTimeout(r, 20));
    reader.destroy(); closeSync(holder);
    assert.equal(got, bytes.length, "a working printer takes it all");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});
