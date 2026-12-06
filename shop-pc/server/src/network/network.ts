// shop-pc/server/src/network/network.ts — which of the PC's network cards the tablets reach it on (owner, 2026-12-02). The address
// is what <slug>.local.fasolya.com points to (https.ts), what the PC answers for its announced name, and what its QR code
// opens (emergency.ts).
//   - One card with a shop-network address: that one, nothing asked.
//   - More than one (Windows' Linux tools, VirtualBox, Docker and some VPNs add hidden cards with addresses of their own,
//     which lead only inside the PC): the setup page lists them and the owner chooses. The card that leads to the
//     router is shown as recommended, and is used until someone chooses, so tablets work meanwhile. Until that route is
//     known (a restart, before the first look finishes), no card is used: the first card in the list is often a hidden
//     one, and the name would point there until the next look. Once the route is known the name is pointed at once
//     (main.ts), not at the next 5 minutes.
//   - The CARD is remembered, never its address: the router (DHCP) may give the PC a new address any day, and the PC
//     follows its card to it.
//   - The chosen card gone (cable out, card swapped): one card left is used; several, and the question comes back.
//     A new card later (a VPN installed) changes nothing: the chosen one stays.
// Why: the first local address was taken before; a hidden card listed first pointed the name to an address no tablet
// reaches, and every tablet showed "server offline" on a normal day. Example: Riva's laptop had 172.20.48.1 (Linux tools)
// before its Wi-Fi 192.168.1.20.
import { networkInterfaces } from "node:os";
import { createSocket } from "node:dgram";
import { readFileSync, writeFileSync, renameSync } from "node:fs";

export type Card = { name: string; address: string };
export type NetworkStatus = { cards: Card[]; chosen: string | null; recommended: string | null; address: string | null; ask: boolean };

const isPrivate = (ip: string) => {
  const p = ip.split(".").map(Number);
  return p[0] === 10 || (p[0] === 172 && p[1] >= 16 && p[1] <= 31) || (p[0] === 192 && p[1] === 168);
};

/** The PC's cards with an IPv4 address on a shop's network (private), each once, in the system's order. */
export function listCards(list = networkInterfaces()): Card[] {
  const out: Card[] = [];
  for (const [name, addrs] of Object.entries(list)) {
    const a = (addrs ?? []).find((x) => x.family === "IPv4" && !x.internal && isPrivate(x.address));
    if (a) out.push({ name, address: a.address });
  }
  return out;
}

/** The address the PC sends from toward the internet: the card that leads to the router. Nothing is sent (a UDP
 *  "connect" only asks the system for its route); null with no route at all. */
export function routeAddress(): Promise<string | null> {
  return new Promise((resolve) => {
    const s = createSocket("udp4");
    const done = (ip: string | null) => { try { s.close(); } catch { /* closed already */ } resolve(ip); };
    s.on("error", () => done(null));
    s.connect(53, "8.8.8.8", () => { try { done(s.address().address); } catch { done(null); } });
  });
}

/** Keeps the chosen card in `file` (its name only) and works out the address from it. `list` and `route` stand in for the
 *  system in tests. */
export function createNetwork(opts: { file: string; list?: () => Card[]; route?: () => Promise<string | null>; log?: (m: string) => void }) {
  const say = opts.log ?? ((m: string) => console.log(`network: ${m}`));
  const cards = opts.list ?? (() => listCards());
  let chosen: string | null = null;
  try { const c = JSON.parse(readFileSync(opts.file, "utf8")).card; if (typeof c === "string") chosen = c; } catch { /* none chosen yet */ }
  let routeIp: string | null = null;

  function status(): NetworkStatus {
    const list = cards();
    // several cards and the route not known yet: recommend nothing. The first card is often a hidden one (172.20.48.1).
    const recommended = routeIp ? list.find((c) => c.address === routeIp)?.name ?? null : (list.length === 1 ? list[0]?.name ?? null : null);
    const mine = list.find((c) => c.name === chosen);
    // one card: that one; the chosen card while it is there; else the recommended one, asked about when there are several
    const use = list.length === 1 ? list[0] : mine ?? (recommended ? list.find((c) => c.name === recommended) ?? null : null);
    return { cards: list, chosen: mine ? chosen : null, recommended, address: use?.address ?? null, ask: list.length > 1 && !mine };
  }

  /** Looks again which card leads to the router (at start, then every minute). */
  async function refresh() { routeIp = await (opts.route ?? routeAddress)().catch(() => null); }

  return {
    status,
    address: () => status().address,
    refresh,
    /** A staff member's choice; false when no such card is there now (it was unplugged meanwhile). */
    choose(name: string): boolean {
      if (!cards().some((c) => c.name === name)) return false;
      writeFileSync(`${opts.file}.new`, JSON.stringify({ card: name }), { mode: 0o600, flush: true });
      renameSync(`${opts.file}.new`, opts.file);
      chosen = name;
      say(`tablets reach this PC on ${name} (${status().address})`);
      return true;
    },
  };
}
export type Network = ReturnType<typeof createNetwork>;
