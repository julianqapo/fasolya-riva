// shared/services/supabase/logs.int.test.ts — the change history on real rows (NO DUMMY DATA RULE): Riva's owner and waiter
// do real things on the development shop PC database (a saved note added and removed, a takeaway bill opened by mistake
// and closed empty), and the Change history shows exactly the rows the LOG READ RULE gives each of them: the owner every
// row, the waiter only their own, Adam none of Riva's. Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseLogs } from "./logs.ts";
import { supabaseSettings } from "./settings.ts";
import { supabaseBills } from "./bills.ts";
import { newRequestKey } from "../request-key.ts";
import { fieldChange, type LogsDb } from "../logs.ts";
import type { SettingsDb } from "../settings.ts";

let dev: DevServer, owner: LogsDb, waiter: LogsDb, adam: LogsDb, settings: SettingsDb;
let ownerId = 0, waiterId = 0, noteId = 0, billId = 0;
const all = { from: null, who: null, table: null, before: null, limit: 100 } as const;

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  const ownerClient = await dev.owner(1), waiterClient = await dev.waiter("riva");
  owner = supabaseLogs(ownerClient, () => {});
  waiter = supabaseLogs(waiterClient, () => {});
  adam = supabaseLogs(await dev.owner(2), () => {});
  settings = supabaseSettings(ownerClient, () => {});
  const people = await owner.people();
  ownerId = people.find((p) => p.isOwner)!.id;
  waiterId = people.find((p) => p.name === "waiter")!.id;
  // what happens in the shop before anyone opens the history
  const text = `Less salt ${Date.now()}`;
  await settings.addNote(text);
  noteId = (await settings.notes()).find((n) => n.text === text)!.id;
  await settings.removeNote(noteId);
  const bills = supabaseBills(waiterClient, () => {});
  billId = await bills.openBill(newRequestKey(), null, "takeaway");
  await bills.close(newRequestKey(), billId, { way: "none", refundIdCurrency: (await bills.floor()).base.id });
});
after(async () => { if (!skip) await dev.close(); });

test("the owner sees what each person did, newest first, filtered by person, table and older ids", { skip }, async () => {
  const notes = await owner.list({ ...all, who: ownerId, table: "shortcut_order", limit: 2 });
  assert.deepEqual(notes.map((r) => [r.recordId, r.action]), [[noteId, "delete"], [noteId, "insert"]]);
  assert.deepEqual(notes[0].who, { id: ownerId, name: notes[0].who.name, isOwner: true });
  const older = await owner.list({ ...all, who: ownerId, table: "shortcut_order", before: notes[0].id, limit: 1 });
  assert.equal(older[0].id, notes[1].id);
  const billRows = await owner.list({ ...all, who: waiterId, table: "reservation", limit: 5 });
  assert.ok(billRows.some((r) => r.recordId === billId), "the waiter's bill is in the owner's history");
  assert.ok((await owner.list({ ...all, who: "system", limit: 20 })).every((r) => r.who.id === null));
});

test("the waiter sees only their own actions; Adam sees none of Riva's", { skip }, async () => {
  const mine = await waiter.list(all);
  assert.ok(mine.length > 0 && mine.every((r) => r.who.id === waiterId));
  assert.ok(mine.some((r) => r.table === "reservation" && r.recordId === billId));
  const page = await waiter.page({ period: "today", who: null, sort: "when", descending: true, offset: 0 });
  assert.ok(page.rows.every((r) => r.who.id === waiterId));
  const adamRows = await adam.list({ ...all, table: "shortcut_order" });
  assert.equal(adamRows.some((r) => r.recordId === noteId && r.who.id === ownerId), false);
  assert.equal((await adam.people()).some((p) => p.name === "waiter" && p.id === waiterId && p.isOwner), false);
});

test("the table: the database counts and sorts today's rows; one person; the next page", { skip }, async () => {
  const today = await owner.page({ period: "today", who: null, sort: "when", descending: true, offset: 0 });
  assert.ok(today.total >= 4 && today.rows.length === Math.min(50, today.total));
  assert.ok(today.rows.every((r, i, a) => i === 0 || a[i - 1].at >= r.at), "newest first");
  const oldest = await owner.page({ period: "today", who: null, sort: "when", descending: false, offset: 0 });
  assert.ok(oldest.rows.every((r, i, a) => i === 0 || a[i - 1].at <= r.at), "turned around");
  const waiterOnly = await owner.page({ period: "today", who: waiterId, sort: "when", descending: true, offset: 0 });
  assert.ok(waiterOnly.total >= 2 && waiterOnly.rows.every((r) => r.who.id === waiterId));
  // past the end: checked against the count of that same read (list_logs counts and pages in one statement), since the other files
  // add Log rows meanwhile. Why: with the first count, one row another test added in between was "1 !== 0" (2026-12-19)
  const end = await owner.page({ period: "today", who: null, sort: "when", descending: true, offset: today.total });
  assert.equal(end.rows.length, Math.max(0, Math.min(50, end.total - today.total)), "only what was added since the first read");
});

test("a row's details read as the database wrote them: a changed field gives its old and new value", { skip }, async () => {
  const rows = await owner.list({ ...all, who: waiterId, table: "reservation", limit: 20 });
  const closed = rows.find((r) => r.recordId === billId && "is_discharged" in r.details)!;
  assert.deepEqual(fieldChange(closed.details.is_discharged), { old: false, now: true, changed: true });
  assert.equal(fieldChange(closed.details.settled).changed, false, "a plain value is what was saved");
});
