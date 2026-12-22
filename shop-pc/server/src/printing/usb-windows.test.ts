// shop-pc/server/src/printing/usb-windows.test.ts — USB printers on a Windows shop PC (usb-windows.ts): what Windows' lists say is
// read right (any computer), and the real sender and the real lists (Windows only: .github/workflows/windows-printing.yml runs
// them). A named pipe stands in for the printer, a device no test machine has.
import { after, test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readdirSync, rmSync } from "node:fs";
import { createServer, type Socket } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createPrinters } from "./printers.ts";
import { createWindowsUsb, readUsbPrinters, USB_PRINTERS } from "./usb-windows.ts";

const ROOT = "HKEY_LOCAL_MACHINE\\SYSTEM\\CurrentControlSet";
/** A printer's device path as Windows gives it. */
const path = (own: string) => `\\\\?\\USB#${own}#${USB_PRINTERS}`;
const inEnum = (path: string, container: string, desc: string) =>
  [`${ROOT}\\Enum\\${path}`, `    DeviceDesc    REG_SZ    ${desc}`, `    ContainerID    REG_SZ    ${container}`, ""].join("\r\n");
const BOX = "{6a1f0000-1111-2222-3333-444455556666}", NONE = "{00000000-0000-0000-ffff-ffffffffffff}";

test("the USB printers plugged into a Windows PC: by maker, model and serial number, or by the port of one without", () => {
  const paths = ["VID_04B8&PID_0202#X5ZK001", "VID_0416&PID_5011#6&2b1c&0&3", "VID_0519&PID_0003&MI_00#7&aa&0&0000"].map(path);
  const found = readUsbPrinters(paths,
    [inEnum("USB\\VID_04B8&PID_0202\\X5ZK001", BOX, "@usbprint.inf,%x%;USB Printing Support"), inEnum("USB\\VID_0416&PID_5011\\6&2b1c&0&3", NONE, "x")].join("\r\n"),
    [inEnum("USBPRINT\\SOMEOTHER\\1", NONE, "Not this one"), inEnum("USBPRINT\\EPSONTM-T20II\\7&1&0&USB001", BOX.toUpperCase(), "@oem1.inf,%y%;EPSON TM-T20II")].join("\r\n"));
  assert.deepEqual(found.map((p) => [p.id, p.model]), [["usb:04b8:0202:X5ZK001", "EPSON TM-T20II"], ["usb:0416:5011-6-2b1c-0-3", null], ["usb:0519:0003-7-aa-0-0000", null]],
    "one in no known container has no borrowed name");
  assert.equal(found[0].device, path("VID_04B8&PID_0202#X5ZK001"));
  for (const p of found) assert.match(p.id, /^(net|usb):[A-Za-z0-9._:-]{1,96}$/, "an id the database takes (printer_hardware_check)");
});

test("lists that are empty or garbage give no printer and never fail", () => {
  for (const bad of ["", "garbage", "\\\\?\\USB#x", "\0\xff".repeat(1000), path("VID_ZZZZ&PID_1#A"), path("VID_04B8&PID_0202#///")]) assert.deepEqual(readUsbPrinters([bad], bad, bad), []);
  const [p] = readUsbPrinters([path("VID_04B8&PID_0202#A1")], "ERROR: not found\r\n    ContainerID    REG_SZ    x", "\0\xff".repeat(1000));
  assert.deepEqual([p.id, p.model], ["usb:04b8:0202:A1", null], "names that cannot be read never hide the printer");
});

test("USB printers that cannot be read never hide the network ones", async () => {
  const printers = createPrinters({ addresses: () => [], usb: async () => { throw new Error("no helper"); } });
  assert.deepEqual(await printers.found(), []);
  await assert.rejects(printers.send("usb:04b8:0202:A1", Buffer.from("x")), /no helper/);
});

test("a ticket goes to the printer with its id and no other; one unplugged is refused before anything is sent", async () => {
  const at = (own: string) => readUsbPrinters([path(own)], "", "")[0];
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
  const ours = (await windows.plugged(DISKS)).map((x) => x.split("#").slice(1, 3).join("\\").toUpperCase()).sort();
  const theirs = execFileSync("powershell.exe", ["-NoProfile", "-Command", "Get-PnpDevice -Class DiskDrive -PresentOnly | ForEach-Object InstanceId"], { encoding: "utf8" })
    .split(/\r?\n/).filter(Boolean).map((x) => x.split("\\").slice(1).join("\\").toUpperCase()).sort();
  t.diagnostic(`disks: ${theirs.join(", ")}`);
  assert.ok(theirs.length > 0);
  assert.deepEqual(ours, theirs);
  assert.deepEqual(await windows.printers(), [], "a test machine has no USB printer");
});
