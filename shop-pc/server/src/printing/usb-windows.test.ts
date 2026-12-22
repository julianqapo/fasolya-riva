// shop-pc/server/src/printing/usb-windows.test.ts — USB printers on a Windows shop PC (usb-windows.ts): what Windows' lists say is
// read right (any computer), and the real sender and the real lists (Windows only: .github/workflows/windows-printing.yml runs
// them). A named pipe stands in for the printer, a device no test machine has.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createServer, type Socket } from "node:net";
import { createPrinters } from "./printers.ts";
import { pluggedIn, readList, readRegistry, readUsbPrinters, USB_PRINTERS, windowsUsbPrinters, writeWindowsUsb } from "./usb-windows.ts";

const ROOT = "HKEY_LOCAL_MACHINE\\SYSTEM\\CurrentControlSet";
/** A printer in the class list as reg.exe writes it. */
const inClass = (own: string, linked: boolean | null) => {
  const key = `${ROOT}\\Control\\DeviceClasses\\${USB_PRINTERS}\\##?#USB#${own}#${USB_PRINTERS}`;
  return [key, `    DeviceInstance    REG_SZ    USB\\${own.replace("#", "\\")}`, "", `${key}\\#`, `    SymbolicLink    REG_SZ    \\\\?\\USB#${own}#${USB_PRINTERS}`, "",
    ...(linked === null ? [] : [`${key}\\#\\Control`, `    Linked    REG_DWORD    0x${linked ? 1 : 0}`, ""])].join("\r\n");
};
const inEnum = (path: string, container: string, desc: string) =>
  [`${ROOT}\\Enum\\${path}`, `    DeviceDesc    REG_SZ    ${desc}`, `    ContainerID    REG_SZ    ${container}`, ""].join("\r\n");
const BOX = "{6a1f0000-1111-2222-3333-444455556666}", NONE = "{00000000-0000-0000-ffff-ffffffffffff}";

test("the USB printers plugged into a Windows PC: by maker, model and serial number, or by the port of one without", () => {
  const classes = [inClass("VID_04B8&PID_0202#X5ZK001", true), inClass("VID_0416&PID_5011#6&2b1c&0&3", true),
    inClass("VID_0519&PID_0003&MI_00#7&aa&0&0000", true), inClass("VID_1111&PID_2222#GONE", null), inClass("VID_1111&PID_3333#OFF", false)].join("\r\n");
  const found = readUsbPrinters(classes,
    [inEnum("USB\\VID_04B8&PID_0202\\X5ZK001", BOX, "@usbprint.inf,%x%;USB Printing Support"), inEnum("USB\\VID_0416&PID_5011\\6&2b1c&0&3", NONE, "x")].join("\r\n"),
    [inEnum("USBPRINT\\SOMEOTHER\\1", NONE, "Not this one"), inEnum("USBPRINT\\EPSONTM-T20II\\7&1&0&USB001", BOX.toUpperCase(), "@oem1.inf,%y%;EPSON TM-T20II")].join("\r\n"));
  assert.deepEqual(found.map((p) => [p.id, p.model]), [["usb:04b8:0202:X5ZK001", "EPSON TM-T20II"], ["usb:0416:5011-6-2b1c-0-3", null], ["usb:0519:0003-7-aa-0-0000", null]],
    "one unplugged is not listed; one in no known container has no borrowed name");
  assert.equal(found[0].device, `\\\\?\\USB#VID_04B8&PID_0202#X5ZK001#${USB_PRINTERS}`);
  for (const p of found) assert.match(p.id, /^(net|usb):[A-Za-z0-9._:-]{1,96}$/, "an id the database takes (printer_hardware_check)");
});

test("lists that are empty or garbage give no printer and never fail", () => {
  for (const bad of ["", "ERROR: The system was unable to find the specified registry key", "    SymbolicLink    REG_SZ    \\\\?\\USB#x", `HKEY_X\r\n    SymbolicLink    REG_SZ`,
    "\0\xff".repeat(1000), inClass("VID_ZZZZ&PID_1#A", true), inClass("VID_04B8&PID_0202#///", true)]) {
    assert.deepEqual(readUsbPrinters(bad, bad, bad), []);
  }
});

test("a ticket goes to the printer with its id and no other; one unplugged is refused before anything is sent", async () => {
  const at = (own: string) => readUsbPrinters(inClass(own, true), "", "")[0];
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

/** A pipe where a printer would be; `reads` false: a printer that takes nothing. */
async function pipe(reads: boolean) {
  const path = `\\\\.\\pipe\\fasolya-${process.pid}-${Math.random().toString(36).slice(2)}`, got: Buffer[] = [], open = new Set<Socket>();
  const server = createServer({ pauseOnConnect: !reads }, (s) => { open.add(s); s.on("error", () => undefined); if (reads) s.on("data", (d) => got.push(d)); });
  await new Promise<void>((r) => server.listen(path, r));
  return { path, got: () => Buffer.concat(got), close: () => new Promise((r) => { for (const s of open) s.destroy(); server.close(r); }) };
}

test("Windows: the printer gets every byte of the ticket, in order", onWindows, async (t) => {
  const p = await pipe(true);
  try {
    const ticket = Buffer.from(Array.from({ length: 200_001 }, (_, i) => (i * 7 + (i >> 8)) & 255));   // every byte value, also 0x1a and 0x0d 0x0a
    const t0 = Date.now();
    await writeWindowsUsb(p.path, ticket, 5_000);
    t.diagnostic(`a ticket took ${Date.now() - t0} ms`);
    for (let i = 0; i < 100 && p.got().length < ticket.length; i++) await new Promise((r) => setTimeout(r, 20));
    assert.ok(p.got().equals(ticket), `${p.got().length} of ${ticket.length} bytes`);
  } finally { await p.close(); }
});

test("Windows: a printer that takes nothing fails within its time; one that is gone fails at once", onWindows, async () => {
  const p = await pipe(false);
  try { await assert.rejects(writeWindowsUsb(p.path, Buffer.alloc(4 * 1024 * 1024, 65), 500), /did not take the ticket/); } finally { await p.close(); }
  await assert.rejects(writeWindowsUsb(`\\\\?\\usb#vid_0000&pid_0000#none#${USB_PRINTERS}`, Buffer.from("x"), 500), /could not open the printer.*Windows error \d+/);
});

test("Windows: its own lists are read: a class's plugged-in devices are the ones Windows itself says are there", onWindows, async (t) => {
  const DISKS = "{53f56307-b6bf-11d0-94f2-00a0c91efb8b}";   // disks: every PC has one, and they are listed exactly as printers are
  const ours = pluggedIn(await readList(`Control\\DeviceClasses\\${DISKS}`)).map((x) => x.split("#").slice(1, 3).join("\\").toUpperCase()).sort();
  const theirs = execFileSync("powershell.exe", ["-NoProfile", "-Command", "Get-PnpDevice -Class DiskDrive -PresentOnly | ForEach-Object InstanceId"], { encoding: "utf8" })
    .split(/\r?\n/).filter(Boolean).map((x) => x.split("\\").slice(1).join("\\").toUpperCase()).sort();
  t.diagnostic(`disks: ${theirs.join(", ")}`);
  assert.ok(theirs.length > 0);
  assert.deepEqual(ours, theirs);
  assert.ok(readRegistry(await readList("Enum\\USB")) instanceof Map);
  assert.deepEqual(await windowsUsbPrinters(), [], "a test machine has no USB printer");
});
