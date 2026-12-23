// shop-pc/server/src/printing/usb-windows.test.ts — USB printers on a Windows shop PC (usb-windows.ts): what Windows' lists say is
// read right (any computer), and the real sender and the real lists (Windows only: .github/workflows/windows-printing.yml runs
// them). A named pipe stands in for the printer, a device no test machine has.
import { after, test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { mkdtempSync, readdirSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { createServer, type AddressInfo, type Socket } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { reportTo } from "../tablets/guard.ts";
import { startPrinting } from "./print.ts";
import { createPrinters } from "./printers.ts";
import { createHelper, createWindowsUsb, inTurn, readUsbPrinters, USB_PRINTERS, within } from "./usb-windows.ts";

const ROOT = "HKEY_LOCAL_MACHINE\\SYSTEM\\CurrentControlSet";
/** Where a printer is plugged in, as Windows writes it. */
const port = (n: number) => `PCIROOT(0)#PCI(1400)#USBROOT(0)#USB(${n})`;
/** A printer's device path as Windows gives it. */
const path = (own: string) => `\\\\?\\USB#${own}#${USB_PRINTERS}`;
const inEnum = (path: string, container: string, desc: string) =>
  [`${ROOT}\\Enum\\${path}`, `    DeviceDesc    REG_SZ    ${desc}`, `    ContainerID    REG_SZ    ${container}`, ""].join("\r\n");
const BOX = "{6a1f0000-1111-2222-3333-444455556666}", NONE = "{00000000-0000-0000-ffff-ffffffffffff}";

test("the USB printers plugged into a Windows PC: by maker, model and serial number, or by the port of one without", () => {
  const paths = ["VID_04B8&PID_0202#X5ZK001", "VID_0416&PID_5011#6&2b1c&0&3", "VID_0519&PID_0003&MI_00#7&aa&0&0000"].map((x, i) => ({ device: path(x), where: i === 2 ? "" : port(i + 1) }));
  const found = readUsbPrinters(paths,
    [inEnum("USB\\VID_04B8&PID_0202\\X5ZK001", BOX, "@usbprint.inf,%x%;USB Printing Support"), inEnum("USB\\VID_0416&PID_5011\\6&2b1c&0&3", NONE, "x")].join("\r\n"),
    [inEnum("USBPRINT\\SOMEOTHER\\1", NONE, "Not this one"), inEnum("USBPRINT\\EPSONTM-T20II\\7&1&0&USB001", BOX.toUpperCase(), "@oem1.inf,%y%;EPSON TM-T20II")].join("\r\n"));
  assert.deepEqual(found.map((p) => [p.id, p.model]), [["usb:04b8:0202:X5ZK001", "EPSON TM-T20II"], ["usb:0416:5011-0.1400.0.2", null], ["usb:0519:0003-7-aa-0-0000", null]],
    "one in no known container has no borrowed name");
  assert.equal(found[0].device, path("VID_04B8&PID_0202#X5ZK001"));
  for (const p of found) assert.match(p.id, /^(net|usb):[A-Za-z0-9._:-]{1,96}$/, "an id the database takes (printer_hardware_check)");
});

test("lists that are empty or garbage give no printer and never fail", () => {
  for (const bad of ["", "garbage", "\\\\?\\USB#x", "\0\xff".repeat(1000), path("VID_ZZZZ&PID_1#A"), path("VID_04B8&PID_0202#///")]) assert.deepEqual(readUsbPrinters([{ device: bad, where: bad }], bad, bad), []);
  const [p] = readUsbPrinters([{ device: path("VID_04B8&PID_0202#A1"), where: "((((" }], "ERROR: not found\r\n    ContainerID    REG_SZ    x", "\0\xff".repeat(1000));
  assert.deepEqual([p.id, p.model], ["usb:04b8:0202:A1", null], "names that cannot be read never hide the printer");
});

test("USB printers that cannot be read never hide the network ones", async () => {
  const printers = createPrinters({ addresses: () => [], usb: async () => { throw new Error("no helper"); } });
  assert.deepEqual(await printers.found(), []);
  await assert.rejects(printers.send("usb:04b8:0202:A1", Buffer.from("x")), /no helper/);
});

test("a ticket goes to the printer with its id and no other; one unplugged is refused before anything is sent", async () => {
  const at = (own: string) => readUsbPrinters([{ device: path(own), where: "" }], "", "")[0];
  let plugged = [at("VID_0416&PID_5011#6&1&0&1"), at("VID_0416&PID_5011#6&1&0&2")];
  const sent: [string, string][] = [];
  const printers = createPrinters({ addresses: () => [], usb: async () => plugged, writeUsb: async (device, b) => { sent.push([device, b.toString()]); } });
  const [kitchen, bar] = await printers.found();
  await printers.send(bar.id, Buffer.from("cola"));
  assert.deepEqual(sent, [[plugged[1].device, "cola"]]);
  plugged = [plugged[1]];
  await assert.rejects(printers.send(kitchen.id, Buffer.from("grill")), /not plugged into this PC/);
  assert.equal(sent.length, 1);
});

test("two of one model with the same serial number: each keeps its own tickets, whichever Windows gives the number to", async () => {
  const SAME = "VID_0416&PID_5011#12345678", OTHER = "VID_0416&PID_5011#6&2b1c&0&9";
  let list: { device: string; where: string }[] = [];
  const at = (own: string, n: number) => ({ device: path(own), where: port(n) });
  const sent: string[] = [];
  const printers = createPrinters({ addresses: () => [], usb: async () => readUsbPrinters(list, "", ""),
    writeUsb: async (device, b) => { sent.push(`${b.toString()} at ${list.find((x) => x.device === device)!.where.slice(-6)}`); } });
  list = [at(SAME, 3)];
  assert.deepEqual((await printers.found()).map((p) => p.id), ["usb:0416:5011:12345678"], "alone it goes by its number, on any port");
  list = [at(SAME, 3), at(OTHER, 4)];
  const [kitchen, bar] = (await printers.found()).map((p) => p.id);
  assert.deepEqual([kitchen, bar], ["usb:0416:5011-0.1400.0.3", "usb:0416:5011-0.1400.0.4"]);
  list = [at(SAME, 4), at(OTHER, 3)];                     // a restart: Windows met the bar's first
  await printers.send(kitchen, Buffer.from("grill")); await printers.send(bar, Buffer.from("cola"));
  list = [at(SAME, 4)];                                   // the kitchen's is off: the bar's has the number alone
  await printers.send(bar, Buffer.from("tea"));
  await assert.rejects(printers.send(kitchen, Buffer.from("lost?")), /not plugged into this PC/);
  assert.deepEqual(sent, ["grill at USB(3)", "cola at USB(4)", "tea at USB(4)"]);
  list = [at(SAME, 3), at("VID_0416&PID_5011#87654321", 4)];
  assert.deepEqual((await printers.found()).map((p) => p.id), ["usb:0416:5011:12345678", "usb:0416:5011:87654321"], "two real numbers: nothing changes");
});

test("one paper at a time per printer, also after one failed; another printer does not wait", async () => {
  const turn = inTurn(), said: string[] = [];
  const job = (name: string, ms: number, fails = false) => async () => {
    said.push(`${name} starts`); await new Promise((r) => setTimeout(r, ms)); said.push(`${name} ends`);
    if (fails) throw new Error("paper out");
  };
  const all = await Promise.allSettled([turn("kitchen", job("grill", 60, true)), turn("kitchen", job("test", 1)), turn("bar", job("cola", 1))]);
  assert.deepEqual(all.map((x) => x.status), ["rejected", "fulfilled", "fulfilled"]);
  assert.deepEqual(said.filter((x) => !x.startsWith("cola")), ["grill starts", "grill ends", "test starts", "test ends"]);
  assert.ok(said.indexOf("cola ends") < said.indexOf("grill ends"));
});

test("the helper: made once for everyone who asks; one that fails or is deleted is not made again at once, and the developer is told", async () => {
  const folder = mkdtempSync(join(tmpdir(), "fasolya-helper-")), told: string[] = [];
  reportTo(async (what, e) => { told.push(`${what}: ${e.message}`); return true; });
  try {
    let made = 0, works = false;
    const opts = { againMs: 200, compile: async (_s: string, exe: string) => { made++; await new Promise((r) => setTimeout(r, 10)); if (!works) throw new Error("refused"); writeFileSync(exe, "x"); } };
    const helper = createHelper(join(folder, "usb"), opts);
    const ask = () => Promise.allSettled([helper(), helper(), helper()]).then((x) => x.map((y) => y.status[0]).join(""));
    assert.equal(await ask(), "rrr"); assert.equal(await ask(), "rrr");
    assert.equal(made, 1, "a ticket's next tries do not compile again");
    assert.deepEqual(told, ["making the USB printing helper: refused"]);
    works = true; await new Promise((r) => setTimeout(r, 250));
    assert.equal(await ask(), "fff"); assert.equal(made, 2, "a while later it is, once");
    const exe = await helper(); rmSync(exe);              // the antivirus deletes it at once
    assert.equal(await ask(), "rrr"); assert.equal(made, 2);
    assert.match(told[1], /deleted/);
    await new Promise((r) => setTimeout(r, 250));
    assert.equal(await ask(), "fff"); assert.equal(made, 3);
    assert.equal(await createHelper(join(folder, "usb"), opts)(), exe); assert.equal(made, 3, "the next start uses the one that is there");
  } finally { reportTo(null); rmSync(folder, { recursive: true, force: true }); }
});

test("a helper that cannot be used while a ticket waits reaches the developer, not only this PC's own log", async () => {
  const told: string[] = [];
  reportTo(async (what) => { told.push(what); return true; });
  try {
    const printers = createPrinters({ addresses: () => [], usb: async () => { throw new Error("blocked"); } });
    await assert.rejects(printers.send("usb:04b8:0202:A1", Buffer.from("x")), /blocked/);
    assert.deepEqual(told, ["looking for USB printers"]);
  } finally { reportTo(null); }
});

test("USB printers that take long to answer: the Printers page still gets the network ones, and other printers' new orders do not wait", async () => {
  const net = createServer((c) => { c.on("error", () => undefined); c.resume(); });
  await new Promise<void>((r) => net.listen(0, "127.0.0.1", r));
  const held = () => new Promise<never>(() => undefined);
  try {
    const port = (net.address() as AddressInfo).port, id = "net:00:11:62:aa:bb:01";
    const printers = createPrinters({ addresses: () => [{ host: "127.0.0.1", port }], numberAt: async () => id.slice(4), model: async () => null, usb: held, usbLookMs: 100, sendMs: 200 });
    assert.deepEqual((await printers.found()).map((p) => p.id), [id]);

    // the worker itself: a USB ticket waits for its printer, and an order for the kitchen comes meanwhile
    const job = (n: number, hardware: string) => ({ id_reservation: n, place: n, order_type: "dine_in", lines: [{ id: n, name: { en: "Grill" }, quantity: 1, note: null, cancelled: false,
      printers: [{ hardware_id: hardware, name: hardware, paper_mm: 80 }] }] });
    const jobs = [job(1, "usb:1:1:A")], marked: number[] = [];
    let printed: () => void; const kitchen = new Promise<void>((r) => { printed = r; });
    const worker = startPrinting({ source: { jobs: async () => jobs.filter((j) => !marked.includes(j.id_reservation)), mark: async (ids: number[]) => { marked.push(...ids); }, bills: async () => ({ printer: null, bills: [] }), markBill: async () => undefined },
      zone: async () => null, type: () => "restaurant", log: () => undefined, sleepMs: 20, send: async (to: string, b: Buffer) => { if (to === "net") printed(); else await printers.send(to, b); } } as unknown as Parameters<typeof startPrinting>[0]);
    await new Promise((r) => setTimeout(r, 50));
    jobs.push(job(2, "net")); worker.wake();
    try { await within(kitchen, 3_000, "the kitchen's order waited for the USB printer"); assert.ok(!marked.includes(1), "the USB ticket is not lost: it waits for the next round"); } finally { await worker.stop(); }
  } finally { net.close(); }
});

test("a helper still being made: a look and a ticket give up in their time, and it goes on being made, once", async () => {
  const folder = mkdtempSync(join(tmpdir(), "fasolya-slow-"));
  try {
    let made = 0, finish = () => {};
    const usb = createWindowsUsb(folder, { compile: (_s, exe) => { made++; return new Promise<void>((r) => { finish = () => { writeFileSync(exe, "x"); r(); }; }); } });
    usb.prepare();
    for (let i = 0; i < 100 && !made; i++) await new Promise((r) => setTimeout(r, 10));
    await assert.rejects(usb.printers(30), /still being made/); await assert.rejects(usb.printers(30), /still being made/);
    finish();
    for (let i = 0; i < 100 && !readdirSync(folder).some((f) => f.startsWith("usb-")); i++) await new Promise((r) => setTimeout(r, 10));
    assert.match(readdirSync(folder).join(), /^usb-[0-9a-f]{16}\.exe$/); assert.equal(made, 1);
  } finally { rmSync(folder, { recursive: true, force: true }); }
});

const onWindows = { skip: process.platform === "win32" ? false : "needs Windows" };
const dir = mkdtempSync(join(tmpdir(), "fasolya-usb-")), windows = createWindowsUsb(dir);   // a folder of its own, so the helper is really made here
after(() => rmSync(dir, { recursive: true, force: true }));

/** A pipe where a printer would be; `reads` false: a printer that takes nothing. */
async function pipe(reads: boolean) {
  const name = `\\\\.\\pipe\\fasolya-${process.pid}-${Math.random().toString(36).slice(2)}`, got: Buffer[] = [], open = new Set<Socket>();
  const server = createServer({ pauseOnConnect: !reads }, (s) => { open.add(s); s.on("error", () => undefined); if (reads) s.on("data", (d) => got.push(d)); });
  await new Promise<void>((r) => server.listen(name, r));
  return { path: name, got: () => Buffer.concat(got), close: () => new Promise((r) => { for (const s of open) s.destroy(); server.close(r); }) };
}

test("Windows: the printer gets every byte of the ticket, in order", onWindows, async (t) => {
  const p = await pipe(true);
  try {
    const ticket = Buffer.from(Array.from({ length: 200_001 }, (_, i) => (i * 7 + (i >> 8)) & 255));   // every byte value, also 0x1a and 0x0d 0x0a
    let t0 = Date.now();
    await windows.plugged(USB_PRINTERS);
    t.diagnostic(`making the helper took ${Date.now() - t0} ms`); t0 = Date.now();
    await windows.write(p.path, ticket, 5_000);
    t.diagnostic(`a ticket took ${Date.now() - t0} ms`);
    assert.match(readdirSync(dir).join(), /^usb-[0-9a-f]{16}\.exe$/, "one helper, nothing half made");
    for (let i = 0; i < 100 && p.got().length < ticket.length; i++) await new Promise((r) => setTimeout(r, 20));
    assert.ok(p.got().equals(ticket), `${p.got().length} of ${ticket.length} bytes`);
  } finally { await p.close(); }
});

test("Windows: a printer that takes nothing fails within its time; one that is gone fails at once", onWindows, async () => {
  const p = await pipe(false);
  try { await assert.rejects(windows.write(p.path, Buffer.alloc(4 * 1024 * 1024, 65), 500), /did not take the ticket/); } finally { await p.close(); }
  await assert.rejects(windows.write(path("VID_0000&PID_0000#none"), Buffer.from("x"), 500), /could not open the printer.*Windows error \d+/);
});

test("Windows: a class's plugged-in devices are the ones Windows itself says are there", onWindows, async (t) => {
  const DISKS = "{53f56307-b6bf-11d0-94f2-00a0c91efb8b}";   // disks: every PC has one, and they are listed exactly as printers are
  const ours = (await windows.plugged(DISKS)).map((x) => x.device.split("#").slice(1, 3).join("\\").toUpperCase()).sort();
  const theirs = execFileSync("powershell.exe", ["-NoProfile", "-Command", "Get-PnpDevice -Class DiskDrive -PresentOnly | ForEach-Object InstanceId"], { encoding: "utf8" })
    .split(/\r?\n/).filter(Boolean).map((x) => x.split("\\").slice(1).join("\\").toUpperCase()).sort();
  t.diagnostic(`disks: ${theirs.join(", ")}`);
  assert.ok(theirs.length > 0);
  assert.deepEqual(ours, theirs);
  assert.deepEqual(await windows.printers(), [], "a test machine has no USB printer");
});

test("Windows: where a device is plugged in is what Windows itself says", onWindows, async (t) => {
  // disks, network cards, screens, keyboards, HID devices, USB hubs and controllers: whichever this PC has
  const KINDS = ["{53f56307-b6bf-11d0-94f2-00a0c91efb8b}", "{cac88484-7515-4c03-82e6-71a87abac361}", "{e6f07b5f-ee97-4a90-b076-33f57bf4eaa7}", "{884b96c3-56ef-11d1-bc8c-00a0c91405dd}",
    "{4d1e55b2-f16f-11cf-88cb-001111000030}", "{f18a0e88-c30c-11d0-8815-00a0c906bed8}", "{3abf6f2d-71c4-462a-8a92-1e6861e6af27}", "{2accfe60-c130-11d2-b082-00a0c91efb8b}"];
  const ours = (await Promise.all(KINDS.map((k) => windows.plugged(k)))).flat().map((x) => ({ id: x.device.slice(4).split("#").slice(0, 3).join("\\").toUpperCase(), where: x.where }));
  const theirs = new Map(execFileSync("powershell.exe", ["-NoProfile", "-Command",
    "Get-PnpDevice -PresentOnly | Get-PnpDeviceProperty -KeyName DEVPKEY_Device_LocationPaths | ForEach-Object { $_.InstanceId + [char]9 + @($_.Data)[0] }"], { encoding: "utf8", maxBuffer: 32e6 })
    .split(/\r?\n/).filter(Boolean).map((l) => { const [id, where = ""] = l.split("\t"); return [id.toUpperCase(), where] as const; }));
  t.diagnostic(ours.map((x) => `${x.id} at ${x.where || "?"}`).join("\n"));
  for (const x of ours) if (theirs.has(x.id)) assert.equal(x.where, theirs.get(x.id), x.id);
});

test("Windows: two papers for one printer: the second starts only when the first is done", onWindows, async () => {
  let open = 0, most = 0, papers = 0;
  const name = `\\\\.\\pipe\\fasolya-two-${process.pid}`;
  const server = createServer((s) => { most = Math.max(most, ++open); papers++; s.on("error", () => undefined); s.on("data", () => undefined); s.on("close", () => { open--; }); });
  await new Promise<void>((r) => server.listen(name, r));
  try {
    await Promise.all([1, 2, 3].map(() => windows.write(name, Buffer.alloc(2 * 1024 * 1024, 65), 5_000)));
    assert.deepEqual([papers, most], [3, 1]);
  } finally { await new Promise((r) => server.close(r)); }
});

test("Windows: an antivirus that holds the new helper for a moment is waited for", onWindows, async () => {
  const folder = mkdtempSync(join(tmpdir(), "fasolya-held-"));
  try {
    const helper = createHelper(folder, { compile: async (_s, exe) => {
      writeFileSync(exe, "x");
      // opened so that nobody else may touch it, for 2 seconds
      const p = spawn("powershell.exe", ["-NoProfile", "-Command", `$f=[IO.File]::Open('${exe}','Open','Read','None'); 'held'; Start-Sleep 2; $f.Close()`]);
      await new Promise((r) => p.stdout.once("data", r));
      assert.throws(() => renameSync(exe, `${exe}2`), /EPERM|EACCES|EBUSY/, "it is really held");
    } });
    assert.match(await helper(), /usb-[0-9a-f]{16}\.exe$/);
  } finally { rmSync(folder, { recursive: true, force: true }); }
});

test("Windows: the helper is made when the program starts, before anybody asks for a printer", onWindows, async () => {
  const folder = mkdtempSync(join(tmpdir(), "fasolya-start-"));
  createPrinters({ addresses: () => [], helperDir: join(folder, "usb-printing") });
  const there = () => { try { return readdirSync(join(folder, "usb-printing")).join(); } catch { return ""; } };
  for (let i = 0; i < 300 && !/^usb-[0-9a-f]{16}\.exe$/.test(there()); i++) await new Promise((r) => setTimeout(r, 100));
  assert.match(there(), /^usb-[0-9a-f]{16}\.exe$/);
  rmSync(folder, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 });
});
