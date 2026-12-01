// shop-pc/server/src/print.test.ts — the print worker (print.ts, PRINT TICKET RULE) with pretend printers: one ticket per
// bill and per printer; lines marked only after every printer of their section took the ticket; a failed printer prints
// again later and never twice on the printer that already took it; a cancelled line is only marked; a line with no printer
// is never marked.
import { test } from "node:test";
import assert from "node:assert/strict";
import { startPrinting } from "./print.ts";

const line = (id: number, printers: string[], over: object = {}) => ({ id, product: { ar: "شاورما" }, quantity: 1, note: null, customer_number: null,
  gift_place: null, waiter: "sara", cancelled: false, created_at: "2026-12-01T19:30:00Z", printers, ...over });

test("one ticket a printer; marked once every printer took it; a failed printer retries alone", async () => {
  let waiting = [{ id_reservation: 412, place: 5, order_type: "on_site",
    lines: [line(1, ["kitchen"]), line(2, ["kitchen", "bar"]), line(3, ["bar"]), line(4, [], {}), line(5, ["kitchen"], { cancelled: true })] }];
  const marked: number[][] = [], sent: string[] = [];
  let barWorks = false;
  const p = startPrinting({ sleepMs: 20, log: () => undefined,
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
