// shop-pc/server/src/network/emergency.ts — emergency mode (CLAUDE.md section 2, Local address and HTTPS, step 5; owner,
// 2026-11-29; hybrid only): tablets find <slug>.local.fasolya.com through the internet's public record, so during a long
// outage they cannot find the shop PC although it is on the same Wi-Fi. Then staff keep working on a plain http page of
// the shop PC.
//   - The announced name: the PC answers <slug>-fasolya.local on the Wi-Fi (mDNS, the way printers are found) with its
//     current address. If another device already answers that name, it takes the next free one (<slug>-fasolya-2.local)
//     and says so. Only the business's active PC announces (the caller starts it only then).
//   - The door opens only when needed: every minute the PC asks the router for its own name, as a tablet does. Once the
//     answer was missing or not this PC's address 3 looks in a row (about 3 minutes), the door is open: the staff app on
//     plain http at the announced name and at the PC's address; otherwise those addresses send staff to the normal https
//     one. Why: a plain page is the one unprotected way in, so it stays shut on normal days. Why 3: one answer the router
//     dropped opened it for 6 minutes (with the 5 below) on a normal Tuesday; a real outage still opens it in 3 minutes.
//   - When the name works again: "back" for 5 minutes (the page says "Internet is back"), then shut; never at once, so a
//     waiter with dishes tapped but not sent loses nothing.
//   - Emergency logins work only through this door and only while it is open (server.ts: the door's own logins).
//   - A name that cannot be announced (another program holds the Wi-Fi name port 5353 to itself) is logged and tried again
//     every minute; it never stops the program. Why: it announces from start, every day, so an unhandled error there
//     stopped orders and printing on a normal day, for a feature only an outage needs. Staff still have the saved address
//     and the QR code.
//   - The door's port (80) busy at start is tried again every minute, as the https port is (https.ts). Why: tried once, a
//     door that missed its port stayed shut for good, and only the next outage showed it: "Keep working here" led nowhere.
import { createServer, type IncomingMessage, type ServerResponse, type Server } from "node:http";
import type { Duplex } from "node:stream";
import { promises as dns } from "node:dns";
import multicastDns from "multicast-dns";
import { cutUnread, dropRequest, dropSocket, guarded, pathOf } from "../tablets/guard.ts";

export type EmergencyState = "closed" | "open" | "back";
export type EmergencyStatus = { name: string; address: string | null; state: EmergencyState };
const GRACE_MS = 5 * 60_000;
/** Failed looks in a row before a shut door opens (see the header). */
export const OPEN_AFTER = 3;

/** The door's state after one look at the name. `misses`: the looks in a row, this one included, where the name did not
 *  answer this PC's address (0: it did). Shut, it opens at the 3rd; open while the name fails; back for 5 minutes once it
 *  works again (a miss then opens it again at once: it is still open); closed after that. */
export function nextState(state: EmergencyState, misses: number, backSince: number | null, now: number): { state: EmergencyState; backSince: number | null } {
  if (misses > 0) return state === "closed" && misses < OPEN_AFTER ? { state: "closed", backSince: null } : { state: "open", backSince: null };
  if (state === "open") return { state: "back", backSince: now };
  if (state === "back" && backSince !== null && now - backSince < GRACE_MS) return { state: "back", backSince };
  return { state: "closed", backSince: null };
}

/** Whether the shop's router turns the normal name into this PC's address. A new Resolver each time, never dns.resolve4: that one
 *  keeps the router it found when the program started. Example: Riva's new router has another address; every look asked the old
 *  one, and the unprotected door stayed open on normal days until the next restart. */
export async function nameWorks(host: string, address: string | null, resolve: (h: string) => Promise<string[]> = (h) => new dns.Resolver().resolve4(h)): Promise<boolean> {
  if (!address) return false;
  try { return (await resolve(host)).includes(address); } catch { return false; }
}

export function startEmergency(opts: { slug: string; port: number; address: () => string | null; log?: (m: string) => void;
  handler: (req: IncomingMessage, res: ServerResponse) => void; upgrade: (req: IncomingMessage, socket: Duplex, head: Buffer) => void;
  works?: (host: string, address: string | null) => Promise<boolean>; now?: () => number; mdns?: boolean; mdnsPort?: number; everyMs?: number }) {
  const say = opts.log ?? ((m: string) => console.log(`emergency: ${m}`));
  const now = opts.now ?? Date.now;
  const host = `${opts.slug}.local.fasolya.com`;
  let name = `${opts.slug}-fasolya.local`, state: EmergencyState = "closed", backSince: number | null = null;
  let misses = 0;   // looks in a row where the name failed (a look with no address yet counts neither way)
  // server: set only once it really listens; opening: one attempt at a time
  let server: Server | null = null, opening = false, md: ReturnType<typeof multicastDns> | null = null;
  let mdFailed = false, mdTold = false;   // the name port was refused; mdTold: said once, not every minute

  // the announced name: answer A queries for it; first make sure nobody else answers it already
  async function announce() {
    md = multicastDns(opts.mdnsPort ? { port: opts.mdnsPort } : undefined);
    // the library raises "error" when the port is taken or refused; unheard, it would stop the whole program
    md.on("error", (e: Error) => {
      if (!mdTold) say(`the name cannot be announced (tried again every minute): ${e.message}`);
      mdFailed = mdTold = true;
    });
    for (let n = 1; n < 10; n++) {
      const candidate = n === 1 ? `${opts.slug}-fasolya.local` : `${opts.slug}-fasolya-${n}.local`;
      const taken = await new Promise<boolean>((resolve) => {
        const onAnswer = guarded("a name answer", (r: { answers: { name: string; type: string }[] }) => {
          if (r.answers.some((a) => a.type === "A" && a.name.toLowerCase() === candidate)) { md!.removeListener("response", onAnswer); resolve(true); }
        });
        md!.on("response", onAnswer);
        md!.query({ questions: [{ name: candidate, type: "A" }] });
        setTimeout(() => { md!.removeListener("response", onAnswer); resolve(false); }, 1500);
      });
      if (!taken) { name = candidate; break; }
    }
    md.on("query", guarded("a name question", (q: { questions: { name: string; type: string }[] }) => {
      const ip = opts.address();
      if (!ip || !q.questions.some((x) => x.name.toLowerCase() === name && (x.type === "A" || x.type === "ANY"))) return;
      md!.respond({ answers: [{ name, type: "A", ttl: 120, data: ip }] });
    }));
    if (!mdFailed) { mdTold = false; say(`announced as ${name}`); }
  }

  // the door: open (the app), back (still the app, for 5 minutes), closed (a page sends staff to the normal address)
  const door = (req: IncomingMessage, res: ServerResponse) => {
    if (state !== "closed") { opts.handler(req, res); return; }
    const path = pathOf(req);   // null: not an address at all, refused below
    if (path !== null && req.method === "GET" && !/^\/(rest|auth|storage|functions|setup|printers|realtime)\//.test(path)) {
      res.writeHead(302, { Location: `https://${host}/`, "Cache-Control": "no-store" }).end();
      return;
    }
    res.writeHead(403, { "content-type": "application/json", "Cache-Control": "no-store" })
      .end(JSON.stringify({ code: "EMERGENCY_CLOSED", message: "the internet works: use the normal address" }));
  };

  /** Opens the door's port; a port another program holds is logged and tried again at the next minute's look. */
  function openDoor() {
    if (server || opening || opts.port <= 0) return;
    opening = true;
    const s = createServer(guarded("a request at the emergency door", cutUnread(door), dropRequest));
    s.on("upgrade", guarded("a live connection at the emergency door", (req, socket, head) => { if (state === "closed") socket.destroy(); else opts.upgrade(req, socket, head); }, dropSocket));
    s.on("error", (e) => {
      if (s.listening) { say(`port ${opts.port}: ${e.message}`); return; }   // open already: only this one connection failed
      opening = false; s.close(); say(`the door cannot open on port ${opts.port} (tried again in a minute): ${e.message}`);
    });
    s.listen(opts.port, () => { opening = false; if (stopped) { s.close(); return; } server = s; });
  }

  async function look() {
    const ip = opts.address();
    // several cards and the route not known yet: this is not an outage. nameWorks is false with no address, and that
    // would open the plain door, then leave it open for 5 minutes after the real card is found, on a normal morning.
    if (!ip) return;
    openDoor();
    if (mdFailed && opts.mdns !== false) {   // try the name again: the other program may have let the port go
      mdFailed = false; md?.destroy(); md = null;
      void announce().catch((e) => say(`the name cannot be announced: ${(e as Error).message}`));
    }
    const ok = await (opts.works ?? nameWorks)(host, ip);
    misses = ok ? 0 : misses + 1;
    const next = nextState(state, misses, backSince, now());
    if (next.state === "closed" && misses > 0) say(`${host} was not found (${misses} of ${OPEN_AFTER} looks in a row before the door opens)`);
    if (next.state !== state) say(next.state === "open" ? `${host} cannot be found: the door is open at http://${name}` :
      next.state === "back" ? "the name works again: the door shuts in 5 minutes" : "the door is shut");
    state = next.state; backSince = next.backSince;
  }

  let stopped = false;
  const timer = setInterval(() => void look().catch(() => undefined), opts.everyMs ?? 60_000);
  timer.unref();
  void look().catch(() => undefined);
  if (opts.mdns !== false) void announce().catch((e) => say(`the name cannot be announced: ${(e as Error).message}`));
  return {
    status: (): EmergencyStatus => ({ name, address: opts.address(), state }),
    /** Whether a login through this door is still good: the door is open, or it is the 5 minutes after. */
    open: () => state !== "closed",
    /** Looks at the name now (tests). */
    look,
    async stop() { stopped = true; clearInterval(timer); md?.destroy(); await new Promise<void>((r) => (server ? server.close(() => r()) : r())); },
  };
}
export type Emergency = ReturnType<typeof startEmergency>;
