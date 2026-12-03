// shop-pc/server/src/guard.ts — NOTHING STOPS THE PROGRAM (CLAUDE.md section 9): everything that comes from outside (a
// request, a live connection and its messages, a name looked up on the Wi-Fi, a change the cloud sends) and every timer is
// handled inside guarded(), so a failure nobody foresaw refuses that one caller and the program goes on for everyone else.
// Why: in Node one failure nobody catches ends the whole program. Example: a login whose first part was empty, sent on the
// live connection by any phone on the Wi-Fi, took every tablet and the kitchen's printing down (2026-12-03).
// A cause that can be named is still refused by its own check first, with its own code; this is only the net under it.
// guard.test.ts refuses a door opened without it.
import type { IncomingMessage, ServerResponse } from "node:http";
import type { Duplex } from "node:stream";

type Report = (what: string, e: Error) => Promise<unknown>;
let report: Report | null = null;
const told = new Map<string, number>();
const AGAIN_MS = 3_600_000;

/** Where failures go besides this PC's own log: the developer's error log (main.ts: logProgramError). */
export function reportTo(fn: Report | null) { report = fn; told.clear(); }

/** A failure that reached the net: said once an hour per cause. Why: the same garbage sent 1,000 times a minute must not
 *  fill the disk or the developer's log. */
export function failed(what: string, thrown: unknown) {
  const e = thrown instanceof Error ? thrown : new Error(String(thrown));
  const cause = `${what}: ${e.message}`.slice(0, 300), now = Date.now();
  if (now - (told.get(cause) ?? -Infinity) < AGAIN_MS) return;
  if (told.size >= 200) told.clear();
  told.set(cause, now);
  console.error(`${what} failed (the program goes on):`, e.stack ?? e.message);
  void report?.(what, e).catch((x) => console.error("could not write the error log:", (x as Error).message));
}

/** The same function, whose failure (at once or later) is logged and ends only this call; `refuse` answers the caller. */
export function guarded<A extends unknown[]>(what: string, run: (...args: A) => unknown, refuse?: (...args: A) => void): (...args: A) => void {
  return (...args) => {
    const caught = (e: unknown) => {
      failed(what, e);
      try { refuse?.(...args); } catch { /* the caller is gone already */ }
    };
    try { void Promise.resolve(run(...args)).catch(caught); } catch (e) { caught(e); }
  };
}

/** Refuses one request, or cuts it off when its answer had begun. */
export function dropRequest(_req: IncomingMessage, res: ServerResponse) {
  if (res.headersSent) { res.destroy(); return; }
  res.writeHead(500, { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" })
    .end(JSON.stringify({ code: "UNKNOWN", message: "the shop PC could not answer", details: JSON.stringify({ code: "UNKNOWN" }), hint: null }));
}
/** Refuses one live connection that is being opened. */
export const dropSocket = (_req: IncomingMessage, socket: Duplex, _head: Buffer) => { socket.destroy(); };

/** The request's address without its query, or null when it is not an address at all ("//"): the caller refuses it. */
export function pathOf(req: IncomingMessage): string | null {
  try { return new URL(req.url ?? "/", "http://shop-pc").pathname; } catch { return null; }
}
