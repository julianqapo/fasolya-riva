// shop-pc/server/src/network/port.ts — the program's own port (3400: the setup page on the PC itself). It answers only on this
// computer (127.0.0.1). Tablets use the secure address (https.ts, port 443) and, when the internet is down, the emergency
// door (emergency.ts, port 80). Why not the shop's Wi-Fi: this port has no padlock, and a login made here would work on the
// secure address for 12 hours. Example: a phone on the guest Wi-Fi opened http://192.168.1.20:3400, read the waiter's
// password, and sent orders as that waiter.
// Another program holding it never stops Fasolya: tablets, printing and sync work on, the port is tried again every minute,
// and the developer's log gets PORT_BUSY once. Why: a taken port used to stop the whole program. Example: an accounting
// program took 3400 at start; every tablet showed "server offline" all morning.
// Held by another Fasolya, the program stops, as it always did. Why: two copies would print every kitchen ticket twice.
import type { Server } from "node:http";

/** Whether a shop PC program answers on this port of this computer. */
async function isFasolya(port: number): Promise<boolean> {
  try {
    const r = await fetch(`http://127.0.0.1:${port}/setup/v1/status`, { signal: AbortSignal.timeout(3_000) });
    return typeof (await r.json() as { stage?: unknown } | null)?.stage === "string";
  } catch { return false; }
}

export function keepPort(opts: { server: Server; port: number;
  /** the developer's log (errorlog.ts); false while the PC has no business to log it for: asked again the next minute */
  warn: (reason: string) => Promise<boolean>;
  /** another Fasolya runs on this computer */
  onTwin: () => void;
  retryMs?: number; log?: (m: string) => void }) {
  const say = opts.log ?? ((m: string) => console.log(m));
  let timer: NodeJS.Timeout | null = null, stopped = false, told = false, warned = false;
  const open = () => { if (!stopped) opts.server.listen(opts.port, "127.0.0.1"); };
  opts.server.on("listening", () => say(`shop PC server on port ${opts.port}`));
  opts.server.on("error", (e: NodeJS.ErrnoException) => void (async () => {
    if (opts.server.listening) { say(`port ${opts.port}: ${e.message}`); return; }
    if (e.code === "EADDRINUSE" && await isFasolya(opts.port)) { say(`Fasolya runs already on port ${opts.port}: this copy stops`); opts.onTwin(); return; }
    const reason = e.code ?? e.message;
    if (!told) say(`port ${opts.port} is used by another program, or this PC may not use it (${reason}): tried again every minute`);
    told = true;
    if (!warned) warned = await opts.warn(reason).catch((w) => { say(`not logged: ${(w as Error).message}`); return false; });
    if (!stopped) timer = setTimeout(open, opts.retryMs ?? 60_000);
  })());
  open();
  return { stop() { stopped = true; if (timer) clearTimeout(timer); } };
}
