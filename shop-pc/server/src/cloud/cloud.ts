// shop-pc/server/src/cloud/cloud.ts — the shop PC's own connection to the cloud (CLAUDE.md section 2, Local server jobs), as the
// business's active local server: its device token (login_kind 'server', TOKEN SIGNING RULE b), which pairing holds in
// memory. With it the PC reads what exists only on the cloud (the waiting app orders, the customers' nicknames), calls the
// cloud functions made for it (set_pending_order_status), and hears the waiting orders change (Realtime).
// The token's business is the only one it ever asks for: the cloud's own policies give it nothing else
// (fn_rls_server_business, fn_server_login). The PC never holds any other cloud key (SYNC CREDENTIAL RULE).
// Pairing gets the token once the owner approves this PC, and a new one at every start and every day (pairing.ts).
import { createClient, type RealtimeChannel } from "@supabase/supabase-js";
import { failed, guarded } from "../tablets/guard.ts";

/** Why a cloud call failed, as a code the staff app has words for (CLEAR ERRORS): the cloud's own code (from its
 *  `details`, ERROR LAYERS RULE), or one of the PC's: CLOUD_NOT_PAIRED (it serves no business yet), CLOUD_LOGIN_REFUSED (its token ran
 *  out; the PC gets a new one within a minute), CLOUD_UNREACHABLE (no answer: the internet is down or too slow; or, since
 *  the PC started, the cloud could not be asked for a token yet). */
/** Its status is 502 for the PC's own codes (this PC is the tablet's gateway to the cloud), never 503 or 520, which
 *  Supabase's client retries by itself for a minute while the screen waits. */
export class CloudError extends Error {
  code: string;
  status: number;
  /** The row a refusal is about, when the cloud named one (fn_raise's `id`; SYNC_ROW_FAILED: the failing queue row). */
  id: number | null = null;
  /** The call reached the cloud but ran out of time, not because anything in it was wrong: the cloud's database stopped it
   *  at its time limit (Postgres 57014, statement timeout), or this PC's own wait (60 seconds for a bulk call) ran out with
   *  the line open but the answer not all in. A line that never opens (no internet: the name not found, the connection
   *  refused or never made) is not this. The code stays CLOUD_UNREACHABLE, so a tablet hears the same as before; only the
   *  sync worker reads this, to send fewer rows at a time (sync.ts, SYNC BATCH RULE: TOO HEAVY FOR THE CLOUD'S TIME). */
  timedOut = false;
  constructor(code: string, status: number, message = code) { super(message); this.code = code; this.status = status; }
}

export type CloudRead = { status: number; contentRange: string | null; body: string };
export type Cloud = {
  /** The business this PC serves; null while it is not paired. */
  businessId(): number | null;
  /** GET /rest/v1/<table>?<search> on the cloud as the server login. */
  read(table: string, search: URLSearchParams, headers?: { accept?: string; prefer?: string }): Promise<CloudRead>;
  /** POST /rest/v1/rpc/<name> on the cloud as the server login; its JSON answer. `bulk`: a background call that carries
   *  many rows (a sync batch, a page of the copy, the error rows), which may take a minute on a slow line; `quit` drops it
   *  at once when the PC stops. Without it, the 8 seconds a waiting tablet allows. */
  rpc<T = unknown>(name: string, body: Record<string, unknown>, bulk?: { quit?: AbortSignal }): Promise<T>;
  /** A cloud function (functions/v1/<name>) with this PC's device token, e.g. its DNS records (shop-pc-dns). */
  fn<T>(name: string, body: Record<string, unknown>): Promise<T>;
  /** Hears every change of one table of this business; onConnected after each (re)connection, when changes may have
   *  been missed. Returns the way to stop. */
  watch(table: string, onChange: (op: "INSERT" | "UPDATE" | "DELETE") => void, onConnected: () => void): () => void;
  /** A photo's file into the cloud's 'products' bucket at its path (replacing one sent before a crash), as this PC's own
   *  login: the bucket lets the business's active server write only its own business's folder (0041). */
  putPhoto(path: string, bytes: Buffer): Promise<void>;
  /** A photo's file from the bucket; null when the cloud has none at that path. */
  getPhoto(path: string): Promise<Buffer | null>;
  /** Takes these files out of the bucket (its own business's folder only, by the same policy). */
  removePhotos(paths: string[]): Promise<void>;
};

/** A photo (up to 1 MB) or many rows at once over a slow shop connection; only background workers wait for it. Why: with a
 *  tablet's 8 seconds, weak internet that needs 12 for a batch cut off every try, and nothing ever reached the cloud. */
const BULK_MS = 60_000;
const TIMEOUT_MS = 8_000;   // under the staff app's 10 seconds, so the tablet hears why instead of a bare TIMEOUT

/** The cloud's error answer turned into a CloudError: its own code when it sent one, otherwise the HTTP meaning. */
function failure(cloudStatus: number, text: string): CloudError {
  // never 503 or 520 to the tablet: Supabase's client retries those by itself, and the screen would hang on "loading"
  const status = cloudStatus >= 500 ? 502 : cloudStatus;
  let body: { code?: string; message?: string; details?: string | null } = {};
  try { body = JSON.parse(text); } catch { /* not JSON: a proxy's page */ }
  try {
    const d = body.details ? JSON.parse(body.details) as { code?: unknown; id?: unknown } : null;
    if (d && typeof d.code === "string") {
      const err = new CloudError(d.code, status, body.message);
      if (Number.isSafeInteger(d.id)) err.id = d.id as number;
      return err;
    }
  } catch { /* a detail that is not ours */ }
  // the device/sync token ran out or was rotated: withReauth asks pairing for fresh tokens right away (createCloudReauth,
  // at most once per 30 s) and retries once; nobody approves anything (a PC that was replaced hears SERVER_REPLACED instead,
  // ONE ACTIVE SERVER RULE)
  if (cloudStatus === 401 || body.code === "PGRST301" || body.code === "PGRST303") return new CloudError("CLOUD_LOGIN_REFUSED", 502, body.message);
  // the cloud's time limit cut the call off (Postgres 57014): no function can catch it (PL/pgSQL's WHEN OTHERS skips it), so
  // it never carries our own code. Why marked: a sync batch too heavy for that time failed the same way forever
  if (body.code === "57014") {
    const err = new CloudError("CLOUD_UNREACHABLE", 502, body.message);
    err.timedOut = true;
    return err;
  }
  if (cloudStatus >= 500) return new CloudError("CLOUD_UNREACHABLE", 502, body.message);
  return new CloudError("UNKNOWN", status, body.message ?? text.slice(0, 200));
}

/** The cloud out of reach. timedOut only when this PC's own wait ran out (AbortSignal.timeout's TimeoutError): fetch was
 *  then connected and waiting for the answer. A line that cannot open fails before that (a name not found, a refused
 *  connection, or undici's own 10-second connect limit, all a TypeError "fetch failed"), and the PC stopping is an
 *  AbortError. Why: a batch too slow for weak internet was sent again whole and cut off again after a minute, forever,
 *  while "no internet" must only wait. Example: 200 changes after an outage on a line of 6 KB a second need 70 seconds. */
function unreachable(e: unknown): CloudError {
  const err = new CloudError("CLOUD_UNREACHABLE", 502, (e as Error)?.message);
  err.timedOut = (e as Error)?.name === "TimeoutError";
  return err;
}

/** Shared auth recovery for `cloud` and `syncCloud`: when the cloud refuses a token (`CLOUD_LOGIN_REFUSED`), forces
 *  `pairing.renew(true)` at most once per cooldown (default 30 s), sharing one in-flight call across concurrent 401s.
 *  If renewal learns this PC was replaced or the business closed, notifies `onStateChange` (lifecycle) right away. */
export function createCloudReauth(opts: {
  renew: (force: boolean) => Promise<boolean>;
  hasToken: () => boolean;
  isStopped: () => boolean;
  onStateChange?: () => void;
  cooldownMs?: number;
  now?: () => number;
}): () => Promise<boolean> {
  const cooldownMs = opts.cooldownMs ?? 30_000;
  const now = opts.now ?? (() => performance.now());
  let inFlight: Promise<boolean> | null = null;
  let lastAttemptAt = -Infinity;
  return () => {
    if (inFlight) return inFlight;
    if (now() - lastAttemptAt < cooldownMs) return Promise.resolve(false);
    lastAttemptAt = now();
    inFlight = (async () => {
      try {
        await opts.renew(true);
        if (opts.isStopped()) { opts.onStateChange?.(); return false; }
        return opts.hasToken();
      } catch {
        return false;
      } finally {
        inFlight = null;
      }
    })();
    return inFlight;
  };
}

/** `token`: this PC's login, asked each time, since pairing renews it; `business`: the business it serves (pairing.ts);
 *  `onAuthRefused`: asks pairing for fresh logins right away when the cloud answers 401 (returns true when a fresh token
 *  is ready so the refused call is tried once more). */
export function createCloud(opts: { url: string; key: string; token: () => string | null; business: () => number | null; fetch?: typeof fetch;
  /** tests: the wait before joining again a live channel the cloud closed */ rejoinMs?: number;
  onAuthRefused?: () => Promise<boolean> }): Cloud {
  const doFetch = opts.fetch ?? fetch, rejoinMs = opts.rejoinMs ?? 5_000;
  const base = opts.url.replace(/\/+$/, "");
  const need = () => {
    const t = opts.token();
    if (!t) throw new CloudError(opts.business() === null ? "CLOUD_NOT_PAIRED" : "CLOUD_UNREACHABLE", 502);
    return t;
  };

  async function withReauth<T>(run: () => Promise<T>, quit?: AbortSignal): Promise<T> {
    try {
      return await run();
    } catch (e) {
      if (e instanceof CloudError && e.code === "CLOUD_LOGIN_REFUSED" && !quit?.aborted && opts.onAuthRefused) {
        if (await opts.onAuthRefused().catch(() => false) && !quit?.aborted) return await run();
      }
      throw e;
    }
  }

  async function send(path: string, init: RequestInit, timeoutMs = TIMEOUT_MS, quit?: AbortSignal): Promise<Response> {
    const t = need();
    try {
      const late = AbortSignal.timeout(timeoutMs);
      return await doFetch(base + path, { ...init, signal: quit ? AbortSignal.any([late, quit]) : late,
        headers: { apikey: opts.key, authorization: `Bearer ${t}`, ...(init.headers as Record<string, string>) } });
    } catch (e) {
      throw unreachable(e);
    }
  }

  /** The answer, whole; the line dropping halfway through it is the cloud out of reach too, not an unknown failure. Why photos too:
   *  the Wi-Fi dropped while a new PC fetched 300 photos, and the developer's log got a fault that does not exist. */
  const whole = <T>(body: Promise<T>) => body.catch((e) => { throw unreachable(e); });
  const textOf = (r: Response) => whole(r.text());

  return {
    businessId: opts.business,

    read(table, search, headers = {}) {
      return withReauth(async () => {
        const r = await send(`/rest/v1/${encodeURIComponent(table)}?${search}`, {
          headers: { accept: headers.accept ?? "application/json", ...(headers.prefer ? { prefer: headers.prefer } : {}) } });
        const body = await textOf(r);
        if (!r.ok && r.status !== 406) throw failure(r.status, body);   // 406: .single() found no row, the tablet reads it
        return { status: r.status, contentRange: r.headers.get("content-range"), body };
      });
    },

    fn<T>(name: string, body: Record<string, unknown>) {
      return withReauth(async () => {
        const r = await send(`/functions/v1/${encodeURIComponent(name)}`, { method: "POST",
          headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
        const text = await textOf(r);
        if (!r.ok) {
          let code = "UNKNOWN";
          try { code = (JSON.parse(text) as { code?: string }).code ?? code; } catch { /* a proxy's page */ }
          if (r.status === 401 || code === "PGRST301" || code === "PGRST303") throw new CloudError("CLOUD_LOGIN_REFUSED", 502);
          throw new CloudError(r.status >= 500 && code === "UNKNOWN" ? "CLOUD_UNREACHABLE" : code, r.status >= 500 ? 502 : r.status);
        }
        return (text ? JSON.parse(text) : null) as T;
      });
    },

    rpc<T>(name: string, body: Record<string, unknown>, bulk?: { quit?: AbortSignal }) {
      return withReauth(async () => {
        const r = await send(`/rest/v1/rpc/${encodeURIComponent(name)}`, { method: "POST",
          headers: { "content-type": "application/json" }, body: JSON.stringify(body) }, bulk ? BULK_MS : TIMEOUT_MS, bulk?.quit);
        const text = await textOf(r);
        if (!r.ok) throw failure(r.status, text);
        return (text ? JSON.parse(text) : null) as T;
      }, bulk?.quit);
    },

    putPhoto(path, bytes) {
      return withReauth(async () => {
        const r = await send(`/storage/v1/object/products/${path}`, { method: "POST",
          headers: { "content-type": "image/webp", "x-upsert": "true", "cache-control": "max-age=3600" }, body: new Uint8Array(bytes) }, BULK_MS);
        if (!r.ok) throw failure(r.status, await textOf(r));
      });
    },

    getPhoto(path) {
      return withReauth(async () => {
        const r = await send(`/storage/v1/object/authenticated/products/${path}`, { method: "GET" }, BULK_MS);
        // the bucket answers a missing file with 400 or 404 (its "not found" error)
        if (r.status === 404 || r.status === 400) { await r.body?.cancel().catch(() => undefined); return null; }
        if (!r.ok) throw failure(r.status, await textOf(r));
        return Buffer.from(await whole(r.arrayBuffer()));
      });
    },

    removePhotos(paths) {
      return withReauth(async () => {
        const r = await send("/storage/v1/object/products", { method: "DELETE",
          headers: { "content-type": "application/json" }, body: JSON.stringify({ prefixes: paths }) });
        if (!r.ok) throw failure(r.status, await textOf(r));
      });
    },

    watch(table, onChange, onConnected) {
      // one Realtime subscription per business for the whole PC, never one per tablet (CLAUDE.md section 2)
      const client = createClient(base, opts.key, { accessToken: async () => opts.token() });
      let channel: RealtimeChannel | null = null, stopped = false, waiting: NodeJS.Timeout | null = null, gen = 0;
      const schedule = (ms: number) => {
        if (stopped) return;
        if (waiting) clearTimeout(waiting);
        waiting = setTimeout(join, ms);
        waiting.unref();
      };
      // the login first, then the join. Why: joined in the same instant, the join goes out without it, and the cloud keeps the
      // PC as a stranger: an empty "something changed" for every business's orders, instead of its own (owner, 2026-12-02)
      // no login yet (the PC started while the internet was down): joined once pairing has one, never as a stranger
      const join = () => void (async () => {
        const mine = ++gen;
        if (waiting) { clearTimeout(waiting); waiting = null; }
        if (stopped) return;
        if (!opts.token()) { schedule(5_000); return; }
        await client.realtime.setAuth();
        if (stopped || mine !== gen) return;
        // Clear channel before removeChannel so the old channel's synchronous CLOSED event never triggers a rejoin loop.
        const prev = channel;
        channel = null;
        if (prev) void client.removeChannel(prev);
        const next = client.channel(`shop-pc-${table}-${Math.random().toString(36).slice(2)}`);
        channel = next;
        next
          .on("postgres_changes", { event: "*", schema: "public", table }, guarded("a change from the cloud", (p: { eventType: "INSERT" | "UPDATE" | "DELETE" }) => {
            if (!stopped && channel === next) onChange(p.eventType);
          }))
          .subscribe(guarded("a live connection to the cloud", (status) => {
            if (stopped || channel !== next) return;
            if (status === "SUBSCRIBED") onConnected();
            // the cloud closed it itself (a login it no longer takes): ask for a fresh login right away and join again
            // (the library joins again after a lost connection, never after this). Example: the PC's login was renewed a
            // moment late; no app order and no ticket came by itself until a restart
            else if (status === "CLOSED") {
              void opts.onAuthRefused?.().catch(() => false);
              schedule(rejoinMs);
            }
          }));
      })().catch((e) => {   // without it the PC would hear nothing more from the cloud: tried again in a minute
        failed("a live connection to the cloud", e);
        schedule(60_000);
      });
      join();
      return () => {
        stopped = true; gen++;
        if (waiting) { clearTimeout(waiting); waiting = null; }
        const prev = channel; channel = null;
        if (prev) void client.removeChannel(prev);
        client.realtime.disconnect();
      };
    },
  };
}
