// shop-pc/server/src/guard.ts — NOTHING STOPS THE PROGRAM (CLAUDE.md section 9): everything that comes from outside (a
// request, a live connection and its messages, a name looked up on the Wi-Fi, a change the cloud sends) and every timer is
// handled inside guarded(), so a failure nobody foresaw refuses that one caller and the program goes on for everyone else.
// Why: in Node one failure nobody catches ends the whole program. Example: a login whose first part was empty, sent on the
// live connection by any phone on the Wi-Fi, took every tablet and the kitchen's printing down (2026-12-03).
// A cause that can be named is still refused by its own check first, with its own code; this is only the net under it.
// guard.test.ts refuses a door opened without it.
import type { IncomingMessage, ServerResponse } from "node:http";
import type { Duplex } from "node:stream";
import { DatabaseAway } from "./db.ts";

/** Writes one failure into the developer's error log; false: this PC knows no business yet, so there is no log to write it in. */
type Report = (what: string, e: Error, at: Date) => Promise<boolean>;
type Told = { what: string; e: Error; at: Date };
let report: Report | null = null;
const told = new Map<string, number>();
const AGAIN_MS = 3_600_000, RETRY_MS = 30_000, KEPT = 200;
let kept: Told[] = [], retry: NodeJS.Timeout | null = null;

/** Where failures go: the developer's error log (main.ts: logProgramError), which the log worker sends to the cloud. */
export function reportTo(fn: Report | null) { report = fn; told.clear(); kept = []; if (retry) clearTimeout(retry); retry = null; }

/** A failure that reached the net: told once an hour per cause. Why: the same garbage sent 1,000 times a minute must not
 *  fill the disk or the developer's log. It goes to the error log only (owner, 2026-12-03); this PC's own text log gets just what
 *  the error log cannot take: no business known yet, or a database that does not answer. Why: nobody opens a file on a shop's
 *  PC. Example: a screen failed all Friday evening, and the only trace was a line on Riva's computer. */
export function failed(what: string, thrown: unknown) {
  const e = thrown instanceof Error ? thrown : new Error(String(thrown));
  const cause = `${what}: ${e.message}`.slice(0, 300), now = Date.now();
  if (now - (told.get(cause) ?? -Infinity) < AGAIN_MS) return;
  if (told.size >= 200) told.clear();
  told.set(cause, now);
  void tell({ what, e, at: new Date(now) });
}

async function tell(x: Told) {
  let why: unknown = null;
  try { if (await report?.(x.what, x.e, x.at)) return; } catch (r) { why = r; }
  console.error(`${x.what} failed (the program goes on):`, x.e.stack ?? x.e.message);
  if (!why) return;
  console.error("could not write the error log:", (why as Error).message);
  if (why instanceof DatabaseAway && kept.length < KEPT) { kept.push(x); retry ??= setTimeout(again, RETRY_MS).unref(); }
}

/** The database was away: what waits is written once it answers, each with the moment it happened. */
async function again() {
  const mine = retry;   // reportTo() meanwhile: nothing here is ours any more
  while (kept.length && retry === mine) {
    try { await report?.(kept[0].what, kept[0].e, kept[0].at); } catch (r) { if (r instanceof DatabaseAway) break; }
    if (retry === mine) kept.shift();
  }
  if (retry === mine) retry = kept.length ? setTimeout(again, RETRY_MS).unref() : null;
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
