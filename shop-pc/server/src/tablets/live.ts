// shop-pc/server/src/tablets/live.ts — live updates on the shop's network (CLAUDE.md section 2, Local server jobs: "Broadcast
// live changes to staff devices ... from LISTEN/NOTIFY"). It speaks the part of Supabase Realtime's protocol the staff app
// uses (a WebSocket at /realtime/v1/websocket, protocol 2.0.0: [join_ref, ref, topic, event, payload]), so the app's own
// `.on("postgres_changes", …)` subscriptions work unchanged on the shop PC.
// One dedicated database connection LISTENs on channel sync_queue, where the database names the business, the table and
// the change of every write (fn_sync_enqueue, 0156). Each change goes only to the channels of tablets logged in to that
// business (BUSINESS ISOLATION RULE), and carries no row: the screen reads again through RLS (REALTIME RULE).
// Why no row: the app only uses a change to re-read, and sending rows would mean checking RLS per tablet per change.
import { WebSocketServer, type RawData, type WebSocket } from "ws";
import type { IncomingMessage } from "node:http";
import type { Duplex } from "node:stream";
import type pg from "pg";
import { openClient } from "../database/db.ts";
import { guarded, pathOf } from "./guard.ts";
import { fitsDoor, verifyJwt, type Claims, type Door } from "./jwt.ts";

export type Change = { id_business: number; table: string | null; op: "INSERT" | "UPDATE" | "DELETE" };
type Binding = { id: number; event: string; schema: string; table: string };
/** claims null: joined but not logged in yet. The Supabase client joins first and sends its login right after the join
 *  is accepted ("access_token"); until then the channel hears nothing. */
type Channel = { joinRef: string | null; claims: Claims | null; token?: string; bindings: Binding[] };
/** door: set for a tablet that came in through the emergency door (emergency.ts); its logins follow the door's rule. */
type Client = { ws: WebSocket; channels: Map<string, Channel>; door?: Door;
  /** the device's address; whether anyone logged in on it yet; looks since it opened, and since its last message (LOOK_MS) */
  from: string; loggedIn: boolean; age: number; silent: number };

const NAME = /^[a-z_][a-z0-9_]*$/;
const EVENTS = new Set(["*", "INSERT", "UPDATE", "DELETE"]);
const MAX_CHANNELS = 50;   // a screen opens a few; more is a broken or hostile tablet
const STILL_ACTIVE_MS = 5 * 60_000;   // every open connection's person is asked again this often
const LOGIN_WAIT_MS = 10_000;   // a channel that has not logged in by then is closed
// The connections themselves. Why: anyone on the Wi-Fi may open one before logging in, and it stayed forever; thousands of them
// used up the PC's memory, and every tablet showed "server offline".
const LOOK_MS = 10_000;         // how often every connection is looked at
const NO_LOGIN_LOOKS = 3;       // 30 seconds without any login: closed
const SILENT_LOOKS = 9;         // 90 seconds without a message: closed. The app says "I'm here" every 25 seconds (a browser slows it to a minute while hidden)
const MAX_PER_DEVICE = 50;      // a tablet opens one or two. Per device: with one limit for all, a stranger could take every place

const deviceOf = (req: IncomingMessage) => req.socket.remoteAddress ?? "";

/** Reads one wake-up: {"id_business", "table", "op"}; null when it is not one (never trusted further than that). */
export function readChange(payload: string): Change | null {
  try {
    const c = JSON.parse(payload) as Record<string, unknown>;
    if (!Number.isSafeInteger(c.id_business) || typeof c.table !== "string" || !NAME.test(c.table)) return null;
    if (c.op !== "INSERT" && c.op !== "UPDATE" && c.op !== "DELETE") return null;
    return { id_business: c.id_business as number, table: c.table, op: c.op };
  } catch { return null; }
}

/** verify: also accepts the cloud's own staff logins (cloud mode with a shop PC: jwt.ts, createCloudVerifier).
 *  active: whether the person may still use the app (staff-now.ts), asked when a channel logs in, whenever the business's staff
 *  change, and every 5 minutes (in cloud mode staff change on the cloud). Not active: the channel closes. Why: a waiter switched
 *  off in the middle of a shift kept hearing every change until their login ran out. No answer (the internet is down): it stays. */
export function createLive(opts: { key: string; now?: () => number; mode?: () => "local" | "cloud" | undefined;
  verify?: (token: string, now: number) => Claims | null;
  active?: (token: string, claims: Claims) => Promise<boolean> }) {
  const now = opts.now ?? (() => Math.floor(Date.now() / 1000));
  /** A login this PC signed, or (cloud mode only) one the cloud signed, that may be used at the address the tablet came in on
   *  (fitsDoor: an emergency login only at the open door, the door no other login). */
  const check = (c: Client, token: string) => {
    const cloud = (opts.mode?.() ?? "cloud") === "cloud";
    const claims = verifyJwt(token, opts.key, now()) ?? (cloud ? opts.verify?.(token, now()) : null) ?? null;
    if (!claims || !fitsDoor(claims, c.door)) return null;
    c.loggedIn = true;
    return claims;
  };
  const wss = new WebSocketServer({ noServer: true, maxPayload: 64 * 1024 });
  const clients = new Set<Client>();
  let nextId = 1;

  const send = (c: Client, frame: unknown[]) => { if (c.ws.readyState === c.ws.OPEN) c.ws.send(JSON.stringify(frame)); };
  const reply = (c: Client, joinRef: string | null, ref: string | null, topic: string, status: "ok" | "error", response: object) =>
    send(c, [joinRef, ref, topic, "phx_reply", { status, response }]);

  const shut = (c: Client, topic: string, ch: Channel) => {
    if (c.channels.get(topic) === ch) { c.channels.delete(topic); send(c, [ch.joinRef, null, topic, "phx_close", {}]); }
  };
  /** Asks again about every open channel of one business (null: of every one); each login is asked once, however many channels. */
  function askAgain(idBusiness: number | null) {
    if (!opts.active) return;
    const byToken = new Map<string, { claims: Claims; open: [Client, string, Channel][] }>();
    for (const c of clients) for (const [topic, ch] of c.channels) {
      if (!ch.claims || !ch.token || (idBusiness !== null && ch.claims.id_business !== idBusiness)) continue;
      const one = byToken.get(ch.token) ?? { claims: ch.claims, open: [] };
      one.open.push([c, topic, ch]); byToken.set(ch.token, one);
    }
    for (const [token, { claims, open }] of byToken) {
      void opts.active(token, claims).then((ok) => { if (!ok) for (const [c, topic, ch] of open) if (ch.token === token) shut(c, topic, ch); }, () => undefined);
    }
  }
  const asking = setInterval(guarded("the live connections' logins", () => askAgain(null)), STILL_ACTIVE_MS);
  asking.unref();
  const looking = setInterval(guarded("the live connections' limits", () => {
    for (const c of clients) if ((++c.age >= NO_LOGIN_LOOKS && !c.loggedIn) || ++c.silent >= SILENT_LOOKS) c.ws.terminate();   // a real tablet connects again by itself
  }), LOOK_MS);
  looking.unref();
  const askOne = (c: Client, topic: string, ch: Channel) => {
    if (opts.active && ch.claims && ch.token) void opts.active(ch.token, ch.claims).then((ok) => { if (!ok) shut(c, topic, ch); }, () => undefined);
  };

  function join(c: Client, joinRef: string | null, ref: string | null, topic: string, payload: Record<string, unknown>) {
    // a login sent with the join must be one this PC signed; none at all is allowed, for a few seconds (Channel)
    const given = typeof payload.access_token === "string";
    const claims = given ? check(c, payload.access_token as string) : null;
    if (given && !claims) { reply(c, joinRef, ref, topic, "error", { reason: "LOGIN_AGAIN" }); return; }
    if (!c.channels.has(topic) && c.channels.size >= MAX_CHANNELS) { reply(c, joinRef, ref, topic, "error", { reason: "TOO_MANY_CHANNELS" }); return; }
    const config = (payload.config ?? {}) as { postgres_changes?: unknown };
    const wanted = Array.isArray(config.postgres_changes) ? config.postgres_changes : [];
    const bindings: Binding[] = [];
    for (const w of wanted as Record<string, unknown>[]) {
      // only what the staff app asks: one table of the public schema, any or one kind of change, no row filter
      if (w?.schema !== "public" || typeof w.table !== "string" || !NAME.test(w.table) || !EVENTS.has(String(w.event)) || w.filter !== undefined) {
        reply(c, joinRef, ref, topic, "error", { reason: "UNSUPPORTED_SUBSCRIPTION" });
        return;
      }
      bindings.push({ id: nextId++, event: String(w.event), schema: "public", table: w.table });
    }
    const channel: Channel = { joinRef, claims, token: given ? payload.access_token as string : undefined, bindings };
    c.channels.set(topic, channel);
    reply(c, joinRef, ref, topic, "ok", { postgres_changes: bindings });
    askOne(c, topic, channel);
    if (!claims) setTimeout(() => {
      if (c.channels.get(topic) === channel && !channel.claims) { c.channels.delete(topic); send(c, [joinRef, null, topic, "phx_close", {}]); }
    }, LOGIN_WAIT_MS).unref();
  }

  function onMessage(c: Client, raw: string) {
    c.silent = 0;
    let msg: unknown;
    try { msg = JSON.parse(raw); } catch { return; }
    if (!Array.isArray(msg) || msg.length !== 5 || typeof msg[2] !== "string" || typeof msg[3] !== "string") return;
    const [joinRef, ref, topic, event] = msg as [string | null, string | null, string, string];
    const payload = (msg[4] && typeof msg[4] === "object" ? msg[4] : {}) as Record<string, unknown>;
    if (topic === "phoenix" && event === "heartbeat") { reply(c, null, ref, "phoenix", "ok", {}); return; }
    if (event === "phx_join") { join(c, joinRef, ref, topic, payload); return; }
    if (event === "phx_leave") { c.channels.delete(topic); reply(c, joinRef, ref, topic, "ok", {}); return; }
    if (event === "access_token") {
      // the first login opens the channel; a renewed one keeps it only for the same business and person; anything
      // else closes it
      const ch = c.channels.get(topic);
      const claims = typeof payload.access_token === "string" ? check(c, payload.access_token) : null;
      if (!ch) return;
      if (claims && (!ch.claims || (claims.id_business === ch.claims.id_business && claims.id_staff === ch.claims.id_staff))) {
        ch.claims = claims; ch.token = payload.access_token as string;
        askOne(c, topic, ch);
      } else { c.channels.delete(topic); send(c, [ch.joinRef, null, topic, "phx_close", {}]); }
    }
    // broadcast and presence are not used by the staff app: ignored
  }

  /** Tells every channel of that business that shows the table. A login past its 12 hours, or an emergency login once
   *  the door has shut, gets nothing more: its channel is closed, and the app's next call signs it out (STAFF TOKEN RULE). */
  function deliver(change: Change) {
    // someone switched off, removed or given a new password, or the business closed: ask about its open channels again
    if (change.table === "staff" || change.table === "business") askAgain(change.id_business);
    const at = new Date().toISOString();
    for (const c of clients) {
      for (const [topic, ch] of c.channels) {
        if (!ch.claims || ch.claims.id_business !== change.id_business) continue;
        if (ch.claims.exp <= now() || !fitsDoor(ch.claims, c.door)) { c.channels.delete(topic); send(c, [ch.joinRef, null, topic, "phx_close", {}]); continue; }
        const hit = ch.bindings.filter((b) => (change.table === null || b.table === change.table) && (b.event === "*" || b.event === change.op));
        for (const table of new Set(hit.map((b) => b.table))) {
          const ids = hit.filter((b) => b.table === table).map((b) => b.id);
          send(c, [null, null, topic, "postgres_changes", { ids, data: { schema: "public", table, commit_timestamp: at,
            type: change.op, columns: [], record: {}, old_record: {}, errors: null } }]);
        }
      }
    }
  }

  wss.on("connection", guarded("a live connection", (ws: WebSocket, req: IncomingMessage, door?: Door) => {
    const c: Client = { ws, channels: new Map(), door, from: deviceOf(req), loggedIn: false, age: 0, silent: 0 };
    clients.add(c);
    // a message that fails in a way nobody foresaw ends only its own connection (guard.ts); a real tablet connects again
    ws.on("message", guarded("a live message", (data: RawData, isBinary: boolean) => { if (!isBinary) onMessage(c, data.toString()); }, () => ws.terminate()));
    ws.on("close", () => clients.delete(c));
    ws.on("error", () => clients.delete(c));
  }, (ws) => ws.terminate()));

  return {
    deliver,
    /** The HTTP server's upgrade: only the realtime address becomes a WebSocket. door: the emergency door's own upgrade
     *  passes it, so its tablets' logins follow the door's rule (fitsDoor). */
    upgrade(req: IncomingMessage, socket: Duplex, head: Buffer, door?: Door) {
      if (pathOf(req) !== "/realtime/v1/websocket") { socket.destroy(); return; }
      const from = deviceOf(req);
      let open = 0;
      for (const c of clients) if (c.from === from) open++;
      if (open >= MAX_PER_DEVICE) { socket.destroy(); return; }
      wss.handleUpgrade(req, socket, head, (ws) => wss.emit("connection", ws, req, door));
    },
    /** After the database connection was lost, any table may have changed: every screen reads again (Resync). */
    resyncAll() {
      const ids = new Set<number>();
      for (const c of clients) for (const ch of c.channels.values()) if (ch.claims) ids.add(ch.claims.id_business);
      for (const id of ids) deliver({ id_business: id, table: null, op: "UPDATE" });
    },
    /** Drops every currently connected tablet (e.g. on "Sign out this PC") while keeping wss alive so a re-paired business works. */
    disconnectAll() { for (const c of clients) c.ws.terminate(); },
    close() { clearInterval(asking); clearInterval(looking); for (const c of clients) c.ws.terminate(); wss.close(); },
  };
}

/** The one LISTEN connection (design notes, Database Connections: a LISTEN needs a connection of its own); onQueued wakes
 *  the sync worker. When it is lost
 *  it connects again after 2 seconds and tells every screen to read again, since changes may have been missed. */
export function listen(dbUrl: string, live: ReturnType<typeof createLive>, onQueued?: () => void): { close(): Promise<void> } {
  let client: pg.Client | null = null, stopped = false, timer: NodeJS.Timeout | null = null, lost = false;
  const connect = async () => {
    const c: pg.Client = openClient(dbUrl, () => retry());
    // every wake-up is a queued change: the screens of its business, and the sync worker (sync.ts)
    c.on("notification", guarded("a database wake-up", (n) => { const change = n.payload ? readChange(n.payload) : null; if (change) { live.deliver(change); onQueued?.(); } }));
    const retry = () => {
      if (stopped || client !== c) return;
      client = null; lost = true;
      timer = setTimeout(() => void connect(), 2000);
    };
    c.on("end", retry);
    client = c;
    try {
      await c.connect();
      await c.query("LISTEN sync_queue");
      if (lost) { lost = false; live.resyncAll(); }
    } catch (e) {
      console.error("live updates: cannot listen:", (e as Error).message);
      retry();
    }
  };
  void connect();
  return {
    async close() {
      stopped = true;
      if (timer) clearTimeout(timer);
      await client?.end().catch(() => undefined);
    },
  };
}
