// shop-pc/server/src/printing/usb-windows.ts — the USB receipt printers of a Windows shop PC (CLAUDE.md section 2, Which printers;
// sql/RULES.md PRINTER RULE; owner, 2026-12-22): which ones are plugged in, and sending one of them a ticket. printers.ts uses
// it on Windows as it uses /dev/usb/lp0 on Linux.
//   - Found in Windows' own list of USB printers (the registry): every printer Windows runs with its own USB printer driver
//     (usbprint.sys), which it starts by itself for any standard USB printer; the maker's driver is not needed.
//   - Sent straight to that driver by usb-windows.ps1 (which says why not through Windows' print queue).
// shortcut: a printer that shows itself to Windows as a serial (COM) port, or only through its maker's own driver, is not found.
import { execFile, spawn } from "node:child_process";
import { fileURLToPath } from "node:url";

/** A USB printer plugged into this Windows PC: its hardware id, its model when Windows knows it, where it is, its device path. */
export type WindowsUsbPrinter = { id: string; connection: "usb"; model: string | null; place: string; device: string };

const SYSTEM = "HKEY_LOCAL_MACHINE\\SYSTEM\\CurrentControlSet";
/** Windows' class of USB printers (GUID_DEVINTERFACE_USBPRINT). */
export const USB_PRINTERS = "{28d78fad-5a12-11d1-ae5b-0000f803a8c2}";

/** `reg query <key> /s` as key → its values; key and value names in lower case (Windows does not tell them apart). */
export function readRegistry(text: string): Map<string, Map<string, string>> {
  const out = new Map<string, Map<string, string>>();
  let values: Map<string, string> | null = null;
  for (const line of text.split(/\r?\n/)) {
    if (/^HKEY_/i.test(line)) out.set(line.trim().toLowerCase(), values = new Map());
    else {
      const m = /^ {4}(.+?) {4}REG_\w+(?: {4}(.*))?$/.exec(line);
      if (m) values?.set(m[1].toLowerCase(), (m[2] ?? "").trim());
    }
  }
  return out;
}

/** The device paths of one class that are plugged in now. Windows keeps every device it ever saw in this list; the ones here now
 *  have "Linked" 1 under them. */
export function pluggedIn(classes: string): string[] {
  const keys = readRegistry(classes);
  return [...keys].flatMap(([key, values]) => {
    const path = values.get("symboliclink");
    return path?.startsWith("\\\\?\\") && Number(keys.get(`${key}\\control`)?.get("linked")) === 1 ? [path] : [];
  });
}

/** The USB printers plugged in, from three registry lists: the printer class, the USB devices and the names of what they print
 *  with. A printer with no serial number has the USB port in its id, as on Linux (printers.ts: usbPrinters). Windows writes that
 *  port in the serial number's place, always with a "&"; a printer that is one part of a bigger device ("mi_00") too. */
export function readUsbPrinters(classes: string, devices: string, names: string): WindowsUsbPrinter[] {
  const usb = readRegistry(devices), named = [...readRegistry(names).values()];
  return pluggedIn(classes).flatMap((device) => {
    const m = /^\\\\\?\\usb#(vid_([0-9a-f]{4})&pid_([0-9a-f]{4})[^#]*)#([^#]+)#/i.exec(device);
    if (!m) return [];
    const [, kind, maker, product, own] = m;
    const place = own.replace(/&/g, "-").replace(/[^A-Za-z0-9._-]/g, "").slice(0, 60);
    if (!place) return [];
    // the printer's name is kept with its printing half; both halves carry the same "container"
    const container = usb.get(`${SYSTEM}\\enum\\usb\\${kind}\\${own}`.toLowerCase())?.get("containerid")?.toLowerCase();
    const half = container && !/^\{0{8}-/.test(container) ? named.find((v) => v.get("containerid")?.toLowerCase() === container) : undefined;
    // "@oem12.inf,%name%;EPSON TM-T20II": the words are after the last ";"
    const words = (half?.get("friendlyname") || half?.get("devicedesc") || "").split(";").pop()!;
    return [{ id: `usb:${maker}:${product}`.toLowerCase() + (own.includes("&") ? "-" : ":") + place, connection: "usb" as const,
      model: words.replace(/[^\x20-\x7e]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 60).trim() || null, place, device }];
  });
}

/** One registry list as text; empty when Windows has none (no USB printer was ever plugged in). */
export const readList = (key: string) => new Promise<string>((resolve) => {
  execFile("reg.exe", ["query", `${SYSTEM}\\${key}`, "/s"], { timeout: 10_000, windowsHide: true, maxBuffer: 32 * 1024 * 1024 },
    (e, out) => resolve(e ? "" : out));
});

export async function windowsUsbPrinters(): Promise<WindowsUsbPrinter[]> {
  const classes = await readList(`Control\\DeviceClasses\\${USB_PRINTERS}`);
  if (!pluggedIn(classes).length) return [];
  return readUsbPrinters(classes, ...await Promise.all([readList("Enum\\USB"), readList("Enum\\USBPRINT")]));
}

const WHY: Record<number, string> = { 2: "the printer did not take the ticket (paper out, off or its cover open)", 3: "the printer is out of paper",
  4: "Windows could not open the printer (unplugged, or another program is using it)" };
/** How long the sender may be silent beyond the printer's own time: Windows starting it on a slow, busy PC. */
const START_MS = 30_000;

/** Sends the bytes to the printer at that device path; it has `ms` for each piece. Resolves only once it took them all. */
export function writeWindowsUsb(device: string, bytes: Buffer, ms: number): Promise<void> {
  return new Promise((resolve, reject) => {
    const p = spawn("powershell.exe", ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", fileURLToPath(new URL("usb-windows.ps1", import.meta.url))],
      { windowsHide: true, env: { ...process.env, FASOLYA_USB_DEVICE: device, FASOLYA_USB_MS: String(ms) } });
    let said = "", late: NodeJS.Timeout;
    const alive = () => { clearTimeout(late); late = setTimeout(() => { p.kill(); reject(new Error(WHY[2])); }, ms + START_MS); };
    alive();
    p.stdout.on("data", alive);
    p.stderr.on("data", (d: Buffer) => { said = (said + d.toString("latin1")).slice(0, 500); });
    p.once("error", (e) => { clearTimeout(late); reject(e); });
    p.once("close", (code) => {
      clearTimeout(late);
      if (code === 0) resolve();
      else reject(new Error([WHY[code ?? -1] ?? `the ticket could not be sent (code ${code})`, said.replace(/\s+/g, " ").trim()].filter(Boolean).join(": ")));
    });
    p.stdin.on("error", () => undefined);   // it ended before reading the ticket: its exit code says why
    p.stdin.end(bytes);
  });
}
