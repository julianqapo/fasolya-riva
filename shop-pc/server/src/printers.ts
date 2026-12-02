// shop-pc/server/src/printers.ts — the receipt printers this PC can reach (CLAUDE.md section 2, Which printers): ESC/POS
// printers on the shop's network (cable or Wi-Fi), found by asking every address of the PC's own networks on the printers'
// port 9100, and USB printers plugged into a Linux PC (/dev/usb/lp0…9). A printer's name is how it is reached ("192.168.1.50",
// "192.168.1.50:9101", "usb:/dev/usb/lp0"): staff give each a menu section on the Printers page (menu_printer.printer_name).
// Give a network printer a fixed address on the router, so its name never changes. Printers the scan cannot see (another
// network, another port) are added in FASOLYA_PRINTERS ("10.0.5.20,10.0.5.21:9101").
// shortcut: USB on Linux only; Windows and macOS USB printers need the system's printer queue (later, owner 2026-12-01).
import { connect } from "node:net";
import { networkInterfaces } from "node:os";
import { constants, existsSync } from "node:fs";
import { open } from "node:fs/promises";

export type FoundPrinter = { name: string; connection: "network" | "usb" };
const PORT = 9100;

/** "192.168.1.50" → host and port 9100; "192.168.1.50:9101" → that port; "usb:/dev/usb/lp0" → the device file. */
export function parseName(name: string): { kind: "network"; host: string; port: number } | { kind: "usb"; path: string } | null {
  if (name.startsWith("usb:")) return /^usb:\/dev\/usb\/lp\d$/.test(name) ? { kind: "usb", path: name.slice(4) } : null;
  const m = /^(\d{1,3}(?:\.\d{1,3}){3})(?::(\d{1,5}))?$/.exec(name);
  if (!m || m[1].split(".").some((x) => Number(x) > 255)) return null;
  const port = m[2] ? Number(m[2]) : PORT;
  return port > 0 && port < 65536 ? { kind: "network", host: m[1], port } : null;
}
const nameOf = (host: string, port: number) => (port === PORT ? host : `${host}:${port}`);

/** Whether something answers on that address and port within `ms`. */
function answers(host: string, port: number, ms: number): Promise<boolean> {
  return new Promise((resolve) => {
    const s = connect({ host, port });
    const done = (ok: boolean) => { s.destroy(); resolve(ok); };
    s.setTimeout(ms, () => done(false));
    s.once("connect", () => done(true));
    s.once("error", () => done(false));
  });
}

/** Every IPv4 address of the PC's own private networks (a /24 around each of its addresses). */
function neighbours(): string[] {
  const out = new Set<string>();
  for (const list of Object.values(networkInterfaces())) for (const a of list ?? []) {
    if (a.family !== "IPv4" || a.internal) continue;
    const p = a.address.split(".").map(Number);
    if (!(p[0] === 10 || (p[0] === 172 && p[1] >= 16 && p[1] <= 31) || (p[0] === 192 && p[1] === 168))) continue;
    for (let i = 1; i < 255; i++) if (i !== p[3]) out.add(`${p[0]}.${p[1]}.${p[2]}.${i}`);
  }
  return [...out];
}

/** Looks for printers: the shop's network on port 9100 (64 at a time, 400 ms each), the extra ones named in the settings,
 *  and the USB devices; a few seconds in all. */
export async function findPrinters(extra: string[] = []): Promise<FoundPrinter[]> {
  const found: FoundPrinter[] = [];
  const hosts = neighbours();
  for (let i = 0; i < hosts.length; i += 64) {
    const batch = hosts.slice(i, i + 64);
    const ok = await Promise.all(batch.map((h) => answers(h, PORT, 400)));
    batch.forEach((h, j) => { if (ok[j]) found.push({ name: h, connection: "network" }); });
  }
  for (const e of extra) {
    const p = parseName(e.trim());
    if (p?.kind === "network" && await answers(p.host, p.port, 800)) found.push({ name: nameOf(p.host, p.port), connection: "network" });
  }
  if (process.platform === "linux") for (let i = 0; i < 10; i++) if (existsSync(`/dev/usb/lp${i}`)) found.push({ name: `usb:/dev/usb/lp${i}`, connection: "usb" });
  return [...new Map(found.map((f) => [f.name, f])).values()].sort((a, b) => a.name.localeCompare(b.name));
}

const SEND_MS = 10_000;

/** Writes the bytes to a USB printer's device file within `ms`. Why not a plain write: a USB printer out of paper, off or
 *  with its cover open makes a plain write wait forever, holding one of Node's few file workers. Opened without blocking,
 *  the write takes what the printer accepts now; the rest is tried again every 50 ms until the time is up.
 *  Example: the cashier's printer runs out of paper at 9 pm; its ticket fails after 10 seconds and prints on a later round. */
export async function writeDevice(path: string, bytes: Buffer, ms = SEND_MS): Promise<void> {
  const end = Date.now() + ms;
  const f = await open(path, constants.O_WRONLY | constants.O_NONBLOCK);
  try {
    for (let at = 0; at < bytes.length;) {
      try { at += (await f.write(bytes, at, bytes.length - at)).bytesWritten; continue; }
      catch (e) { if ((e as { code?: string }).code !== "EAGAIN") throw e; }
      if (Date.now() >= end) throw new Error("the printer did not take the ticket (paper out, off or its cover open)");
      await new Promise((r) => setTimeout(r, 50));
    }
  } finally { await f.close().catch(() => undefined); }
}

/** Sends the bytes; resolves once the printer took them all (the connection closed without an error), within 10 seconds. */
export function send(name: string, bytes: Buffer): Promise<void> {
  const p = parseName(name);
  if (!p) return Promise.reject(new Error(`not a printer name: ${name}`));
  if (p.kind === "usb") return writeDevice(p.path, bytes);
  return new Promise((resolve, reject) => {
    const s = connect({ host: p.host, port: p.port });
    s.setTimeout(SEND_MS, () => { s.destroy(); reject(new Error(`printer ${name} did not answer`)); });
    s.once("error", reject);
    s.once("connect", () => s.end(bytes));
    s.once("close", (failed) => (failed ? reject(new Error(`printer ${name} stopped`)) : resolve()));
  });
}
