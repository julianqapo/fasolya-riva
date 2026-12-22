// shop-pc/server/src/printing/usb-windows.ts — the USB receipt printers of a Windows shop PC (CLAUDE.md section 2, Which printers;
// sql/RULES.md PRINTER RULE; owner, 2026-12-22): which ones are plugged in, and sending one of them a ticket. printers.ts uses
// it on Windows as it uses /dev/usb/lp0 on Linux.
//   - Found by asking Windows (usb-windows.cs) for the printers it runs with its own USB printer driver (usbprint.sys), which
//     it starts by itself for any standard USB printer; the maker's driver is not needed.
//   - Sent straight to that driver by the same helper (which says why not through Windows' print queue).
//   - The helper is compiled once, the first time it is needed, by the compiler every Windows 10 and 11 has, into the program's
//     data folder (SYSTEM and administrators only). Why not through PowerShell: it took 2 to 6 seconds for every ticket.
// shortcut: a printer that shows itself to Windows as a serial (COM) port, or only through its maker's own driver, is not found.
import { execFile, spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync } from "node:fs";
import { mkdir, readFile, rename, rm } from "node:fs/promises";
import { join } from "node:path";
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

/** The USB printers plugged in, from their device paths and two registry lists: the USB devices and the names of what they print
 *  with. A printer with no serial number has the USB port in its id, as on Linux (printers.ts: usbPrinters). Windows writes that
 *  port in the serial number's place, always with a "&"; a printer that is one part of a bigger device ("mi_00") too. */
export function readUsbPrinters(paths: string[], devices: string, names: string): WindowsUsbPrinter[] {
  const usb = readRegistry(devices), named = [...readRegistry(names).values()];
  return paths.flatMap((device) => {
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

/** One registry list as text; empty when Windows has none: the printer is then shown without its model. */
const readList = (key: string) => new Promise<string>((resolve) => {
  execFile("reg.exe", ["query", `${SYSTEM}\\${key}`, "/s"], { timeout: 10_000, windowsHide: true, maxBuffer: 32 * 1024 * 1024 },
    (e, out) => resolve(e ? "" : out));
});

const run = (cmd: string, args: string[]) => new Promise<string>((resolve, reject) => {
  execFile(cmd, args, { timeout: 60_000, windowsHide: true, maxBuffer: 8 * 1024 * 1024 },
    (e, out, err) => (e ? reject(new Error(`${e.message} ${out} ${err}`.replace(/\s+/g, " ").trim().slice(0, 500))) : resolve(out)));
});

/** The Windows shop PC's USB printers; `dir` is where the helper is kept. */
export function createWindowsUsb(dir: string) {
  let made: Promise<string> | null = null;
  /** The helper's path. Its name carries its source's fingerprint, so an update that changes it makes a new one; it gets that name
   *  only once it is whole, so a PC switched off halfway makes it again. */
  async function make(): Promise<string> {
    const source = fileURLToPath(new URL("usb-windows.cs", import.meta.url));
    const exe = join(dir, `usb-${createHash("sha256").update(await readFile(source)).digest("hex").slice(0, 16)}.exe`);
    if (existsSync(exe)) return exe;
    await mkdir(dir, { recursive: true });
    const half = join(dir, `making-${process.pid}.exe`);
    try {
      await run(join(process.env.SystemRoot ?? "C:\\Windows", "Microsoft.NET", "Framework64", "v4.0.30319", "csc.exe"), ["/nologo", "/target:exe", "/platform:x64", `/out:${half}`, source]);
      await rename(half, exe);
    } finally { await rm(half, { force: true }).catch(() => undefined); }
    return exe;
  }
  // one that could not be made, or was deleted since (a virus scanner), is made again the next time
  const helper = async () => {
    const exe = await (made ??= make().catch((e) => { made = null; throw e; }));
    if (existsSync(exe)) return exe;
    return made = make().catch((e) => { made = null; throw e; });
  };
  /** The device paths of a class plugged in now. */
  const plugged = async (kind: string) => (await run(await helper(), ["list", kind])).split(/\r?\n/).filter(Boolean);
  return {
    plugged,
    async printers(): Promise<WindowsUsbPrinter[]> {
      const paths = await plugged(USB_PRINTERS);
      return paths.length ? readUsbPrinters(paths, ...await Promise.all([readList("Enum\\USB"), readList("Enum\\USBPRINT")])) : [];
    },
    /** Sends the bytes to the printer at that device path; it has `ms` for each piece. */
    write: async (device: string, bytes: Buffer, ms: number) => send(await helper(), device, bytes, ms),
  };
}

const WHY: Record<number, string> = { 2: "the printer did not take the ticket (paper out, off or its cover open)", 3: "the printer is out of paper",
  4: "Windows could not open the printer (unplugged, or another program is using it)" };
/** How long the sender may be silent beyond the printer's own time: Windows starting it on a slow, busy PC. */
const START_MS = 30_000;

/** One ticket through the helper. Resolves only once the printer took it all. */
function send(exe: string, device: string, bytes: Buffer, ms: number): Promise<void> {
  return new Promise((resolve, reject) => {
    const p = spawn(exe, ["send", device, String(ms)], { windowsHide: true });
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
