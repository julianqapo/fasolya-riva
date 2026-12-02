// shared/services/supabase/printers.int.test.ts — the Printers service on real rows (NO DUMMY DATA RULE): Riva's owner sends
// the Kitchen section to a printer on the development shop PC database, sees it in the table the database sorts, and takes
// it away again, as the owner would; the waiter may not, and Adam never sees it. Finding the printers on the shop's network
// is the shop PC's (printers.ts there), not the database's: on the cloud there is none to find. Skipped without the
// development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabasePrinters } from "./printers.ts";
import { errorCode } from "../errors.ts";
import type { PrintersDb } from "../printers.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const PRINTER = "Kitchen printer";
let dev: DevServer, owner: PrintersDb, waiter: PrintersDb, adam: PrintersDb, kitchen = 0;
const byName = { sort: "name", descending: false, offset: 0 } as const;
const mine = async () => (await owner.page(byName)).rows.find((p) => p.name === PRINTER);

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  owner = supabasePrinters(await dev.owner(1), () => {});
  waiter = supabasePrinters(await dev.waiter("riva"), () => {});
  adam = supabasePrinters(await dev.owner(2), () => {});
  kitchen = Number((await dev.admin.query("SELECT id FROM public.menu WHERE id_business = 1 ORDER BY id LIMIT 1")).rows[0].id);
  // a run that stopped halfway left the kitchen on the printer: the owner takes it away first
  for (const s of (await mine())?.sections ?? []) await owner.removeSection(s);
});
after(async () => { if (!skip) await dev.close(); });

test("a section sent to a printer: once even when sent twice, then no section is left unprinted", { skip }, async () => {
  assert.ok((await owner.page(byName)).unprinted.some((s) => s.id === kitchen), "the kitchen prints nowhere yet");
  assert.equal(await code(waiter.addSection(PRINTER, kitchen)), "NO_PERMISSION");
  await owner.addSection(PRINTER, kitchen);
  await owner.addSection(PRINTER, kitchen);
  const p = (await mine())!;
  assert.deepEqual(p.sections.map((s) => s.idMenu), [kitchen]);
  assert.equal(p.sections[0].name.en, "Kitchen");
  assert.equal((await owner.page(byName)).unprinted.some((s) => s.id === kitchen), false);
  assert.equal((await adam.page(byName)).rows.some((r) => r.sections.some((s) => s.id === p.sections[0].id)), false, "Adam never sees it");
  assert.equal(await code(owner.addSection(PRINTER, 999999)), "NOT_FOUND");
});

test("the table: counted by the database; removing the last section takes the printer off; removing twice is NOT_FOUND", { skip }, async () => {
  const page = await owner.page({ sort: "sections", descending: true, offset: 0 });
  assert.equal(page.total, page.rows.length);
  const section = (await mine())!.sections[0];
  assert.equal(await code(waiter.removeSection(section)), "NO_PERMISSION");
  await owner.removeSection(section);
  assert.equal(await mine(), undefined);
  assert.equal(await code(owner.removeSection(section)), "NOT_FOUND");
});

test("print problems: only the lines still unprinted a minute after they were sent, counted by the database", { skip }, async () => {
  const p = await owner.problems();
  assert.equal(p.total, p.bills.length);
  assert.ok(p.bills.every((b) => Date.now() - b.since.getTime() >= 60_000));
});

test("finding printers is the shop PC's: on the cloud address there is nothing to ask", { skip }, async () => {
  assert.equal(await owner.found(), null);
});
