// shared/services/supabase/printers.int.test.ts — the Printers service on real rows (NO DUMMY DATA RULE): Riva's owner names
// a printer, sends the Kitchen section to it, sees it in the table the database sorts, changes its paper and forgets it, as
// the owner would; the waiter may not, and Adam never sees it. Finding the printers on the shop's network and a test print
// are the shop PC's: on the cloud there is none to find, and at the shop its answers reach the page as their own codes (a
// small web server stands in for the shop PC there: a test cannot reach a real printer). Skipped without the development
// database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabasePrinters } from "./printers.ts";
import { errorCode } from "../errors.ts";
import type { PrintersDb } from "../printers.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const HARDWARE = "net:00:11:62:0a:0b:0c", PRINTER = "Service test printer";
let dev: DevServer, owner: PrintersDb, waiter: PrintersDb, adam: PrintersDb, kitchen = 0;
const byName = { sort: "name", descending: false, offset: 0 } as const;
const mine = async () => (await owner.page(byName)).rows.find((p) => p.hardwareId === HARDWARE);

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  owner = supabasePrinters(await dev.owner(1), () => {});
  waiter = supabasePrinters(await dev.waiter("riva"), () => {});
  adam = supabasePrinters(await dev.owner(2), () => {});
  // the seeded Kitchen (sql_test/01_two_businesses.sql). Why not the first section: the dev database also keeps the sections
  // other work made, numbered from 1 (Pantry, made by an older inventory test, came first)
  kitchen = Number((await dev.admin.query("SELECT id FROM public.menu WHERE id_business = 1 AND id = 1000 AND NOT is_deleted")).rows[0].id);
  const left = await mine();   // a run that stopped halfway left the printer: the owner forgets it first
  if (left) await owner.forget(left.id);
});
after(async () => { if (!skip) await dev.close(); });

test("a printer is named once, with its paper; a wrong name, a name taken and the waiter are refused", { skip }, async () => {
  assert.equal(await code(waiter.save(HARDWARE, PRINTER, 80)), "NO_PERMISSION");
  assert.equal(await code(owner.save(HARDWARE, "   ", 80)), "INVALID_VALUE");
  await owner.save(HARDWARE, PRINTER, 80);
  await owner.save(HARDWARE, PRINTER, 58);
  const p = (await mine())!;
  assert.deepEqual([p.name, p.paperMm, p.connection, p.printsBills, p.sections], [PRINTER, 58, "network", false, []]);
  assert.equal(await code(owner.save("usb:04b8:0202:SERVICETEST", PRINTER.toUpperCase(), 80)), "PRINTER_NAME_TAKEN");
  assert.equal((await adam.page(byName)).rows.some((r) => r.hardwareId === HARDWARE), false, "Adam never sees it");
  assert.equal(await code(adam.forget(p.id)), "NOT_FOUND");
});

test("the bills printer: one per business; a save that does not say keeps it; false stops it; the waiter may not", { skip }, async () => {
  const before = (await owner.page(byName)).rows.find((r) => r.printsBills && r.hardwareId !== HARDWARE);   // put back at the end
  assert.equal((await mine())!.printsBills, false, "a printer named without saying does not print bills");
  assert.equal(await code(waiter.save(HARDWARE, PRINTER, 58, true)), "NO_PERMISSION");
  await owner.save(HARDWARE, PRINTER, 58, true);
  const rows = (await owner.page(byName)).rows;
  assert.deepEqual(rows.filter((r) => r.printsBills).map((r) => r.hardwareId), [HARDWARE], "only it prints bills");
  await owner.save(HARDWARE, PRINTER, 58);
  assert.equal((await mine())!.printsBills, true, "changing the paper keeps it");
  assert.equal((await adam.page(byName)).rows.some((r) => r.printsBills && r.hardwareId === HARDWARE), false, "Adam's printers are his own");
  await owner.save(HARDWARE, PRINTER, 58, false);
  assert.equal((await mine())!.printsBills, false);
  if (before) await owner.save(before.hardwareId, before.name, before.paperMm, true);
});

test("Print cancelled dishes: one switch for every printer; the waiter may not; put back as it was", { skip }, async () => {
  const was = (await owner.page(byName)).printCancelled;
  assert.equal(await code(waiter.setPrintCancelled(!was)), "NO_PERMISSION");
  await owner.setPrintCancelled(false);
  assert.equal((await owner.page(byName)).printCancelled, false);
  assert.equal((await adam.page(byName)).printCancelled, true, "Adam's printers keep their own");
  await owner.setPrintCancelled(true);
  assert.equal((await owner.page(byName)).printCancelled, true);
  await owner.setPrintCancelled(was);
});

test("a section sent to a printer: once even when sent twice, then no section is left unprinted; stopping twice is NOT_FOUND", { skip }, async () => {
  const { id } = (await mine())!;
  assert.ok((await owner.page(byName)).unprinted.some((s) => s.id === kitchen), "the kitchen prints nowhere yet");
  assert.equal(await code(waiter.addSection(id, kitchen)), "NO_PERMISSION");
  await owner.addSection(id, kitchen);
  await owner.addSection(id, kitchen);
  const p = (await mine())!;
  assert.deepEqual(p.sections.map((s) => s.idMenu), [kitchen]);
  assert.equal(p.sections[0].name.en, "Kitchen");
  assert.equal((await owner.page(byName)).unprinted.some((s) => s.id === kitchen), false);
  assert.equal(await code(owner.addSection(id, 999999)), "NOT_FOUND");
  assert.equal(await code(waiter.removeSection(p.sections[0])), "NO_PERMISSION");
  await owner.removeSection(p.sections[0]);
  assert.equal(await code(owner.removeSection(p.sections[0])), "NOT_FOUND");
  assert.deepEqual((await mine())!.sections, [], "it keeps its name with no section");
});

test("forgetting a printer takes its sections with it; twice is NOT_FOUND", { skip }, async () => {
  const { id } = (await mine())!;
  await owner.addSection(id, kitchen);
  const page = await owner.page({ sort: "sections", descending: true, offset: 0 });
  assert.equal(page.total, page.rows.length);
  assert.equal(await code(waiter.forget(id)), "NO_PERMISSION");
  await owner.forget(id);
  assert.equal(await mine(), undefined);
  assert.ok((await owner.page(byName)).unprinted.some((s) => s.id === kitchen));
  assert.equal(await code(owner.forget(id)), "NOT_FOUND");
});

test("print problems: only the lines still unprinted a minute after they were sent, counted by the database", { skip }, async () => {
  const p = await owner.problems();
  assert.equal(p.total, p.bills.length);
  assert.ok(p.bills.every((b) => Date.now() - b.since.getTime() >= 60_000));
  assert.ok(p.bills.every((b) => ["order", "bill", "receipt"].includes(b.what)));
});

test("finding printers is the shop PC's: on the cloud address there is nothing to ask", { skip }, async () => {
  assert.equal(await owner.found(), null);
});

test("at the shop: the printers and the test print are the shop PC's, with the staff login, and each refusal keeps its code", async () => {
  let answer: [number, string] = [200, "[]"], gone = "";
  const asked: unknown[] = [];
  const pc = createServer((req, res) => {
    let body = "";
    req.on("data", (d) => { body += d; }).on("end", () => {
      asked.push([req.method, req.url, req.headers.authorization, body && JSON.parse(body)]);
      res.writeHead(answer[0], { "content-type": "application/json" }).end(answer[1]);
    });
  });
  await new Promise<void>((done) => pc.listen(0, "127.0.0.1", done));
  const base = `http://127.0.0.1:${(pc.address() as AddressInfo).port}`;
  const shop = supabasePrinters(null as never, (c) => { gone = c; }, { base, token: async () => "a-login" });
  const one = { hardwareId: HARDWARE, name: "Printer 2", text: "Find this name", paperMm: 58 } as const;
  try {
    answer = [200, JSON.stringify([{ id: HARDWARE, connection: "network", model: "EPSON TM-T20" }])];
    assert.deepEqual(await shop.found(), [{ id: HARDWARE, connection: "network", model: "EPSON TM-T20" }]);
    answer = [200, "{}"];
    await shop.test(one);
    assert.deepEqual(asked, [["GET", "/printers/v1/found", "Bearer a-login", ""],
      ["POST", "/printers/v1/test", "Bearer a-login", { id: HARDWARE, name: "Printer 2", text: "Find this name", paper_mm: 58 }]]);
    answer = [502, '{"code":"PRINTER_NOT_REACHED"}'];
    assert.equal(await code(shop.test(one)), "PRINTER_NOT_REACHED");
    answer = [500, "<html>"];
    assert.equal(await code(shop.test(one)), "UNKNOWN");
    answer = [401, '{"code":"LOGIN_AGAIN"}'];
    assert.equal(await code(shop.test(one)), "LOGIN_AGAIN");
    assert.equal(gone, "LOGIN_AGAIN", "the device is signed out");
  } finally { pc.close(); pc.closeAllConnections(); }
  assert.equal(await code(shop.test(one)), "OFFLINE", "the shop PC is off");
});
