// shop-pc/server/src/cloud.ts — the shop PC's own connection to the cloud (CLAUDE.md section 2, Local server jobs), as the
// business's active local server: its device token (login_kind 'server', TOKEN SIGNING RULE b), which pairing saves in a
// file. With it the PC reads what exists only on the cloud (the waiting app orders, the customers' nicknames), calls the
// cloud functions made for it (set_pending_order_status), and hears the waiting orders change (Realtime).
// The token's business is the only one it ever asks for: the cloud's own policies give it nothing else
// (fn_rls_server_business, fn_server_login). The PC never holds any other cloud key (SYNC CREDENTIAL RULE).
// Pairing writes the token file once the owner approves this PC, and renews it every day (pairing.ts).
import { readFileSync } from "node:fs";
import { createClient, type RealtimeChannel } from "@supabase/supabase-js";
import { failed, guarded } from "./guard.ts";

/** Why a cloud call failed, as a code the staff app has words for (CLEAR ERRORS): the cloud's own code (from its
 *  `details`, ERROR LAYERS RULE), or one of the PC's: CLOUD_NOT_PAIRED (no device token yet), CLOUD_LOGIN_REFUSED (it ran
 *  out; the PC gets a new one within a minute), CLOUD_UNREACHABLE (no answer: the internet is down or too slow). */
/** Its status is 502 for the PC's own codes (this PC is the tablet's gateway to the cloud), never 503 or 520, which
 *  Supabase's client retries by itself for a minute while the screen waits. */
export class CloudError extends Error {
  code: string;
  status: number;
  /** The row a refusal is about, when the cloud named one (fn_raise's `id`; SYNC_ROW_FAILED: the failing queue row). */
  id: number | null = null;
  constructor(code: string, status: number, message = code) { super(message); this.code = code; this.status = status; }
}

export type CloudRead = { status: number; contentRange: string | null; body: string };
export type Cloud = {
  /** The business of the device token; null while the PC is not paired. */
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

/** The device token's business, read from its middle part. The PC trusts its own file; the cloud checks the signature. */
function businessOf(token: string): number | null {
  try {
    const claims = JSON.parse(Buffer.from(token.split(".")[1] ?? "", "base64url").toString("utf8")) as { id_business?: unknown };
    const id = Number(claims.id_business);
    return Number.isSafeInteger(id) && id > 0 ? id : null;
  } catch { return null; }
}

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
  // the device token ran out, e.g. after a day off: lifecycle.ts asks for a new one every minute, nobody approves anything
  // (a PC that was replaced hears SERVER_REPLACED instead, ONE ACTIVE SERVER RULE)
  if (cloudStatus === 401 || body.code === "PGRST301" || body.code === "PGRST303") return new CloudError("CLOUD_LOGIN_REFUSED", 502, body.message);
  if (cloudStatus >= 500) return new CloudError("CLOUD_UNREACHABLE", 502, body.message);
  return new CloudError("UNKNOWN", status, body.message ?? text.slice(0, 200));
}

export function createCloud(opts: { url: string; key: string; tokenFile: string; fetch?: typeof fetch }): Cloud {
  const doFetch = opts.fetch ?? fetch;
  const base = opts.url.replace(/\/+$/, "");
  // read each time: pairing (or a new approval) replaces the file without a restart
  const token = (): string | null => {
    try { const t = readFileSync(opts.tokenFile, "utf8").trim(); return t.split(".").length === 3 ? t : null; } catch { return null; }
  };
  const need = () => { const t = token(); if (!t) throw new CloudError("CLOUD_NOT_PAIRED", 502); return t; };

  async function send(path: string, init: RequestInit, timeoutMs = TIMEOUT_MS, quit?: AbortSignal): Promise<Response> {
    const t = need();
    try {
      const late = AbortSignal.timeout(timeoutMs);
      return await doFetch(base + path, { ...init, signal: quit ? AbortSignal.any([late, quit]) : late,
        headers: { apikey: opts.key, authorization: `Bearer ${t}`, ...(init.headers as Record<string, string>) } });
    } catch (e) {
      throw new CloudError("CLOUD_UNREACHABLE", 502, (e as Error).message);
    }
  }

  /** The answer's text; the line dropping halfway through it is the cloud out of reach too, not an unknown failure. */
  const textOf = (r: Response) => r.text().catch((e) => { throw new CloudError("CLOUD_UNREACHABLE", 502, (e as Error).message); });

  return {
    businessId: () => { const t = token(); return t ? businessOf(t) : null; },

    async read(table, search, headers = {}) {
      const r = await send(`/rest/v1/${encodeURIComponent(table)}?${search}`, {
        headers: { accept: headers.accept ?? "application/json", ...(headers.prefer ? { prefer: headers.prefer } : {}) } });
      const body = await textOf(r);
      if (!r.ok && r.status !== 406) throw failure(r.status, body);   // 406: .single() found no row, the tablet reads it
      return { status: r.status, contentRange: r.headers.get("content-range"), body };
    },

    async fn<T>(name: string, body: Record<string, unknown>) {
      const r = await send(`/functions/v1/${encodeURIComponent(name)}`, { method: "POST",
        headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
      const text = await textOf(r);
      if (!r.ok) {
        let code = "UNKNOWN";
        try { code = (JSON.parse(text) as { code?: string }).code ?? code; } catch { /* a proxy's page */ }
        throw new CloudError(r.status >= 500 && code === "UNKNOWN" ? "CLOUD_UNREACHABLE" : code, r.status >= 500 ? 502 : r.status);
      }
      return (text ? JSON.parse(text) : null) as T;
    },

    async rpc<T>(name: string, body: Record<string, unknown>, bulk?: { quit?: AbortSignal }) {
      const r = await send(`/rest/v1/rpc/${encodeURIComponent(name)}`, { method: "POST",
        headers: { "content-type": "application/json" }, body: JSON.stringify(body) }, bulk ? BULK_MS : TIMEOUT_MS, bulk?.quit);
      const text = await textOf(r);
      if (!r.ok) throw failure(r.status, text);
      return (text ? JSON.parse(text) : null) as T;
    },

    async putPhoto(path, bytes) {
      const r = await send(`/storage/v1/object/products/${path}`, { method: "POST",
        headers: { "content-type": "image/webp", "x-upsert": "true", "cache-control": "max-age=3600" }, body: new Uint8Array(bytes) }, BULK_MS);
      if (!r.ok) throw failure(r.status, await r.text());
    },

    async getPhoto(path) {
      const r = await send(`/storage/v1/object/authenticated/products/${path}`, { method: "GET" }, BULK_MS);
      // the bucket answers a missing file with 400 or 404 (its "not found" error)
      if (r.status === 404 || r.status === 400) { await r.body?.cancel(); return null; }
      if (!r.ok) throw failure(r.status, await r.text());
      return Buffer.from(await r.arrayBuffer());
    },

    async removePhotos(paths) {
      const r = await send("/storage/v1/object/products", { method: "DELETE",
        headers: { "content-type": "application/json" }, body: JSON.stringify({ prefixes: paths }) });
      if (!r.ok) throw failure(r.status, await r.text());
    },

    watch(table, onChange, onConnected) {
      const t = token();
      if (!t) return () => undefined;
      // one Realtime subscription per business for the whole PC, never one per tablet (CLAUDE.md section 2)
      const client = createClient(base, opts.key, { accessToken: async () => token() ?? t });
      let channel: RealtimeChannel | null = null, stopped = false;
      // the login first, then the join. Why: joined in the same instant, the join goes out without it, and the cloud keeps the
      // PC as a stranger: an empty "something changed" for every business's orders, instead of its own (owner, 2026-12-02)
      const join = () => void client.realtime.setAuth().then(() => {
        if (stopped) return;
        channel = client.channel(`shop-pc-${table}`)
          .on("postgres_changes", { event: "*", schema: "public", table }, guarded("a change from the cloud", (p: { eventType: "INSERT" | "UPDATE" | "DELETE" }) => onChange(p.eventType)))
          .subscribe(guarded("a live connection to the cloud", (status) => { if (status === "SUBSCRIBED") onConnected(); }));
      }).catch((e) => {   // without it the PC would hear nothing more from the cloud: tried again in a minute
        failed("a live connection to the cloud", e);
        if (!stopped) setTimeout(join, 60_000).unref();
      });
      join();
      return () => { stopped = true; if (channel) void client.removeChannel(channel); client.realtime.disconnect(); };
    },
  };
}
