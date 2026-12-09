// shared/services/supabase/staff.int.test.ts — the Staff service on real rows (NO DUMMY DATA RULE): Riva's owner hires a
// new waiter on the development shop PC database, through the real shop PC server (dev-server.int.ts), and does with them
// what an owner does on the Staff page: a permission, a new name with the password kept, a suspension, then removal. Each
// run hires its own person (a removed person keeps their username for the history, so a name is never used twice) and
// removes them at the end, as the owner would. Skipped without the development database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevServer, devSkip as skip, type DevServer } from "./dev-server.int.ts";
import { supabaseStaff } from "./staff.ts";
import { errorCode } from "../errors.ts";
import type { StaffDb, StaffMember } from "../staff.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const PASSWORD = "Nour#2026";
let dev: DevServer, owner: StaffDb, waiter: StaffDb, adam: StaffDb;
const name = `nour.${Date.now().toString(36)}`;   // this run's new hire
const nour = async () => (await owner.load()).staff.find((s) => s.username === name) as StaffMember;
const logsIn = (username: string, password: string) => dev.login("riva", username, password).then(() => true, () => false);

before(async () => {
  if (skip) return;
  dev = await startDevServer();
  owner = supabaseStaff(await dev.owner(1), () => {});
  waiter = supabaseStaff(await dev.waiter("riva"), () => {});
  adam = supabaseStaff(await dev.owner(2), () => {});
});
after(async () => { if (!skip) await dev.close(); });

test("hiring: a username used once (capitals ignored), a strong password, owner only; the new person logs in", { skip }, async () => {
  assert.equal(await code(owner.add("WAITER", PASSWORD)), "USERNAME_TAKEN");   // Riva's waiter has it
  assert.equal(await code(owner.add(name, "nour2026")), "WEAK_PASSWORD");
  assert.equal(await code(owner.add("n!", PASSWORD)), "INVALID_VALUE");
  assert.equal(await code(waiter.add(name, PASSWORD)), "NO_PERMISSION");
  const id = await owner.add(` ${name.toUpperCase()} `, PASSWORD);
  const hired = await nour();
  assert.deepEqual(hired, { id, username: name, isOwner: false, isActive: true, permissions: [] });
  assert.equal(await logsIn(name, PASSWORD), true);
  assert.equal((await adam.load()).staff.some((s) => s.username === name), false, "Adam never sees Riva's staff");
});

test("permissions: the owner gives one and takes it back; the owner's own are locked; a waiter gives none", { skip }, async () => {
  const { staff, permissions } = await owner.load();
  const takeOrders = permissions.find((p) => p.code === "take_orders")!.id;
  const me = staff.find((s) => s.isOwner)!;
  assert.deepEqual(me.permissions, permissions.map((p) => p.id), "the owner holds every permission");
  assert.equal(await code(owner.setPermission(me.id, takeOrders, false)), "ADMIN_LOCKED");
  assert.equal(await code(waiter.setPermission((await nour()).id, takeOrders, true)), "NO_PERMISSION");
  await owner.setPermission((await nour()).id, takeOrders, true);
  assert.deepEqual((await nour()).permissions, [takeOrders]);
  await owner.setPermission((await nour()).id, takeOrders, false);
  assert.deepEqual((await nour()).permissions, []);
  assert.equal(await code(owner.setPermission((await nour()).id, 999999, true)), "NOT_FOUND");
});

test("holds: what the Close window asks before it shows Write-off (corrections, 0261), as fn_has_permission answers it", { skip }, async () => {
  const { staff, permissions } = await owner.load();
  const writeOff = permissions.find((p) => p.code === "corrections")!.id;
  const me = staff.find((s) => s.isOwner)!, n = await nour();
  assert.equal(await owner.holds(me.id, "corrections"), true, "the owner holds every permission");
  assert.equal(await waiter.holds(n.id, "corrections"), false, "a new hire holds none");
  await owner.setPermission(n.id, writeOff, true);
  assert.equal(await waiter.holds(n.id, "corrections"), true, "given");
  assert.equal(await waiter.holds(n.id, "take_orders"), false, "only the one given");
  await owner.setPermission(n.id, writeOff, false);
  assert.equal(await waiter.holds(n.id, "corrections"), false, "taken back");
});

test("allowed: every permission's name and the codes this login holds, as holds answers each", { skip }, async () => {
  const { staff, permissions } = await owner.load();
  const me = staff.find((s) => s.isOwner)!, n = await nour();
  const all = await owner.allowed(me.id);
  assert.deepEqual(all.list.map((p) => p.code), permissions.map((p) => p.code), "every permission, with its name");
  assert.deepEqual(all.held, permissions.map((p) => p.code), "the owner holds every permission");
  assert.deepEqual((await waiter.allowed(n.id)).held, [], "a new hire holds none");
  const pay = permissions.find((p) => p.code === "pay_suppliers")!.id;
  await owner.setPermission(n.id, pay, true);
  assert.deepEqual((await waiter.allowed(n.id)).held, ["pay_suppliers"], "only the one given");
  await owner.setPermission(n.id, pay, false);
  assert.deepEqual((await waiter.allowed(n.id)).held, [], "taken back");
});

test("a change with no new password keeps it; a suspended person cannot log in; the owner is never suspended", { skip }, async () => {
  const n = await nour();
  await owner.update(n, { username: name, password: null, isActive: true, removed: false });
  assert.equal(await logsIn(name, PASSWORD), true, "the password was kept");
  await owner.update(n, { username: name, password: null, isActive: false, removed: false });
  assert.equal((await nour()).isActive, false);
  assert.equal(await logsIn(name, PASSWORD), false);
  const me = (await owner.load()).staff.find((s) => s.isOwner)!;
  assert.equal(await code(owner.update(me, { username: me.username, password: null, isActive: false, removed: false })), "ADMIN_LOCKED");
});

test("removal: the person leaves the list for good, keeps their name in the history, and is never brought back", { skip }, async () => {
  const n = await nour();
  await owner.update(n, { username: name, password: null, isActive: false, removed: true });
  assert.equal(await nour(), undefined);
  assert.equal(await logsIn(name, PASSWORD), false);
  assert.equal(await code(owner.update(n, { username: name, password: null, isActive: true, removed: false })), "INVALID_VALUE");
  assert.equal(await code(owner.add(name, PASSWORD)), "USERNAME_TAKEN");
});
