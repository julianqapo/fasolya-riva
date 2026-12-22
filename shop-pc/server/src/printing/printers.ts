// shop-pc/server/src/printing/printers.ts — the receipt printers this PC reaches (CLAUDE.md section 2, Which printers; sql/RULES.md
// PRINTER RULE): ESC/POS printers on the shop's network (cable or Wi-Fi), found by asking every address of the PC's own
// networks on the printers' port 9100, and USB printers plugged into the PC (Linux here, Windows in
//     usb-windows.ts).
//   - A printer is known by what never changes about it, its hardware id: a network printer's factory number (its MAC
//     address, "net:00:11:62:aa:bb:cc"), a USB printer's maker, model and serial number ("usb:04b8:0202:X5ZK001"), or, when it
//     has no serial number, the USB port it is in ("usb:0416:5011-1-1.3"). Never by its address. Why:
//     the router gives a printer another address whenever it likes; nobody in a shop knows an address, and nothing is set on
//     the router. Example: after a power cut the kitchen's printer has another address and the bar's has
//     the kitchen's old one; each still gets its own tickets.
//   - Before every ticket the number at the address is checked, so a ticket is never printed by another printer. A printer
//     not at its last address is looked for on the whole network again, at most every 30 seconds.
//   - What the business calls each printer, its paper and its sections are in the database (printer, menu_printer), so a new
//     PC prints as soon as it is approved.
// shortcut: no USB on macOS (later, owner 2026-12-01; there is no macOS installer yet either).
import { execFile } from "node:child_process";
import { createSocket } from "node:dgram";
import { connect, type Socket } from "node:net";
import { networkInterfaces } from "node:os";
import { constants, readFileSync, readdirSync, realpathSync } from "node:fs";
import { open, readFile } from "node:fs/promises";
import { basename, dirname, join } from "node:path";
import { failed, guarded } from "../tablets/guard.ts";
import { createWindowsUsb, LOOK_MS, TICKET_MS, within } from "./usb-windows.ts";

/** A printer as the Printers page gets it: its hardware id, how it is connected, and its brand and model when it tells. */
export type FoundPrinter = { id: string; connection: "network" | "usb"; model: string | null };
/** … and where this PC reaches it now: an address, or the USB port and its device file (Windows: its device path, and `also`,
 *  the id it has while an identical one is plugged in: usb-windows.ts). */
type Seen = FoundPrinter & { place: string; host?: string; port?: number; device?: string; also?: string };
const PORT = 9100, SEND_MS = 10_000, LOOK_AGAIN_MS = 30_000;

/** Every IPv4 address of the PC's own private networks (a /24 around each of its addresses), on the printers' port. */
function neighbours(): { host: string; port: number }[] {
  const out = new Set<string>();
  for (const list of Object.values(networkInterfaces())) for (const a of list ?? []) {
    if (a.family !== "IPv4" || a.internal) continue;
    const p = a.address.split(".").map(Number);
    if (!(p[0] === 10 || (p[0] === 172 && p[1] >= 16 && p[1] <= 31) || (p[0] === 192 && p[1] === 168))) continue;
    for (let i = 1; i < 255; i++) if (i !== p[3]) out.add(`${p[0]}.${p[1]}.${p[2]}.${i}`);
  }
  return [...out].map((host) => ({ host, port: PORT }));
}

/** The system's list of network addresses and their factory numbers, as Linux (/proc/net/arp), Windows (arp -a) and macOS
 *  (arp -an) write it: address → "00:11:62:aa:bb:cc". */
export function readNeighbourTable(text: string): Map<string, string> {
  const out = new Map<string, string>();
  for (const line of text.split("\n")) {
    const m = /(\d{1,3}(?:\.\d{1,3}){3})\)?\s+(?:at\s+|0x\w+\s+0x\w+\s+)?([0-9a-f]{1,2}(?:[:-][0-9a-f]{1,2}){5})(?:\s|$)/i.exec(line);
    const mac = m?.[2].toLowerCase().split(/[:-]/).map((x) => x.padStart(2, "0")).join(":");
    if (m && mac && mac !== "00:00:00:00:00:00" && mac !== "ff:ff:ff:ff:ff:ff") out.set(m[1], mac);
  }
  return out;
}

/** The factory number at an address this PC just reached (so the system knows it), or null: the PC's own address, or a
 *  printer behind another router. */
async function numberAt(host: string): Promise<string | null> {
  const text = process.platform === "linux" ? await readFile("/proc/net/arp", "utf8") : await new Promise<string>((resolve, reject) => {
    execFile(process.platform === "win32" ? "arp.exe" : "arp", [process.platform === "win32" ? "-a" : "-an"], { timeout: 10_000, windowsHide: true },
      (e, out) => (e ? reject(e) : resolve(out)));
  });
  return readNeighbourTable(text).get(host) ?? null;
}

/** A connection to the address within `ms`. What the printer says ("paper low") is read and thrown away from the start: unread,
 *  Node never sees the connection close, so a ticket already on paper counted as failed and printed again every round, and a
 *  printer that said "busy" and hung up looked ready. */
function reach(host: string, port: number, ms: number): Promise<Socket> {
  return new Promise((resolve, reject) => {
    const s = connect({ host, port });
    s.setTimeout(ms, () => { s.destroy(); reject(new Error("the printer did not answer")); });
    s.once("error", reject);
    s.once("connect", () => { s.setTimeout(0); s.off("error", reject); s.on("error", () => undefined); s.resume(); resolve(s); });
  });
}

/** "system description", the one question almost every network device answers (SNMP v1, read only). Why not ask on the
 *  printing port: an office printer answers 9100 too, and prints whatever it is sent. */
const ASK_MODEL = Buffer.from("302602010004067075626c6963a01902010102010002010030" + "0e300c06082b060102010101000500", "hex");
const MODEL_OID = Buffer.from("06082b06010201010100", "hex");

/** The text of the answer, short and printable; null when it is not one. Anything may answer on the network. */
export function readModel(answer: Buffer): string | null {
  const at = answer.indexOf(MODEL_OID);
  if (at < 0) return null;
  let i = at + MODEL_OID.length;
  if (answer[i++] !== 0x04) return null;                              // not a text
  let size = answer[i++] ?? 0;
  if (size & 0x80) { let n = size & 0x7f; size = 0; if (n > 2) return null; while (n-- > 0) size = size * 256 + (answer[i++] ?? 0); }
  return clean(answer.subarray(i, i + size).toString("latin1"));
}
const clean = (text: string) => text.replace(/[^\x20-\x7e]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 60).trim() || null;

/** A network printer's brand and model, or null when it does not say within `ms`. */
function askModel(host: string, port = 161, ms = 800): Promise<string | null> {
  return new Promise((resolve) => {
    const s = createSocket("udp4");
    const done = (model: string | null) => { clearTimeout(late); s.removeAllListeners("message"); try { s.close(); } catch { /* closed already */ } resolve(model); };
    const late = setTimeout(() => done(null), ms);
    s.on("error", guarded("asking a printer's model", () => done(null)));
    s.on("message", guarded("a printer's model", (b: Buffer) => done(readModel(b)), () => done(null)));
    s.send(ASK_MODEL, port, host, (e) => { if (e) done(null); });
  });
}

/** The USB printers of a Linux PC, as the system describes them (/sys/class/usbmisc/lp0/device → the plugged-in device).
 *  One with no serial number (the cheap ones) has its USB port in its id from the first time it is found, not only once a
 *  second one is there. Why: the kitchen's was saved without the port; an identical one plugged in for the bar gave both a new
 *  id, and the kitchen's tickets stopped. Moved to another port it is a new printer and is named again. */
export function usbPrinters(sys = "/sys/class/usbmisc", dev = "/dev/usb"): Seen[] {
  let names: string[];
  try { names = readdirSync(sys).filter((n) => /^lp\d+$/.test(n)); } catch { return []; }   // not Linux, or none ever plugged in
  return names.flatMap((n) => {
    try {
      const device = dirname(realpathSync(join(sys, n, "device")));   // "…/1-1.2/1-1.2:1.0" is its printer part, "…/1-1.2" the device
      const say = (f: string) => { try { return readFileSync(join(device, f), "utf8").trim(); } catch { return ""; } };
      const [maker, product, serial] = [say("idVendor"), say("idProduct"), say("serial")].map((x) => x.replace(/[^A-Za-z0-9._-]/g, "").slice(0, 60));
      if (!maker || !product) return [];
      const place = basename(device).replace(/[^A-Za-z0-9._-]/g, "");
      return [{ id: `usb:${maker}:${product}${serial ? `:${serial}` : `-${place}`}`, connection: "usb" as const, model: clean(`${say("manufacturer")} ${say("product")}`), place, device: join(dev, n) }];
    } catch { return []; }   // unplugged while we looked
  });
}

/** Two printers with one number (behind a Wi-Fi repeater that shows its own; two USB printers whose maker gave every one the
 *  same serial) are told apart by where they are, or a kitchen ticket could come out at the bar. Such a printer is set again if
 *  it is moved.
 *  shortcut: the first of two such printers is named again when the second arrives; nothing about it tells it apart before. */
const apart = (list: Seen[]): Seen[] => list.map((p) => (list.some((o) => o !== p && o.id === p.id) ? { ...p, id: `${p.id}-${p.place}` } : p));
/** The printer with this id; also the one told apart by its place, when the other one with its number is off now. */
const pick = (list: Seen[], id: string) => list.find((p) => p.id === id) ?? list.find((p) => p.also === id || `${p.id}-${p.place}` === id) ?? null;

/** Writes the bytes to a USB printer's device file; it has `ms` to take each piece. Why not a plain write: a USB printer out
 *  of paper, off or with its cover open makes a plain write wait forever, holding one of Node's few file workers. Opened
 *  without blocking, the write takes what the printer accepts now; the rest is tried again every 50 ms.
 *  Example: the cashier's printer runs out of paper at 9 pm; its ticket fails after 10 seconds and prints on a later round. */
export async function writeDevice(path: string, bytes: Buffer, ms = SEND_MS): Promise<void> {
  const f = await open(path, constants.O_WRONLY | constants.O_NONBLOCK);
  try { await writeAll(f, bytes, ms); } finally { await f.close().catch(() => undefined); }
}

/** The write itself (apart from the opening, for the tests). It ends with a write of nothing, which Linux refuses (EAGAIN) until
 *  the printer really took the last piece. Why: closing cancels a piece still on its way, so the last dish's note and the cut
 *  were missing from a ticket that counted as printed. The empty write names the real buffer: Node skips an empty one. */
export async function writeAll(f: { write(b: Buffer, offset: number, length: number): Promise<{ bytesWritten: number }> }, bytes: Buffer, ms: number): Promise<void> {
  let end = Date.now() + ms;
  for (let at = 0; ;) {
    try {
      const n = (await f.write(bytes, at, bytes.length - at)).bytesWritten;
      if (at === bytes.length) return;
      if (n) { at += n; end = Date.now() + ms; continue; }
    } catch (e) { if ((e as { code?: string }).code !== "EAGAIN") throw e; }
    if (Date.now() >= end) throw new Error("the printer did not take the ticket (paper out, off or its cover open)");
    await new Promise((r) => setTimeout(r, 50));
  }
}

/** The two questions an ESC/POS printer answers on its own connection. "Are you ready" (DLE EOT 1) is answered at once, also
 *  by one out of paper. "How is your paper" (GS r 1) waits its turn behind the ticket, so its answer means the whole ticket was
 *  taken. */
const ASK_READY = Buffer.from([0x10, 0x04, 0x01]), ASK_DONE = Buffer.from([0x1d, 0x72, 0x01]);

/** Reads what a printer says, told apart by their fixed bits: 4 bytes it sends by itself ("paper low") are skipped whole; one
 *  byte answers "are you ready" or "how is your paper". Anything else is skipped. */
export function printerSays(on: { ready?: (yes: boolean) => void; done?: () => void }): (b: Buffer) => void {
  let skip = 0;
  return (b) => {
    for (const x of b) {
      if (skip) skip--;
      else if ((x & 0x93) === 0x10) skip = 3;
      else if ((x & 0x93) === 0x12) on.ready?.((x & 0x08) === 0);
      else if ([0x00, 0x03, 0x0c, 0x0f].includes(x)) on.done?.();
    }
  };
}

/** Asks the printer whether it can print, before a ticket is sent: true, false (paper out, cover open), or null when it says
 *  nothing within `ms`. Why before: a ticket sent to a printer out of paper waits on its way and comes out once it is refilled;
 *  sent again every few seconds meanwhile, the kitchen then got the same order up to five times. */
function askReady(s: Socket, ms: number): Promise<boolean | null> {
  return new Promise((resolve) => {
    const done = (a: boolean | null) => { clearTimeout(late); s.off("data", read); s.off("close", gone); resolve(a); };
    const read = guarded("a printer's answer", printerSays({ ready: done }), () => done(null)), gone = () => done(null);
    const late = setTimeout(() => done(null), ms);
    s.on("data", read); s.once("close", gone);
    s.write(ASK_READY);
  });
}

/** Sends the ticket on an open connection, then asks whether it was taken; resolves once the printer says so, or took it all
 *  and closed the connection. The printer has `ms` for each 16 KB and for the end, counted here and not by the socket. Why: the
 *  socket's own limit starts again with every word the printer says, so one out of paper that keeps saying so would never fail.
 *  Why the answer counts and not only the closing: a printer that keeps its connection open had its ticket printed again and
 *  again. Why not simply all bytes sent: the system takes them for a printer that is stuck, and the ticket would be lost. */
function deliver(s: Socket, ticket: Buffer, ms: number): Promise<void> {
  const bytes = Buffer.concat([ticket, ASK_DONE]);
  return new Promise((resolve, reject) => {
    if (s.destroyed) { reject(new Error("the printer closed the connection")); return; }   // its "close" already passed
    let late: NodeJS.Timeout | undefined, at = 0;
    s.on("data", guarded("a printer's answer", printerSays({ done: () => { if (at >= bytes.length) { resolve(); s.destroy(); } } }), () => undefined));
    s.once("error", reject);
    s.once("close", (failed) => { clearTimeout(late); if (failed || at < bytes.length) reject(new Error("the printer stopped")); else resolve(); });
    const next = () => {
      clearTimeout(late);
      late = setTimeout(() => { reject(new Error("the printer did not answer")); s.destroy(); }, ms);
      if (at >= bytes.length) { s.end(); return; }
      const part = bytes.subarray(at, at + 16_384);
      s.write(part, (e) => { if (!e) { at += part.length; next(); } });   // an error also arrives as "error" or "close"
    };
    next();
  });
}

/** The PC's printers. The options are for the tests: pretend printers on this computer have no factory number of their own. */
export function createPrinters(opts: { addresses?: () => { host: string; port: number }[]; numberAt?: (host: string, port: number) => Promise<string | null>;
  model?: (host: string) => Promise<string | null>; usb?: (helperMs?: number) => Seen[] | Promise<Seen[]>; writeUsb?: typeof writeDevice;
  /** where a Windows PC keeps its USB helper (usb-windows.ts); without it, no USB printers there */
  helperDir?: string; lookAgainMs?: number; sendMs?: number; usbLookMs?: number } = {}) {
  const number = opts.numberAt ?? numberAt, model = opts.model ?? askModel, windows = process.platform === "win32" && opts.helperDir ? createWindowsUsb(opts.helperDir) : null;
  windows?.prepare();
  const askUsb: (helperMs?: number) => Seen[] | Promise<Seen[]> = opts.usb ?? windows?.printers ?? (() => usbPrinters());
  /** The USB printers plugged in now, within `ms`: a slow answer never holds back the page or the other printers. */
  const usb = async (ms: number, helperMs: number) => {
    try { return apart(await within((async () => askUsb(helperMs))(), ms, "the USB printers did not answer in time")); } catch (e) { failed("looking for USB printers", e); throw e; }   // the developer is told
  }, writeUsb = opts.writeUsb ?? windows?.write ?? writeDevice;
  let last: { at: number; list: Promise<Seen[]> } | null = null;
  const answers = new Set<string>();   // the printers that ever said whether they are ready: from one of them, silence is "no"

  /** Every network printer: 64 addresses at a time, 400 ms each; a few seconds in all. */
  async function scan(): Promise<Seen[]> {
    const all = (opts.addresses ?? neighbours)(), seen: Seen[] = [];
    for (let i = 0; i < all.length; i += 64) {
      seen.push(...(await Promise.all(all.slice(i, i + 64).map(async ({ host, port }): Promise<Seen[]> => {
        const s = await reach(host, port, 400).catch(() => null);
        if (!s) return [];
        s.destroy();
        const mac = await number(host, port).catch(() => null);
        return mac ? [{ id: `net:${mac}`, connection: "network", model: await model(host).catch(() => null), place: port === PORT ? host : `${host}.${port}`, host, port }] : [];
      }))).flat());
    }
    return apart(seen);
  }
  /** The last look at the network, or a new one when that is older than `maxAge`; asked twice at once, they share it. */
  const look = (maxAge: number) => {
    if (!last || Date.now() - last.at > maxAge) last = { at: Date.now(), list: scan().catch(() => []) };
    return last.list;
  };
  /** A connection to exactly this printer at that address; null when it is off, or another printer has the address now. */
  async function at(p: Seen | null): Promise<Socket | null> {
    if (!p?.host || !p.port) return null;
    const s = await reach(p.host, p.port, SEND_MS / 2).catch(() => null);
    if (!s) return null;
    const mac = await number(p.host, p.port).catch(() => null);
    if (mac && p.id.slice(4, 4 + mac.length) === mac) return s;
    s.destroy();
    return null;
  }

  return {
    /** The printers this PC reaches now, for the Printers page. */
    // USB printers that cannot be read, or not in time, never hide the network ones
    async found(): Promise<FoundPrinter[]> {
      return (await Promise.all([look(10_000), usb(opts.usbLookMs ?? LOOK_MS, LOOK_MS).catch(() => [])])).flat().map(({ id, connection, model }) => ({ id, connection, model }));
    },
    /** Prints the bytes on that printer and no other; resolves once it took them all. Nothing is sent before the right
     *  printer is reached, so looking for it again never prints a ticket twice. */
    async send(id: string, bytes: Buffer): Promise<void> {
      if (id.startsWith("usb:")) {
        const p = pick(await usb(opts.sendMs ?? SEND_MS, TICKET_MS), id);
        if (!p?.device) throw new Error("the printer is not plugged into this PC");
        return writeUsb(p.device, bytes, opts.sendMs ?? SEND_MS);
      }
      const s = await at(pick(await look(Infinity), id)) ?? await at(pick(await look(opts.lookAgainMs ?? LOOK_AGAIN_MS), id));
      if (!s) throw new Error("the printer was not found on the network");
      const ms = opts.sendMs ?? SEND_MS, ready = await askReady(s, Math.min(500, ms));
      if (ready !== null) answers.add(id);
      if (ready === false || (ready === null && !s.destroyed && answers.has(id))) {
        s.destroy();
        throw new Error("the printer is not ready (paper out, its cover open, or still busy)");
      }
      return deliver(s, bytes, ms);
    },
  };
}
export type Printers = ReturnType<typeof createPrinters>;
