// shared/services/mock/printers.test.ts — the pretend printers answer like list_printers, set_menu_printer and
// remove_menu_printer.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mockPrinters } from "./printers.ts";
import { errorCode } from "../errors.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("printers: each with its sections, sorted; the sections no printer prints", async () => {
  const d = mockPrinters();
  const p = await d.page({ sort: "name", descending: false, offset: 0 });
  assert.deepEqual(p.rows.map((r) => r.name), ["Kitchen printer", "Old printer"]);
  assert.deepEqual(p.unprinted.map((s) => s.id), [3]);
  await d.addSection("Kitchen printer", 3);
  await d.addSection("Kitchen printer", 3);   // twice is once
  const most = await d.page({ sort: "sections", descending: true, offset: 0 });
  assert.equal(most.rows[0]!.sections.length, 2);
  assert.equal(most.unprinted.length, 0);
});

test("a printer with no section left goes; removing twice is NOT_FOUND; the cloud finds no printers", async () => {
  const d = mockPrinters();
  const old = (await d.page({ sort: "name", descending: false, offset: 0 })).rows.find((r) => r.name === "Old printer")!;
  await d.removeSection(old.sections[0]!);
  assert.equal(await code(d.removeSection(old.sections[0]!)), "NOT_FOUND");
  assert.equal((await d.page({ sort: "name", descending: false, offset: 0 })).total, 1);
  assert.equal(await code(d.addSection("Bar", 99)), "NOT_FOUND");
  assert.equal(await mockPrinters({ shopComputer: false }).found(), null);
});
