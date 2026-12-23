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
import { mkdir, readFile, rm } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { failed } from "../tablets/guard.ts";
import { renameWhenFree } from "../updates/releases.ts";

/** A USB printer plugged into this Windows PC: its hardware id, its model when Windows knows it, where it is, its device path;
 *  `also` is its id by the USB port, for one that is not known by it now. */
export type WindowsUsbPrinter = { id: string; also: string; connection: "usb"; model: string | null; place: string; device: string };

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

/** A device plugged in now: its device path, and where it is plugged in ("PCIROOT(0)#PCI(1400)#USBROOT(0)#USB(3)"; "" when unknown). */
export type Plugged = { device: string; where: string };

/** The USB printers plugged in, from what the helper lists and two registry lists: the USB devices and the names of what they print
 *  with. A printer with no serial number has the USB port in its id, as on Linux (printers.ts: usbPrinters); Windows then writes
 *  something of its own, always with a "&", in the serial number's place (also for one that is a part of a bigger device, "mi_00").
 *  Two of one model, one with a serial number and one without, both go by their port. Why: when a maker gave both the same number,
 *  Windows leaves it to whichever it meets first. Example: after a restart the bar's printer got the number saved as "Kitchen",
 *  and the grills printed at the bar. `also` finds one of the two again when the other is off and it has the number alone. */
export function readUsbPrinters(plugged: Plugged[], devices: string, names: string): WindowsUsbPrinter[] {
  const usb = readRegistry(devices), named = [...readRegistry(names).values()];
  const found = plugged.flatMap(({ device, where }) => {
    const m = /^\\\\\?\\usb#(vid_([0-9a-f]{4})&pid_([0-9a-f]{4})[^#]*)#([^#]+)#/i.exec(device);
    if (!m) return [];
    const [, kind, maker, product, own] = m;
    const text = own.replace(/&/g, "-").replace(/[^A-Za-z0-9._-]/g, "").slice(0, 60);
    if (!text) return [];
    // the numbers of the way to the port, "0.1400.0.3"; the end counts most, so a long one loses its start
    const port = [...where.matchAll(/\(([A-Za-z0-9_]+)\)/g)].map((x) => x[1]).join(".").slice(-60);
    // the printer's name is kept with its printing half; both halves carry the same "container"
    const container = usb.get(`${SYSTEM}\\enum\\usb\\${kind}\\${own}`.toLowerCase())?.get("containerid")?.toLowerCase();
    const half = container && !/^\{0{8}-/.test(container) ? named.find((v) => v.get("containerid")?.toLowerCase() === container) : undefined;
    // "@oem12.inf,%name%;EPSON TM-T20II": the words are after the last ";"
    const words = (half?.get("friendlyname") || half?.get("devicedesc") || "").split(";").pop()!;
    return [{ kind: `usb:${maker}:${product}`.toLowerCase(), serial: own.includes("&") ? null : text, port, text, device,
      model: words.replace(/[^\x20-\x7e]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 60).trim() || null }];
  });
  return found.map(({ kind, serial, port, text, device, model }) => {
    const unsure = serial !== null && port !== "" && found.some((o) => o.kind === kind && o.serial === null);
    const place = port || text, byPort = `${kind}-${place}`;
    return { id: serial === null || unsure ? byPort : `${kind}:${serial}`, also: byPort, connection: "usb" as const, model, place, device };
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

/** Runs one job after another for the same key; other keys do not wait. Why: Windows lets two programs write to one USB printer at
 *  once. Example: someone tapped Print test while the kitchen's ticket was printing; pieces of both came out mixed, and the
 *  order counted as printed. */
export function inTurn() {
  const last = new Map<string, Promise<unknown>>();
  return <T>(key: string, job: () => Promise<T>): Promise<T> => {
    const mine = (last.get(key) ?? Promise.resolve()).then(job), ended = mine.catch(() => undefined);
    last.set(key, ended);
    void ended.then(() => { if (last.get(key) === ended) last.delete(key); });
    return mine;
  };
}

/** The answer, or a failure once `ms` have passed; what was asked goes on by itself. */
export function within<T>(answer: Promise<T>, ms: number, late: string): Promise<T> {
  let timer: NodeJS.Timeout;
  return Promise.race([answer, new Promise<never>((_, no) => { timer = setTimeout(() => no(new Error(late)), ms); })]).finally(() => clearTimeout(timer));
}

/** How long a look for the Printers page, and a ticket, wait for a helper that is still being made; it goes on being made. Why: the
 *  page gives up after 20 seconds, and the print worker starts no new round before every printer is done. Example: an antivirus
 *  held the new helper for a minute; the page showed no printer at all, and the kitchen's network printer got no new order. */
export const LOOK_MS = 12_000, TICKET_MS = 5_000;
const NOT_READY = "the USB printing helper is still being made (an antivirus may be holding it)";

/** Windows' own compiler, on every Windows 10 and 11. */
const compile = (source: string, exe: string): Promise<unknown> =>
  run(join(process.env.SystemRoot ?? "C:\\Windows", "Microsoft.NET", "Framework64", "v4.0.30319", "csc.exe"), ["/nologo", "/target:exe", "/platform:x64", `/out:${exe}`, source]);

/** The helper, made when it is first needed: answers its path. One is made at a time, whoever asks, and when that failed, or the
 *  helper was deleted right after, no other for a minute; the developer is told. Why: a virus scanner that deletes it every time
 *  kept a weak PC compiling every 5 seconds all evening, and nobody heard why no ticket printed. The options are for the tests. */
export function createHelper(dir: string, opts: { compile?: typeof compile; againMs?: number } = {}) {
  /** Its name carries its source's fingerprint, so an update that changes it makes a new one; it gets that name only once it is
   *  whole, so a PC switched off halfway makes it again. */
  async function make(): Promise<string> {
    const source = fileURLToPath(new URL("usb-windows.cs", import.meta.url));
    const exe = join(dir, `usb-${createHash("sha256").update(await readFile(source)).digest("hex").slice(0, 16)}.exe`);
    if (existsSync(exe)) return exe;
    await mkdir(dir, { recursive: true });
    const half = join(dir, `making-${process.pid}.exe`);
    try {
      await (opts.compile ?? compile)(source, half);
      await renameWhenFree(half, exe);   // an antivirus may hold the new file for a moment
    } finally { await rm(half, { force: true }).catch(() => undefined); }
    return exe;
  }
  type Making = { ended: number; done: Promise<string> };
  const start = (): Making => {
    const m: Making = { ended: Infinity, done: make().finally(() => { m.ended = Date.now(); }) };
    return m;
  };
  let making: Making | null = null;
  return async (): Promise<string> => {
    for (;;) {
      const m = making ??= start();
      let why: Error;
      try {
        const exe = await m.done;
        if (existsSync(exe)) return exe;
        why = new Error("it was deleted after it was made (an antivirus?)");
      } catch (e) { why = e as Error; }
      failed("making the USB printing helper", why);
      if (making !== m) continue;   // another caller started a new one meanwhile
      if (Date.now() - m.ended < (opts.againMs ?? 60_000)) throw why;
      making = null;
    }
  };
}

/** The Windows shop PC's USB printers; `dir` is where the helper is kept. */
export function createWindowsUsb(dir: string, opts: Parameters<typeof createHelper>[1] = {}) {
  const helper = createHelper(dir, opts), turn = inTurn();
  /** The devices of a class plugged in now; `helperMs`: how long it may wait for the helper. */
  const plugged = async (kind: string, helperMs = LOOK_MS): Promise<Plugged[]> => (await run(await within(helper(), helperMs, NOT_READY), ["list", kind])).split(/\r?\n/).filter(Boolean)
    .map((line) => { const [device, where = ""] = line.split("\t"); return { device, where }; });
  return {
    plugged,
    /** Makes the helper now, so it is there before the first ticket; one that cannot be made is told by itself. */
    prepare(): void { helper().catch(() => undefined); },
    async printers(helperMs?: number): Promise<WindowsUsbPrinter[]> {
      const list = await plugged(USB_PRINTERS, helperMs);
      return list.length ? readUsbPrinters(list, ...await Promise.all([readList("Enum\\USB"), readList("Enum\\USBPRINT")])) : [];
    },
    /** Sends the bytes to the printer at that device path, after whatever it is printing now; it has `ms` for each piece. */
    write: async (device: string, bytes: Buffer, ms: number) => { const exe = await within(helper(), TICKET_MS, NOT_READY); return turn(device.toLowerCase(), () => send(exe, device, bytes, ms)); },
  };
}

const WHY: Record<number, string> = { 2: "the printer did not take the ticket (paper out, off or its cover open)", 3: "the printer is out of paper",
  4: "Windows could not open the printer (unplugged, or another program is using it)" };
/** How long the sender may be silent beyond the printer's own time: Windows starting it on a slow, busy PC. */
const START_MS = 30_000;
/** How long a helper that was ended may take to be gone; the printer's next ticket waits for it. */
const END_MS = 5_000;

/** One ticket through the helper. Resolves only once the printer took it all. */
function send(exe: string, device: string, bytes: Buffer, ms: number): Promise<void> {
  return new Promise((resolve, reject) => {
    const p = spawn(exe, ["send", device, String(ms)], { windowsHide: true });
    let said = "", late: NodeJS.Timeout;
    // silent too long: ended, and it counts as failed once it is really gone, so it never writes beside the next ticket
    const alive = () => { clearTimeout(late); late = setTimeout(() => { p.kill(); late = setTimeout(() => reject(new Error(WHY[2])), END_MS); }, ms + START_MS); };
    alive();
    p.stdout.on("data", alive);
    p.stderr.on("data", (d: Buffer) => { said = (said + d.toString("latin1")).slice(0, 500); });
    p.once("error", (e) => { clearTimeout(late); failed("starting the USB printing helper", e); reject(e); });
    p.once("close", (code) => {
      clearTimeout(late);
      if (code === 0) resolve();
      else reject(new Error([WHY[code ?? -1] ?? `the ticket could not be sent (code ${code})`, said.replace(/\s+/g, " ").trim()].filter(Boolean).join(": ")));
    });
    p.stdin.on("error", () => undefined);   // it ended before reading the ticket: its exit code says why
    p.stdin.end(bytes);
  });
}
