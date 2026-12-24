// shop-pc/server/src/printing/print.test.ts — the print worker (print.ts, PRINT TICKET RULE) with pretend printers: one ticket per
// bill and per printer; lines marked only after every printer of their section took the ticket; a failed printer prints
// again later and never twice on the printer that already took it; a minute's pause asks nothing in between and loses no order; a cancelled line is only marked; a line with no printer
// is never marked; the ticket's time is the business's, whatever this computer is set to. And the printers themselves
// (printers.ts, PRINTER RULE): each ticket on its own printer and as wide as its paper, also after the printers changed or
// swapped their addresses; never on another one; garbage on the network is never a printer.
import { test } from "node:test";
import { createServer as createHttp } from "node:http";
import assert from "node:assert/strict";
import { startPrinting } from "./print.ts";
import { drawTicket, escpos } from "./ticket.ts";
import { ticketWords } from "../business-types/index.ts";
import { createHandler } from "../tablets/server.ts";
import { signJwt } from "../tablets/jwt.ts";
import { claimsFor } from "../../../../cloud/functions/staff-login/login.ts";
import { createPrinters, readModel, readNeighbourTable, printerSays, usbPrinters, writeAll, writeDevice } from "./printers.ts";
import { execFileSync } from "node:child_process";
import { closeSync, constants, mkdirSync, mkdtempSync, openSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { createServer, Socket, type Server } from "node:net";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { open as openFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";

// the tests of tickets alone: no bills printer
const noBills = { bills: async () => ({ printer: null, bills: [] }), markBill: async () => undefined };
const line = (id: number, names: string[], over: object = {}) => ({ id, product: { ar: "شاورما" }, quantity: 1, note: null, customer_number: null,
  gift_place: null, waiter: "sara", cancelled: false, created_at: "2026-12-01T19:30:00Z", printers: names.map((n) => ({ hardware_id: n, name: n, paper_mm: 80 })), ...over });

test("one ticket a printer; marked once every printer took it; a failed printer retries alone", async () => {
  let waiting = [{ id_reservation: 412, place: 5, order_type: "on_site",
    lines: [line(1, ["kitchen"]), line(2, ["kitchen", "bar"]), line(3, ["bar"]), line(4, [], {}), line(5, ["kitchen"], { cancelled: true })] }];
  const marked: number[][] = [], sent: string[] = [];
  let barWorks = false;
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 20, log: () => undefined,
    source: { ...noBills, jobs: async () => waiting, mark: async (ids) => { marked.push(ids); waiting = waiting.map((j) => ({ ...j, lines: j.lines.filter((l) => !ids.includes(l.id)) })); } },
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

// CANCEL TICKET RULE (0337): a dish cancelled after its ticket printed prints on a ticket of its own headed "Cancelled", never on
// the new dishes' ticket, then is marked; one with no printer left (the switch turned off while it waited) is only marked
test("a dish cancelled after it printed: its own \"Cancelled\" ticket, then marked; no printer left: only marked", async () => {
  let waiting = [{ id_reservation: 412, place: 5, order_type: "on_site",
    lines: [line(1, ["kitchen"]), line(2, ["kitchen"], { cancel_ticket: true }), line(3, [], { cancel_ticket: true })] }];
  const marked: number[] = [], sent: { printer: string; bytes: number }[] = [];
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 20, log: () => undefined,
    source: { ...noBills, jobs: async () => waiting, mark: async (ids) => { marked.push(...ids); waiting = waiting.map((j) => ({ ...j, lines: j.lines.filter((l) => !ids.includes(l.id)) })); } },
    send: async (printer, bytes) => { sent.push({ printer, bytes: bytes.length }); } });
  await new Promise((r) => setTimeout(r, 80));
  await p.stop();
  assert.equal(sent.filter((s) => s.printer === "kitchen").length, 2, "two kitchen tickets: the new dish, and the cancelled one apart");
  assert.deepEqual(marked.sort(), [1, 2, 3], "all three marked: the cancelled one once printed, the one with no printer at once");
  const plain = escpos(drawTicket({ place: 5, order_type: "on_site", lines: [line(2, ["kitchen"])] }, { words: ticketWords("restaurant") }));
  const headed = escpos(drawTicket({ place: 5, order_type: "on_site", lines: [line(2, ["kitchen"])], cancelled: true }, { words: ticketWords("restaurant") }));
  assert.ok(headed.length > plain.length, "the cancelled ticket is taller: its \"Cancelled\" title above the place");
  assert.equal(ticketWords("restaurant").cancelled, "ملغى", "in Arabic, the ticket's language");
});

// a PC that asks the cloud pauses a minute (lifecycle.ts); time is moved by the test, and `looks` counts the requests
test("a long pause: no request while all is well; a failed ticket, a lost answer or a long list goes on after 5 seconds; a wake is never missed", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = async () => { for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r)); };
  const pass = async (ms: number) => { t.mock.timers.tick(ms); await settled(); };
  const job = (id: number) => ({ id_reservation: id, place: 5, order_type: "on_site", lines: [line(id, ["kitchen"])] });
  let waiting: ReturnType<typeof job>[] = [], looks = 0, printed = 0, works = true, online = true, hold: Promise<void> | null = null;
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 60_000, log: () => undefined,
    source: { ...noBills, jobs: async () => { looks++; if (!online) throw new Error("fetch failed"); return [...waiting]; },
      mark: async (ids) => { waiting = waiting.filter((j) => !ids.includes(j.id_reservation)); } },
    send: async () => { if (!works) throw new Error("paper out"); if (hold) await hold; printed++; } });
  await settled();
  assert.equal(looks, 1, "at the start");
  await pass(59_000);
  assert.equal(looks, 1, "nothing asked for almost a minute");
  await pass(1_000);
  assert.equal(looks, 2, "once a minute, in case a message was lost");

  works = false; waiting = [job(1)]; p.wake(); await settled();
  assert.deepEqual([looks, printed], [3, 0], "woken: at once, and the paper is out");
  await pass(5_000);
  assert.equal(looks, 4, "tried again after 5 seconds, not a minute");
  works = true; await pass(5_000);
  assert.deepEqual([looks, printed, waiting.length], [5, 1, 0], "paper in: printed within 5 seconds");
  await pass(5_000);
  assert.equal(looks, 6, "one more look: each printer prints at most 20 tickets a round");
  await pass(50_000);
  assert.equal(looks, 6, "and quiet again");

  online = false; p.wake(); await settled();
  online = true; waiting = [job(2)]; await pass(5_000);
  assert.deepEqual([looks, printed], [8, 2], "no answer: asked again after 5 seconds");

  let release = () => {};
  hold = new Promise((r) => { release = r; });
  waiting = [job(3)]; p.wake(); await settled();
  waiting.push(job(4)); p.wake();                 // ordered while the kitchen's ticket is printing
  hold = null; release(); await settled();
  assert.deepEqual([printed, waiting.length], [4, 0], "printed right after it, not a minute later");
  await pass(5_000);
  const before = looks;
  await pass(59_000);
  assert.equal(looks, before, "then quiet again, never an endless loop");
  t.mock.timers.reset();
  await p.stop();
});

test("the move back to the cloud: a ticket printed while the business was locked is only marked on the cloud, never printed again", async () => {
  const job = { id_reservation: 412, place: 5, order_type: "on_site", lines: [line(1, ["kitchen"])] };
  const took = new Map<number, Set<string>>(), marked: number[][] = [];
  let sent = 0, cloudJobs = [job];
  const common = { took, zone: async () => null, type: () => "restaurant", sleepMs: 10, log: () => undefined, send: async () => { sent++; } };
  const local = startPrinting({ ...common, source: { ...noBills, jobs: async () => [job], mark: async () => { throw new Error("SYNC_LOCKDOWN"); } } });
  await new Promise((r) => setTimeout(r, 50));
  await local.stop();
  const cloud = startPrinting({ ...common, source: { ...noBills, jobs: async () => cloudJobs, mark: async (ids) => { marked.push(ids); cloudJobs = []; } } });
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
      const p = startPrinting({ zone, type: () => "restaurant", sleepMs: 10_000, log: () => undefined, source: { ...noBills, jobs: async () => [job], mark: async () => undefined }, send: async (_p, b) => { sent.push(b); } });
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
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 10_000, log: () => undefined, source: { ...noBills, jobs: async () => waiting, mark: async () => undefined },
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

test("a bill is marked as soon as its own printers took it, not once every printer is done; a slow mark never holds up the next ticket", async () => {
  const waiting = [1, 2, 3].map((n) => ({ id_reservation: 400 + n, place: n, order_type: "on_site", lines: [line(n, ["kitchen"])] }));
  waiting.push({ id_reservation: 404, place: 4, order_type: "on_site", lines: [line(4, ["bar"])] });
  const marked: number[] = [];
  let kitchen = 0, barFailed = false;
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 10_000, log: () => undefined,
    source: { ...noBills, jobs: async () => waiting, mark: async (ids) => { await new Promise((r) => setTimeout(r, 60)); marked.push(...ids); } },
    send: async (printer) => { if (printer === "bar") { await new Promise((r) => setTimeout(r, 600)); barFailed = true; throw new Error("paper out"); } kitchen++; } });
  await new Promise((r) => setTimeout(r, 55));
  assert.equal(kitchen, 3, "printed without waiting for the marks");
  await new Promise((r) => setTimeout(r, 250));
  assert.deepEqual([marked.sort(), barFailed], [[1, 2, 3], false], "marked while the bar's printer is still being tried: a power cut now prints nothing twice");
  await p.stop();
  assert.deepEqual(marked, [1, 2, 3], "each marked once");
});

// 2026-12-23: the kitchen printed table 5's burger, marking it failed (the internet dropped), the waiter cancelled it, and
// the list then called it "cancelled before it printed": nothing printed and the kitchen cooked it
test("a dish cancelled after its ticket printed but before it was marked: a \"Cancelled\" ticket on the printer that took it, then marked", async () => {
  let waiting = [{ id_reservation: 412, place: 5, order_type: "on_site", lines: [line(1, ["kitchen", "bar"]), line(2, ["kitchen"])] }];
  const marked: number[][] = [], sent: { printer: string; bytes: number }[] = [];
  let markWorks = false, barWorks = false;
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 20, log: () => undefined,
    source: { ...noBills, jobs: async () => waiting, mark: async (ids) => {
      if (!markWorks) throw new Error("CLOUD_UNREACHABLE");
      marked.push(ids); waiting = waiting.map((j) => ({ ...j, lines: j.lines.filter((l) => !ids.includes(l.id)) })); } },
    send: async (printer, bytes) => { if (printer === "bar" && !barWorks) throw new Error("paper out"); sent.push({ printer, bytes: bytes.length }); } });
  await new Promise((r) => setTimeout(r, 60));
  assert.equal(sent.length, 1, "the kitchen took both dishes on one ticket; the bar is out of paper; nothing could be marked");
  // the waiter cancels dish 1: never marked printed, so the database lists it as cancelled before it printed
  waiting = waiting.map((j) => ({ ...j, lines: j.lines.map((l) => (l.id === 1 ? { ...l, cancelled: true } : l)) }));
  await new Promise((r) => setTimeout(r, 80));
  assert.equal(sent.length, 2, "the kitchen, which holds its ticket, is told once; the bar, which never took it, prints nothing");
  assert.equal(sent[1].printer, "kitchen");
  assert.notEqual(sent[1].bytes, sent[0].bytes, "another ticket (\"Cancelled\", one dish), not the first one again");
  markWorks = true; barWorks = true;
  await new Promise((r) => setTimeout(r, 80));
  await p.stop();
  assert.deepEqual(marked.flat().sort(), [1, 2], "both marked once the cloud answers");
  assert.equal(sent.length, 2, "never told twice, and the bar never prints the cancelled dish");
});

test("\"Print cancelled dishes\" off: a dish cancelled after its ticket printed unmarked prints nothing more and is marked", async () => {
  let waiting = [{ id_reservation: 412, place: 5, order_type: "on_site", lines: [line(1, ["kitchen"])] }];
  const marked: number[] = []; let sent = 0, markWorks = false;
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 20, log: () => undefined, send: async () => { sent++; },
    source: { ...noBills, jobs: async () => waiting, mark: async (ids) => { if (!markWorks) throw new Error("CLOUD_UNREACHABLE"); marked.push(...ids); waiting = []; } } });
  await new Promise((r) => setTimeout(r, 50));
  waiting = [{ ...waiting[0], lines: [line(1, [], { cancelled: true, printers: [{ hardware_id: "kitchen", name: "kitchen", paper_mm: 80, print_cancelled: false }] })] }];
  markWorks = true;
  await new Promise((r) => setTimeout(r, 60));
  await p.stop();
  assert.deepEqual([marked, sent], [[1], 1], "only the first ticket; the switch is off, so no \"Cancelled\" one");
});

test("a dish cancelled before any printer took it prints nothing and is only marked, as before", async () => {
  let waiting = [{ id_reservation: 412, place: 5, order_type: "on_site", lines: [line(1, ["kitchen"], { cancelled: true })] }];
  const marked: number[] = []; let sent = 0;
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 20, log: () => undefined, send: async () => { sent++; },
    source: { ...noBills, jobs: async () => waiting, mark: async (ids) => { marked.push(...ids); waiting = []; } } });
  await new Promise((r) => setTimeout(r, 50));
  await p.stop();
  assert.deepEqual([marked, sent], [[1], 0]);
});

test("a mark that failed is tried again and the ticket is never printed again", async () => {
  const job = { id_reservation: 1, place: 1, order_type: "on_site", lines: [line(1, ["kitchen"])] };
  let sent = 0, tries = 0, waiting = [job];
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 10, log: () => undefined, send: async () => { sent++; },
    source: { ...noBills, jobs: async () => waiting, mark: async () => { if (++tries < 4) throw new Error("no answer"); waiting = []; } } });
  for (let i = 0; i < 100 && waiting.length; i++) await new Promise((r) => setTimeout(r, 10));
  await p.stop();
  assert.deepEqual([sent, tries], [1, 4]);
});

test("stopped in the middle of a long list: the ticket under way ends and is marked, the others wait for the restart", async () => {
  const waiting = [1, 2, 3].map((n) => ({ id_reservation: n, place: n, order_type: "on_site", lines: [line(n, ["kitchen"])] }));
  const marked: number[] = [];
  let sent = 0;
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 10_000, log: () => undefined, source: { ...noBills, jobs: async () => waiting, mark: async (ids) => { marked.push(...ids); } },
    send: async () => { sent++; await new Promise((r) => setTimeout(r, 100)); } });
  await new Promise((r) => setTimeout(r, 50));
  await p.stop();
  assert.deepEqual([sent, marked], [1, [1]]);
});

test("one printer out of paper with many bills never holds back the others' later bills, also where a section prints on both", async () => {
  // 30 bills with a drink (the bar's printer is off), each with a starter that prints in the kitchen AND at the bar; then table 31's grill
  const waiting = Array.from({ length: 30 }, (_, n) => ({ id_reservation: n + 1, place: n + 1, order_type: "on_site", lines: [line(100 + n, ["bar"]), line(200 + n, ["kitchen", "bar"])] }));
  waiting.push({ id_reservation: 31, place: 31, order_type: "on_site", lines: [line(999, ["kitchen"])] });
  const marked: number[] = [];
  let kitchen = 0, round = 0;
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 10, log: () => undefined,
    source: { ...noBills, jobs: async () => { round++; return waiting; }, mark: async (ids) => { marked.push(...ids); for (const j of waiting) j.lines = j.lines.filter((l) => !ids.includes(l.id)); } },
    send: async (printer) => { if (printer === "bar") throw new Error("paper out"); kitchen++; if (round === 1) assert.ok(kitchen <= 20, "20 a round"); } });
  for (let i = 0; i < 200 && !marked.length; i++) await new Promise((r) => setTimeout(r, 10));
  await p.stop();
  assert.deepEqual([marked, kitchen], [[999], 31], "table 31's grill printed in the second round; nothing twice");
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

test("a USB ticket is done only once the printer took its last piece; its time starts again with each piece", async () => {
  // Linux's printer driver (drivers/usb/class/usblp.c): one piece on its way at a time, reported as written at once; the next write
  // waits for it (EAGAIN), an empty one too; closing drops the piece still on its way
  const printer = (pieceMs: number) => {
    let onWay: number | null = null, until = 0, paper = 0;
    const land = () => { if (onWay !== null && Date.now() >= until) { paper += onWay; onWay = null; } };
    return { close: () => { land(); onWay = null; return paper; },
      write: async (_b: Buffer, _at: number, length: number) => {
        land();
        if (onWay !== null) throw Object.assign(new Error("try again"), { code: "EAGAIN" });
        const n = Math.min(length, 8192);
        if (n) { onWay = n; until = Date.now() + pieceMs; }
        return { bytesWritten: n };
      } };
  };
  const ticket = Buffer.alloc(36_889, 0x41), works = printer(8);
  await writeAll(works, ticket, 1_000);
  assert.equal(works.close(), ticket.length, "the last dish and the cut are on paper");
  const slow = printer(120);
  await writeAll(slow, ticket, 300);                       // 5 pieces, 600 ms in all: longer than its time, never stuck
  assert.equal(slow.close(), ticket.length, "a long ticket on a slow printer");
  await assert.rejects(writeAll(printer(60_000), ticket, 200), /did not take the ticket/, "stuck");
  // the last, empty write really reaches the system (Node skips an empty buffer): a file opened only to read refuses it
  const f = await openFile(fileURLToPath(import.meta.url), "r");
  try { await assert.rejects(f.write(ticket, ticket.length, 0), { code: "EBADF" }); } finally { await f.close(); }
});

test("each printer gets its ticket as wide as its own paper", async () => {
  const job = { id_reservation: 412, place: 5, order_type: "on_site", lines: [line(1, [], { printers: [
    { hardware_id: "net:kitchen", name: "Kitchen", paper_mm: 80 }, { hardware_id: "usb:cashier", name: "Cashier", paper_mm: 58 }] })] };
  const sent = new Map<string, Buffer>();
  const p = startPrinting({ zone: async () => "Asia/Baghdad", type: () => "restaurant", sleepMs: 10_000, log: () => undefined, source: { ...noBills, jobs: async () => [job], mark: async () => undefined },
    send: async (id, b) => { sent.set(id, b); } });
  for (let i = 0; i < 100 && sent.size < 2; i++) await new Promise((r) => setTimeout(r, 10));
  await p.stop();
  const bytesAcross = (b?: Buffer) => b!.readUInt16LE(6);   // ESC @, GS v 0 m, then the bytes in one row
  assert.equal(bytesAcross(sent.get("net:kitchen")), 72, "80 mm: 576 dots");
  assert.equal(bytesAcross(sent.get("usb:cashier")), 48, "58 mm: 384 dots");
});

test("the worker prints with its business type's words: it asks the type, and the ticket carries that type's words", async () => {
  const job = { id_reservation: 412, place: 5, order_type: "on_site", lines: [line(1, ["kitchen"])] };
  const sent: Buffer[] = [];
  let asked = 0;
  const p = startPrinting({ zone: async () => null, type: () => { asked++; return "restaurant"; }, sleepMs: 10_000, log: () => undefined,
    source: { ...noBills, jobs: async () => [job], mark: async () => undefined }, send: async (_id, b) => { sent.push(b); } });
  for (let i = 0; i < 100 && !sent.length; i++) await new Promise((r) => setTimeout(r, 10));
  await p.stop();
  assert.ok(asked > 0, "the type is asked when a ticket is drawn");
  assert.ok(sent[0].equals(escpos(drawTicket(job, { words: ticketWords("restaurant") }))), "the restaurant's words");
});

/** What comes out on paper: all that was sent but the program's two questions (printers.ts: are you ready, did you take it all). */
const onPaper = (sent: string) => sent.replace("\x10\x04\x01", "").replace("\x1dr\x01", "");

/** Pretend printers on this computer: each on a port of its own (its "address"), with the factory number the shop's network
 *  would show there. `move` gives them other addresses, as a router does. */
async function shop(n: number) {
  const got = new Map<number, string[]>(), servers: Server[] = [], ports: number[] = [];
  for (let i = 0; i < n; i++) {
    const s = createServer((sock) => { let text = ""; sock.on("data", (d) => { text += d; }); sock.on("error", () => undefined); sock.on("end", () => { text = onPaper(text); if (text) got.get(port)!.push(text); }); });
    await new Promise<void>((r) => s.listen(0, "127.0.0.1", r));
    const port = (s.address() as { port: number }).port;
    got.set(port, []); servers.push(s); ports.push(port);
  }
  const macs = new Map<number, string>();
  let looks = 0;
  const printers = createPrinters({ usb: () => [], lookAgainMs: 0, model: async () => "EPSON TM-T20III",
    addresses: () => { looks++; return ports.map((port) => ({ host: "127.0.0.1", port })); }, numberAt: async (_h, port) => macs.get(port) ?? null });
  return { ports, got, macs, printers, looks: () => looks, close: () => Promise.all(servers.map((s) => new Promise((r) => s.close(r)))) };
}

test("a printer whose address changed still gets its tickets; two that swapped addresses each still get their own", async () => {
  const s = await shop(3), [a, b, c] = s.ports, KITCHEN = "00:11:62:aa:bb:01", BAR = "00:11:62:aa:bb:02";
  const arrived = async (port: number, n: number) => { for (let i = 0; i < 100 && s.got.get(port)!.length < n; i++) await new Promise((r) => setTimeout(r, 10)); return s.got.get(port); };
  try {
    s.macs.set(a, KITCHEN).set(b, BAR);   // c answers too, but its number is not known: never a printer of ours
    assert.deepEqual((await s.printers.found()).sort((x, y) => x.id.localeCompare(y.id)), [
      { id: `net:${KITCHEN}`, connection: "network", model: "EPSON TM-T20III" }, { id: `net:${BAR}`, connection: "network", model: "EPSON TM-T20III" }]);
    await s.printers.send(`net:${KITCHEN}`, Buffer.from("grill"));
    assert.deepEqual(await arrived(a, 1), ["grill"]);
    // the router gives the kitchen's printer another address, and the bar's printer the kitchen's old one
    s.macs.clear(); s.macs.set(c, KITCHEN).set(a, BAR);
    await s.printers.send(`net:${KITCHEN}`, Buffer.from("grill 2"));
    await s.printers.send(`net:${BAR}`, Buffer.from("cola"));
    assert.deepEqual(await arrived(c, 1), ["grill 2"], "found again at its new address");
    assert.deepEqual(await arrived(a, 2), ["grill", "cola"], "the bar's printer got only the bar's ticket");
    assert.deepEqual(s.got.get(b), [], "nobody is there now");
    // the kitchen's printer is off: its ticket goes nowhere else
    s.macs.delete(c);
    await assert.rejects(s.printers.send(`net:${KITCHEN}`, Buffer.from("lost?")), /not found on the network/);
    assert.deepEqual([...s.got.values()].flat().sort(), ["cola", "grill", "grill 2"], "never printed by another printer");
  } finally { await s.close(); }
});

test("a printer that is off is looked for at most once in its time, not once a ticket", async () => {
  const s = await shop(1);
  try {
    const slow = createPrinters({ usb: () => [], lookAgainMs: 60_000, model: async () => null, addresses: () => { looks++; return []; }, numberAt: async () => null });
    let looks = 0;
    for (let i = 0; i < 5; i++) await assert.rejects(slow.send("net:00:11:62:aa:bb:01", Buffer.from("x")));
    assert.equal(looks, 1);
  } finally { await s.close(); }
});

test("a printer that talks back prints its ticket once; one that only talks and takes nothing fails in its time", async () => {
  let got = 0, stuck = false;
  const talker = createServer((sock) => {
    sock.on("error", () => undefined); sock.on("data", (d) => { got += d.length; });
    const talk = setInterval(() => { if (sock.writable) sock.write("\x1c\x0c\x00\x00"); }, 5);   // "paper low", as automatic status does
    sock.write("\x14\x00\x00\x0f");
    sock.on("close", () => clearInterval(talk));
    if (stuck) sock.pause();
  });
  await new Promise<void>((r) => talker.listen(0, "127.0.0.1", r));
  const port = (talker.address() as { port: number }).port, KITCHEN = "00:11:62:aa:bb:01";
  const printers = createPrinters({ usb: () => [], sendMs: 300, model: async () => null, addresses: () => [{ host: "127.0.0.1", port }], numberAt: async () => KITCHEN });
  const ticket = Buffer.alloc(8 * 1024 * 1024, 0x41);   // more than this computer keeps for a printer that does not read
  try {
    await printers.send(`net:${KITCHEN}`, Buffer.from("grill"));
    const ASKED = 6;   // the two questions, 3 bytes each
    for (let i = 0; i < 100 && got < 5 + ASKED; i++) await new Promise((r) => setTimeout(r, 10));
    assert.equal(got, 5 + ASKED);
    got = 0;
    await printers.send(`net:${KITCHEN}`, ticket);
    for (let i = 0; i < 100 && got < ticket.length + ASKED; i++) await new Promise((r) => setTimeout(r, 10));
    assert.equal(got, ticket.length + ASKED, "a long ticket arrives whole");
    stuck = true;   // out of paper: it takes nothing more and says so again and again
    const late = new Promise((_, no) => setTimeout(() => no(new Error("still waiting")), 3_000).unref());
    await assert.rejects(Promise.race([printers.send(`net:${KITCHEN}`, ticket), late]), /did not answer/, "its talking never keeps the worker waiting");
  } finally { await new Promise((r) => { talker.close(r); }); }
});

/** A pretend ESC/POS printer that answers both questions as the real ones do. `is` changes while it runs. */
async function talking(is: { ready: boolean; silent?: boolean; hangsUp?: boolean }) {
  const papers: string[] = [], open: Socket[] = [];
  let asked = 0;
  const server = createServer({ allowHalfOpen: true }, (sock) => {
    let text = "";
    open.push(sock);
    sock.on("error", () => undefined);
    sock.on("data", (d) => {
      if (d.includes("\x10\x04\x01")) { asked++; if (!is.silent) sock.write(Buffer.from([is.ready ? 0x12 : 0x1a])); }
      text += onPaper(d.toString("latin1"));
      if (d.includes("\x1dr\x01")) { if (text) papers.push(text); sock.write(Buffer.from([0x14, 0x00, 0x00, 0x0f, 0x00])); }   // first a word of its own, then the answer
    });
    sock.on("end", () => { if (is.hangsUp) sock.end(); });
  });
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  const port = (server.address() as { port: number }).port, id = "net:00:11:62:aa:bb:01";
  const printers = createPrinters({ usb: () => [], lookAgainMs: 60_000, sendMs: 300, model: async () => null, addresses: () => [{ host: "127.0.0.1", port }], numberAt: async () => id.slice(4) });
  return { papers, asked: () => asked, send: (t: string) => printers.send(id, Buffer.from(t)), close: () => new Promise((r) => { server.close(r); for (const x of open) x.destroy(); }) };
}

test("a printer that takes the ticket but never hangs up prints it once: its own answer counts", async () => {
  const p = await talking({ ready: true });
  try { await p.send("grill"); assert.deepEqual(p.papers, ["grill"]); } finally { await p.close(); }
});

test("a printer out of paper is sent nothing, however often it is tried; refilled, it prints the ticket once", async () => {
  const is = { ready: false, silent: false, hangsUp: true }, p = await talking(is);
  try {
    for (let i = 0; i < 4; i++) await assert.rejects(p.send("grill"), /not ready/);
    assert.deepEqual([p.papers, p.asked()], [[], 4], "asked each time, nothing sent");
    is.silent = true;   // still busy with another connection: one that answered before and is silent now is not ready either
    await assert.rejects(p.send("grill"), /not ready/);
    Object.assign(is, { ready: true, silent: false });
    await p.send("grill");
    assert.deepEqual(p.papers, ["grill"]);
  } finally { await p.close(); }
});

test("a printer that never answers questions still gets its tickets", async () => {
  const p = await talking({ ready: true, silent: true, hangsUp: true });
  try { await p.send("grill"); assert.deepEqual(p.papers, ["grill"]); } finally { await p.close(); }
});

test("what a printer says: answers told apart from its own words, also cut in two; garbage is no answer", () => {
  const heard = (...parts: number[][]) => { const out: string[] = []; const read = printerSays({ ready: (y) => out.push(y ? "ready" : "not ready"), done: () => out.push("done") }); for (const x of parts) read(Buffer.from(x)); return out; };
  assert.deepEqual(heard([0x12], [0x16]), ["ready", "ready"]);
  assert.deepEqual(heard([0x1a]), ["not ready"]);
  assert.deepEqual(heard([0x00], [0x03], [0x0c]), ["done", "done", "done"]);
  assert.deepEqual(heard([0x1c, 0x0c, 0x00, 0x00, 0x14, 0x00], [0x00, 0x0f]), [], "its own 4-byte words are never an answer");
  assert.deepEqual(heard([0xff, 0x80, 0x41, 0x0a, 0x11, 0x13], []), [], "garbage");
});

test("a printer that says it is busy and hangs up never counts as having taken the ticket", async () => {
  const busy = createServer((sock) => { sock.on("error", () => undefined); sock.resume(); sock.end("\x14\x00\x00\x0f"); });
  await new Promise<void>((r) => busy.listen(0, "127.0.0.1", r));
  const port = (busy.address() as { port: number }).port, KITCHEN = "00:11:62:aa:bb:01";
  const printers = createPrinters({ usb: () => [], sendMs: 300, model: async () => null, addresses: () => [{ host: "127.0.0.1", port }],
    numberAt: async () => { await new Promise((r) => setTimeout(r, 30)); return KITCHEN; } });   // the system's list takes a moment, as arp does
  try { await assert.rejects(printers.send(`net:${KITCHEN}`, Buffer.from("grill")), /closed the connection/); }
  finally { await new Promise((r) => { busy.close(r); }); }
});

test("two printers behind one number (a Wi-Fi repeater) are told apart by their place, also when one of them is off", async () => {
  const s = await shop(2), [a, b] = s.ports, SAME = "00:11:62:aa:bb:01";
  try {
    s.macs.set(a, SAME).set(b, SAME);
    const ids = (await s.printers.found()).map((p) => p.id);
    assert.equal(new Set(ids).size, 2, "two printers, not one");
    const idB = ids.find((i) => i.endsWith(String(b)))!;
    s.macs.delete(a);   // off
    await s.printers.send(idB, Buffer.from("cola"));
    for (let i = 0; i < 100 && !s.got.get(b)!.length; i++) await new Promise((r) => setTimeout(r, 10));
    assert.deepEqual([s.got.get(a), s.got.get(b)], [[], ["cola"]]);
    assert.match(idB, /^(net|usb):[A-Za-z0-9._:-]{1,96}$/, "an id the database takes (printer_hardware_check)");
  } finally { await s.close(); }
});

test("the system's address list, as each system writes it", () => {
  const linux = "IP address       HW type     Flags       HW address            Mask     Device\n192.168.1.50     0x1         0x2         00:11:62:AA:bb:cc     *        eth0\n192.168.1.51     0x1         0x0         00:00:00:00:00:00     *        eth0\n";
  const windows = "\r\nInterface: 192.168.1.20 --- 0x8\r\n  Internet Address      Physical Address      Type\r\n  192.168.1.50          00-11-62-aa-bb-cc     dynamic   \r\n  192.168.1.255         ff-ff-ff-ff-ff-ff     static    \r\n";
  const mac = "? (192.168.1.50) at 0:11:62:aa:bb:cc on en0 ifscope [ethernet]\n? (192.168.1.51) at (incomplete) on en0 ifscope [ethernet]\n";
  for (const t of [linux, windows, mac]) assert.deepEqual([...readNeighbourTable(t)], [["192.168.1.50", "00:11:62:aa:bb:cc"]]);
  assert.equal(readNeighbourTable("garbage\n\u0000 1.2.3.4 at").size, 0);
});

test("a printer's model: the real answer, and anything else the network may send", () => {
  const answer = (value: number[]) => Buffer.concat([Buffer.from("302602010004067075626c6963a219020101020100020100300e300c06082b06010201010100", "hex"), Buffer.from(value)]);
  assert.equal(readModel(answer([0x04, 9, ...Buffer.from("EPSON T20")])), "EPSON T20");
  assert.equal(readModel(answer([0x04, 0x81, 200, ...Buffer.from("x".repeat(200))]))?.length, 60, "a long one is cut");
  assert.equal(readModel(answer([0x04, 6, 0, 1, 2, 0xff, 10, 13])), null, "nothing printable");
  for (const bad of [[], [0x04], [0x05, 0], [0x04, 0x84, 255, 255, 255, 255], [0x04, 200, 65]]) assert.doesNotThrow(() => readModel(answer(bad)));
  assert.equal(readModel(Buffer.from("garbage")), null);
});

test("USB printers on Linux: known by maker, model and serial number, whichever port or order they come in", () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-sys-"));
  try {
    const plug = (lp: string, port: string, about: Record<string, string>) => {
      mkdirSync(join(dir, "devices", port, `${port}:1.0`), { recursive: true });
      for (const [f, v] of Object.entries(about)) writeFileSync(join(dir, "devices", port, f), `${v}\n`);
      mkdirSync(join(dir, "usbmisc", lp), { recursive: true });
      symlinkSync(join(dir, "devices", port, `${port}:1.0`), join(dir, "usbmisc", lp, "device"));
    };
    assert.deepEqual(usbPrinters(join(dir, "usbmisc")), [], "none ever plugged in");
    plug("lp0", "1-1.2", { idVendor: "04b8", idProduct: "0202", serial: "X5 ZK/001", manufacturer: "EPSON", product: "TM-T20II" });
    plug("lp1", "1-1.3", { idVendor: "0416", idProduct: "5011" });   // a cheap one: no serial, no name
    const found = usbPrinters(join(dir, "usbmisc"), "/dev/usb");
    assert.deepEqual(found.map((p) => [p.id, p.model, p.device]), [["usb:04b8:0202:X5ZK001", "EPSON TM-T20II", "/dev/usb/lp0"], ["usb:0416:5011-1-1.3", null, "/dev/usb/lp1"]]);
    for (const p of found) assert.match(p.id, /^(net|usb):[A-Za-z0-9._:-]{1,96}$/, "an id the database takes (printer_hardware_check)");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("an identical USB printer plugged in later: the first one, already named, keeps getting its tickets, and only its own", async () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-sys-"));
  try {
    const plug = (lp: string, port: string) => {
      mkdirSync(join(dir, "devices", port, `${port}:1.0`), { recursive: true });
      for (const [f, v] of [["idVendor", "0416"], ["idProduct", "5011"]]) writeFileSync(join(dir, "devices", port, f), `${v}\n`);
      mkdirSync(join(dir, "usbmisc", lp), { recursive: true }); mkdirSync(join(dir, "dev"), { recursive: true });
      symlinkSync(join(dir, "devices", port, `${port}:1.0`), join(dir, "usbmisc", lp, "device"));
      writeFileSync(join(dir, "dev", lp), "");
    };
    const printers = createPrinters({ addresses: () => [], usb: () => usbPrinters(join(dir, "usbmisc"), join(dir, "dev")) });
    const paper = (lp: string) => readFileSync(join(dir, "dev", lp), "utf8");
    plug("lp0", "1-1.2");
    const kitchen = (await printers.found())[0].id;      // named "Kitchen" today
    plug("lp1", "1-1.3");                                // weeks later, the bar's
    const bar = (await printers.found()).map((p) => p.id).find((id) => id !== kitchen)!;
    assert.equal((await printers.found()).length, 2);
    await printers.send(kitchen, Buffer.from("grill"));
    await printers.send(bar, Buffer.from("cola"));
    assert.deepEqual([paper("lp0"), paper("lp1")], ["grill", "cola"]);
    rmSync(join(dir, "usbmisc", "lp0"), { recursive: true });   // the kitchen's is off
    await assert.rejects(printers.send(kitchen, Buffer.from("lost?")), /not plugged into this PC/);
    assert.equal(paper("lp1"), "cola", "never printed at the bar");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("Print test: prints the name on the printer picked, with a staff login only; garbage is refused and prints nothing", async () => {
  const KEY = "print-test-key-".padEnd(48, "p"), sent: [string, Buffer][] = [];
  let works = true, is = { active: true, may: true };   // what the database says of this person (staff-now.ts; really asked in server.int.test.ts)
  const server = createHttp(createHandler({ db: {} as never, staffNow: async (_t, _c, permission) => { assert.equal(permission, "manage_printers"); return is; }, catalog: {} as never, key: KEY, appDir: "/nonexistent", identity: () => ({ slug: "riva", type: "restaurant", ready: true }),
    printers: { found: async () => [], send: async (id, b) => { if (!works) throw new Error("off"); sent.push([id, b]); } } }));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  const url = `http://127.0.0.1:${(server.address() as { port: number }).port}/printers/v1/test`;
  const pass = await signJwt(claimsFor(1, 1000, Math.floor(Date.now() / 1000), "s"), KEY);
  const post = async (body: string, auth: string | null = pass, method = "POST") => {
    const r = await fetch(url, { method, body: method === "GET" ? undefined : body, headers: { "content-type": "application/json", ...(auth ? { authorization: `Bearer ${auth}` } : {}) } });
    return { status: r.status, text: await r.text() };
  };
  const good = { id: "net:00:11:62:aa:bb:01", name: "Printer 2", text: "Choose 58 mm if the frame is cut", paper_mm: 58 };
  try {
    assert.equal((await post(JSON.stringify(good))).status, 200);
    assert.equal(sent.length, 1);
    assert.equal(sent[0][0], good.id);
    assert.equal(sent[0][1].readUInt16LE(6), 48, "as wide as the paper picked");
    assert.equal((await post(JSON.stringify(good), null)).status, 401, "no login");
    assert.equal((await post(JSON.stringify(good), "bnVsbA.bnVsbA.y")).status, 401, "not a login");
    is = { active: false, may: false };
    assert.equal((await post(JSON.stringify(good))).status, 401, "a person switched off, with a login that still looks good");
    is = { active: true, may: false };
    const waiter = await post(JSON.stringify(good));
    assert.deepEqual([waiter.status, JSON.parse(waiter.text).code], [403, "NO_PERMISSION"], "a waiter who may not change the printers");
    is = { active: true, may: true };
    assert.equal((await post("", pass, "GET")).status, 405);
    for (const bad of ["", "{", "null", "1", "[]", '"x"', ...[{ id: "" }, { id: 5 }, { id: "x".repeat(101) }, { name: " " }, { name: "x".repeat(61) }, { name: null }, { text: "" },
      { text: "x".repeat(201) }, { text: {} }, { paper_mm: "58" }, { paper_mm: 1e9 }, { paper_mm: null }].map((x) => JSON.stringify({ ...good, ...x }))])
      assert.equal((await post(bad)).status, 400, bad.slice(0, 60));
    assert.equal(sent.length, 1, "nothing else was printed");
    works = false;
    const off = await post(JSON.stringify(good));
    assert.equal(off.status, 502);
    assert.match(off.text, /PRINTER_NOT_REACHED/, "a printer that is off has its own code");
    works = true;
    assert.equal((await post(JSON.stringify(good))).status, 200, "and the program still prints");
  } finally { server.close(); server.closeAllConnections(); }
});

// BILL PRINT RULE: the bills printer's bills and receipts, after the tickets; cleared by the time they waited since
test("bills: printed on the bills printer after the tickets, oldest first, cleared once taken; a failed one waits for the next round", async () => {
  const bill = (id: number, since: string) => ({ id_reservation: id, kind: "bill" as const, since, place: "5", order_type: "on_site", business: "Riva",
    opened_at: "2026-12-06T18:00:00Z", closed_at: null, currency: { code: "IQD", symbol: "IQD" }, total: 30000, final_total: 30000, paid: 0,
    lines: [{ product: { ar: "برغر" }, quantity: 2, price: 15000, amount: 30000 }], money: [] });
  let waiting = [bill(7, "2026-12-06T19:00:00Z"), bill(8, "2026-12-06T19:00:01Z")], tickets = [{ id_reservation: 9, place: 6, order_type: "on_site", lines: [line(1, ["counter"])] }];
  let works = true;
  const order: string[] = [], cleared: string[] = [];
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 20, log: () => undefined,
    source: { jobs: async () => tickets, mark: async () => { tickets = []; },
      bills: async () => ({ printer: { hardware_id: "counter", name: "Counter", paper_mm: 80 }, bills: waiting }),
      markBill: async (id, since) => { cleared.push(`${id}@${since}`); waiting = waiting.filter((b) => b.id_reservation !== id); } },
    send: async (_printer, bytes) => {
      if (order.length === 1 && works) { works = false; order.push("kitchen"); return; }   // the first paper is the ticket
      if (!works && order.length === 2) { works = true; throw new Error("paper out"); }   // then the paper ends once
      order.push(`paper of ${bytes.length > 0 ? "bill" : "?"}`);
    } });
  order.push("start");
  // until both are cleared, up to 10 s, never a fixed time: the first bill drawn loads the Arabic font, 2.6 s on one PC (2026-12-11)
  for (let i = 0; i < 1000 && cleared.length < 2; i++) await new Promise((r) => setTimeout(r, 10));
  await p.stop();
  assert.equal(order[1], "kitchen", "the kitchen ticket before any bill");
  assert.deepEqual(cleared, ["7@2026-12-06T19:00:00Z", "8@2026-12-06T19:00:01Z"], "both bills, oldest first, each cleared by the time it waited since");
  assert.equal(order.filter((o) => o === "paper of bill").length, 2, "each printed once: the one the printer refused printed on the next round");
});

test("bills: no bills printer, nothing printed; a bill taken whose clearing failed is cleared next round without printing again", async () => {
  const one = { id_reservation: 7, kind: "receipt" as const, since: "2026-12-06T19:00:00Z", place: null, order_type: "takeaway", business: "Riva",
    opened_at: "2026-12-06T18:00:00Z", closed_at: "2026-12-06T19:00:00Z", currency: { code: "IQD", symbol: "IQD" }, total: 15000,
    final_total: 15000, paid: 15000, lines: [{ product: { ar: "برغر" }, quantity: 1, price: 15000, amount: 15000 }],
    money: [{ type: "payment", method: "cash", change: false, amount: 15000, currency: { code: "IQD", symbol: "IQD" }, customer: null }] };
  let printer: { hardware_id: string; name: string; paper_mm: number } | null = null, waiting = [one], tries = 0;
  const sent: string[] = [];
  const p = startPrinting({ zone: async () => null, type: () => "restaurant", sleepMs: 20, log: () => undefined,
    source: { jobs: async () => [], mark: async () => undefined, bills: async () => ({ printer, bills: printer ? waiting : [] }),
      markBill: async () => { if (++tries === 1) throw new Error("no answer"); waiting = []; } },
    send: async (id) => { sent.push(id); } });
  await new Promise((r) => setTimeout(r, 40));
  assert.equal(sent.length, 0, "no bills printer: nothing");
  printer = { hardware_id: "counter", name: "Counter", paper_mm: 58 };
  for (let i = 0; i < 1000 && tries < 2; i++) await new Promise((r) => setTimeout(r, 10));   // as above: never a fixed time
  await p.stop();
  assert.equal(sent.length, 1, "printed once, though its first clearing failed");
  assert.equal(tries, 2, "cleared on the next round");
});
