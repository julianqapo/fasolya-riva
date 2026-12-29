// shop-pc/server/src/start/pairing.ts — making this PC the business's server (CLAUDE.md section 2, Installation and pairing;
// sql/RULES.md SERVER APPROVAL RULE, ONE ACTIVE SERVER RULE, SHOP PC SECRET RULE, TOKEN SIGNING RULE b):
//   1. any active staff member (or the owner) logs in on the PC's setup page: the PC checks that login with the cloud's
//      signing function and, as that person, asks to become the server (request_local_server). The PC only waits;
//   2. only the owner approves it, from anywhere (Settings → Shop PC); from then on the signing function gives this PC its
//      device token (reads and answers on the cloud) and its sync token (sends its changes), for one day each, and the PC
//      asks again before they run out. A PC switched off (a newer one approved) gets nothing more: it stops for good.
// The PC keeps no file about its business (owner, 2026-12-03): it is a container, and the login and the owner's yes make it
// the business's. At every start it knows where it stands from two places:
//   - its own database, which holds the business once it was copied here (a hybrid PC works on without internet);
//   - the cloud, which finds the business this PC was approved for by the PC's secret alone.
//   Why no file: it was one more copy that could be wrong. Example: the power went out while pairing.json was written; in the
//   morning the PC knew no business, and the restaurant's bills lay in its database with no way in.
// Its secret is worked out at every start from its own key (key.ts) and the moment its database was built, so a machine without
// both is not this PC; emptied (Start again on this PC), it is a new one. The cloud keeps only its fingerprint. The secret and the
// two logins live in this program's memory. What the person typed is never kept.
import { createHash, createHmac } from "node:crypto";
import { openClient } from "../database/db.ts";

/** Where the PC is in pairing, as the setup page shows it. */
export type Stage = "unpaired" | "waiting" | "request_gone" | "approved" | "preparing" | "ready" | "replaced" | "closed";

/** What the PC knows about its pairing, in memory only. */
export type PairingState = {
  id_local_server: string;                  // this PC's id: its secret's fingerprint
  slug: string | null;
  asked_by: string | null;
  asked_at: string | null;
  paired: boolean;                          // it serves a business: the cloud gave it logins, or its own database holds its copy
  answer: string | null;                    // the cloud's last answer while not paired (SERVER_NOT_APPROVED, SERVER_NOT_ACTIVE)
  id_business: number | null;
  type: string | null;
  sync_type: "cloud" | "hybrid" | null;     // null: the cloud has not said yet
  switch_requested_to: "cloud" | "hybrid" | null;
  expires_at: number | null;                // the logins' end (seconds)
  local_ready: boolean;                     // the business was copied here (LOCAL START RULE): the PC takes logins
  moved: boolean;                           // the business went back to the cloud: this PC prints for it, and its own copy is old (SYNC BARRIER)
  replaced: boolean;                        // switched off for good (ONE ACTIVE SERVER RULE)
  closed: boolean;                          // the business was closed (CLOSED BUSINESS RULE)
};

/** The business this PC's own database holds, and how far its copy is:
 *  half: the first copy is under way (download.ts); ready: at work; moved: the business went back to the cloud. */
export type OwnCopy = { id_business: number; slug: string; type: string; pc: string | null; replaced: boolean; stage: "half" | "ready" | "moved" };
/** This PC's own database, for pairing (ownDatabase; a test passes its own). */
export type OwnDatabase = {
  /** when it was built (its first migration): another moment after "Start again on this PC" */
  read(): Promise<{ built: string; copy: OwnCopy | null }>;
  /** the copy is finished and the cloud knows: from now on the database takes orders */
  open(idBusiness: number): Promise<void>;
};

/** The same marks the SYNC BARRIER leaves: 'hybrid' is at work, 'cloud' and locked has moved back (sync_barrier_end); 'cloud' and
 *  not locked is a copy not finished yet, as download.ts writes it. */
export function ownDatabase(adminUrl: string): OwnDatabase {
  const as = async <T>(run: (c: ReturnType<typeof openClient>) => Promise<T>) => {
    const c = openClient(adminUrl);
    await c.connect();
    try { return await run(c); } finally { await c.end().catch(() => undefined); }
  };
  return {
    read: () => as(async (c) => {
      // always migration #1's timestamp (never the earliest applied_at across all rows): a later update run while the
      // PC's clock is behind install time (e.g. a dead clock battery after a power cut) would otherwise record an earlier
      // applied_at, change this PC's secret/id, and permanently mark it SERVER_REPLACED
      const built = (await c.query("SELECT pg_catalog.to_char(applied_at AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISSUS') AS b FROM public.schema_migration ORDER BY version ASC LIMIT 1")).rows[0]?.b as string | null | undefined;
      if (!built) throw new Error("this PC's database was never built");
      const r = (await c.query(`SELECT b.id, b.organization_slug AS slug, t.name AS type, b.sync_type::text AS sync_type, s.id_local_server::text AS pc,
          COALESCE(s.is_replaced, false) AS replaced, COALESCE(s.is_lockdown_mode, false) AS locked
        FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type LEFT JOIN public.business_sync s ON s.id_business = b.id
        ORDER BY b.id LIMIT 1`)).rows[0];
      return { built, copy: r ? { id_business: Number(r.id), slug: r.slug, type: r.type, pc: r.pc, replaced: r.replaced,
        stage: r.sync_type === "hybrid" ? "ready" : r.locked ? "moved" : "half" } : null };
    }),
    open: (id) => as(async (c) => {
      await c.query("BEGIN");
      await c.query("SET LOCAL session_replication_role = replica");   // as the copy: nothing queued back to the cloud
      await c.query("UPDATE public.business SET sync_type = 'hybrid' WHERE id = $1", [id]);
      await c.query("COMMIT");
    }),
  };
}

/** This PC's secret (SHOP PC SECRET RULE): nobody without its key file and its database can make it. */
export const pcSecret = (key: string, built: string) => createHmac("sha256", key).update(`shop-pc:${built}`).digest("base64url");
/** Its id, as the cloud makes it from the secret (sql/rpc/fn_shop_pc_id.sql). */
export const pcId = (secret: string) =>
  createHash("sha256").update(secret).digest("hex").slice(0, 32).replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, "$1-$2-$3-$4-$5");

/** A pairing step refused, with the code the setup page has words for. */
export class PairingError extends Error {
  status: number;
  code: string;
  retryAfter: string | null;
  constructor(status: number, code: string, retryAfter: string | null = null) { super(code); this.status = status; this.code = code; this.retryAfter = retryAfter; }
}

const RENEW_BEFORE_S = 12 * 3600;   // logins last 24 hours; renewed once fewer than 12 are left, so a day offline loses nothing

export async function createPairing(opts: { own: OwnDatabase; key: string; cloudUrl: string; cloudKey: string; fetch?: typeof fetch;
  /** the time in seconds; the program gives the one corrected by the cloud (clock.ts: loginNow), never the PC's clock alone */
  now?: () => number }) {
  const doFetch = opts.fetch ?? fetch;
  const now = opts.now ?? (() => Math.floor(Date.now() / 1000));
  const base = opts.cloudUrl.replace(/\/+$/, "");
  let secret = "", state: PairingState, logins: { server: string; sync: string } | null = null;
  let answered = false;   // the cloud said where this PC stands, since the start
  // a request whose answer never came (or the cloud knows this PC already): it may have been saved, so the cloud is asked again
  // until it names this PC. Example: the Wi-Fi dropped for two seconds as Sara asked; Riva approved the PC, and it showed the
  // login form until someone restarted it
  let unsure = false;

  /** Where the PC stands by its own database alone. */
  async function look() {
    const { built, copy } = await opts.own.read();
    secret = pcSecret(opts.key, built);
    const id = pcId(secret);
    logins = null; answered = false;
    state = { id_local_server: id, slug: copy?.slug ?? null, asked_by: null, asked_at: null, paired: !!copy, answer: null,
      id_business: copy?.id_business ?? null, type: copy?.type ?? null,
      sync_type: copy?.stage === "ready" ? "hybrid" : copy?.stage === "moved" ? "cloud" : null, switch_requested_to: null, expires_at: null,
      local_ready: copy?.stage === "ready", moved: copy?.stage === "moved",
      // a copy another PC made (this one's key is gone, or the disk came from another computer): the cloud will never take its
      // changes, so it is switched off, and its staff still read what was not sent
      replaced: !!copy && (copy.replaced || copy.pc !== id), closed: false };
  }
  await look();

  async function post(path: string, body: unknown, token?: string): Promise<{ status: number; body: Record<string, unknown> }> {
    let r: Response, text: string;
    try {
      r = await doFetch(base + path, { method: "POST", signal: AbortSignal.timeout(10_000),
        headers: { "content-type": "application/json", apikey: opts.cloudKey, ...(token ? { authorization: `Bearer ${token}` } : {}) },
        body: JSON.stringify(body) });
      text = await r.text();   // cut off halfway is no answer either
    } catch { throw new PairingError(502, "CLOUD_UNREACHABLE"); }
    let parsed: Record<string, unknown> = {};
    try { parsed = text ? JSON.parse(text) : {}; } catch { /* a proxy's page */ }
    if (r.status >= 500 && !parsed.code) throw new PairingError(502, "CLOUD_UNREACHABLE");
    return { status: r.status, body: parsed };
  }
  /** The code inside a database refusal (ERROR LAYERS RULE: fn_raise puts it in `details`). */
  const dbCode = (b: Record<string, unknown>) => {
    try { return (JSON.parse(String(b.details)) as { code?: string }).code ?? null; } catch { return null; }
  };

  /** Asks, as that person, that this PC becomes the business's server. */
  async function request(token: string, slug: string, username: string) {
    unsure = true;
    const asked = await post("/rest/v1/rpc/request_local_server", { p_secret: secret }, token);
    if (asked.status !== 200) {
      const code = dbCode(asked.body)
        ?? (asked.status === 401 || asked.body.code === "PGRST301" || asked.body.code === "PGRST303" ? "LOGIN_AGAIN"
          : asked.body.code === "57014" ? "TIMEOUT" : "UNKNOWN");
      throw new PairingError(asked.status === 401 ? 401 : 400, code);
    }
    unsure = false;
    Object.assign(state, { slug, asked_by: username.trim().toLowerCase(), asked_at: new Date(now() * 1000).toISOString(), answer: "SERVER_NOT_APPROVED" });
  }

  function stage(): Stage {
    if (state.replaced) return "replaced";
    if (state.closed) return "closed";
    if (state.local_ready) return "ready";
    if (!state.slug) return "unpaired";
    if (!state.paired) return state.answer === "SERVER_NOT_ACTIVE" ? "request_gone" : "waiting";
    // moved back to the cloud: a printing PC for the cloud, even once the owner asks to switch here again, since its old copy
    // must be emptied first (Start again on this PC); until then the restaurant keeps its printing
    if (state.moved) return "approved";
    // approved: it copies the business once the owner switches to the shop PC, or at once for a business already in hybrid
    return state.switch_requested_to === "hybrid" || state.sync_type === "hybrid" ? "preparing" : "approved";
  }

  return {
    stage,
    state: () => state as Readonly<PairingState>,
    /** This PC's login to the cloud; null until the cloud gave one since the start. */
    login: (kind: "server" | "sync") => logins?.[kind] ?? null,
    /** The business this PC serves, once the cloud said so. */
    identity: () => (state.paired && state.slug && state.type && state.id_business !== null
      ? { slug: state.slug, type: state.type, id_business: state.id_business } : null),

    /** Step 2: a staff member's login, checked by the cloud, asks for this PC. Refused once the PC is paired (a PC switched
     *  off is reset from /setup via startAgain or signOut so its database starts empty, LOCAL START RULE). */
    async ask(slug: string, username: string, password: string) {
      if (!answered || unsure) await this.renew();   // just started, or an answer lost: the cloud may know this PC already
      if (state.paired) throw new PairingError(409, state.replaced ? "SERVER_REPLACED" : "ALREADY_PAIRED");
      const login = await post("/functions/v1/staff-login", { slug, username, password });
      if (login.status !== 200 || typeof login.body.token !== "string") {
        const loginCode = String(login.body.code ?? (login.status === 401 ? "WRONG_LOGIN" : login.status === 429 ? "LOGIN_BLOCKED" : "LOGIN_UNAVAILABLE"));
        throw new PairingError(login.status === 401 ? 401 : login.status === 429 ? 429 : 400, loginCode,
          typeof login.body.retry_after === "string" ? login.body.retry_after : null);
      }
      await request(login.body.token, slug.trim().toLowerCase(), username);
    },

    /** Asks the signing function, with this PC's secret, which business it serves: "waiting" until the owner approves, then fresh
     *  logins each day and the business's mode with them. Returns whether anything changed. */
    async renew(force = false): Promise<boolean> {
      if (state.replaced || state.closed) return false;
      if (!state.slug && answered && !unsure) return false;   // nobody asked from this PC yet
      if (logins && !force && state.expires_at !== null && state.expires_at - now() > RENEW_BEFORE_S) return false;
      const r = await post("/functions/v1/staff-login", { kind: "server", secret });
      const before = JSON.stringify(state);
      if (r.status === 200 && typeof r.body.server_token === "string" && typeof r.body.sync_token === "string") {
        logins = { server: r.body.server_token, sync: r.body.sync_token };
        Object.assign(state, { paired: true, answer: null, id_business: Number(r.body.id_business), slug: String(r.body.slug), type: String(r.body.type),
          sync_type: r.body.sync_type as PairingState["sync_type"], switch_requested_to: (r.body.switch_requested_to ?? null) as PairingState["switch_requested_to"],
          expires_at: Number(r.body.expires_at) });
      } else if (r.body.code === "SERVER_NOT_APPROVED") {
        Object.assign(state, { answer: "SERVER_NOT_APPROVED", slug: String(r.body.slug), asked_by: r.body.asked_by ?? null, asked_at: r.body.asked_at ?? null });
      } else if (r.body.code === "SERVER_NOT_ACTIVE") {
        // once paired, a newer PC was approved: this one stops for good; never paired: the owner said no, or someone
        // asked from another PC after this one, so the setup page offers to ask again
        if (state.paired) state.replaced = true; else if (state.slug) state.answer = "SERVER_NOT_ACTIVE";
      } else if (r.body.code === "BUSINESS_CLOSED") {
        state.closed = true;
      } else {
        throw new PairingError(502, String(r.body.code ?? "CLOUD_UNREACHABLE"));
      }
      answered = true;
      return JSON.stringify(state) !== before;
    },

    /** Asked again from the setup page after the owner said no: forgets the old request. */
    startOver() {
      if (state.paired) throw new PairingError(409, state.replaced ? "SERVER_REPLACED" : "ALREADY_PAIRED");
      unsure = false;
      Object.assign(state, { slug: null, asked_by: null, asked_at: null, answer: null });
    },

    /** TRYING HYBRID AGAIN (sql/RULES.md): the owner's own login, checked by the cloud, empties this PC (`empty`: its
     *  database built again, empty), which makes it a new PC (a new secret, no cloud logins), which asks at once, as the
     *  owner, to become the business's server again; the owner approves it and switches, and the business is copied
     *  fresh. Only the owner: it erases what this PC holds (OWNER_ONLY for anyone else); a wrong password erases nothing. */
    async startAgain(username: string, password: string, empty: () => Promise<void>) {
      const slug = state.slug;
      if (!slug || !state.paired) throw new PairingError(409, "INVALID_VALUE");
      const login = await post("/functions/v1/staff-login", { slug, username, password });
      if (login.status !== 200 || typeof login.body.token !== "string") {
        const loginCode = String(login.body.code ?? (login.status === 401 ? "WRONG_LOGIN" : login.status === 429 ? "LOGIN_BLOCKED" : "LOGIN_UNAVAILABLE"));
        throw new PairingError(login.status === 401 ? 401 : login.status === 429 ? 429 : 400, loginCode,
          typeof login.body.retry_after === "string" ? login.body.retry_after : null);
      }
      if (login.body.is_admin !== true) throw new PairingError(403, "OWNER_ONLY");
      await empty();
      await look();
      // emptied already: a refusal here leaves an empty, unpaired PC whose setup page asks again
      await request(login.body.token, slug, username);
    },

    /** Signing this PC out of its business: empties this PC (`empty`: its database built again, empty), which makes it a new
     *  unpaired PC (a new secret, no cloud logins) that asks for nothing until someone pairs it again. Only the owner's own
     *  login: a wrong password or a staff member's login erases nothing (OWNER_ONLY). For a hybrid PC at work (`local_ready`),
     *  `verifyLocal` checks the password against this PC's own database so signing out works offline too. When the business is
     *  already closed (`stage() === "closed"`), every login is refused by the database (BUSINESS_CLOSED), so at this PC itself
     *  (`allowWithoutLogin`) signing out is allowed without a password. */
    async signOut(opts: { username?: string; password?: string;
      verifyLocal?: (slug: string, username: string, password: string) => Promise<{ ok: boolean; is_admin?: boolean; code?: string; retry_after?: string | null }>;
      allowWithoutLogin?: boolean }, empty: () => Promise<void>) {
      const cur = stage();
      if (cur === "unpaired" || cur === "waiting" || cur === "request_gone") throw new PairingError(409, "INVALID_VALUE");
      if (cur === "closed") {
        if (!opts.allowWithoutLogin) throw new PairingError(403, "OWNER_ONLY");
      } else {
        const slug = state.slug;
        if (!slug) throw new PairingError(409, "INVALID_VALUE");
        if (!opts.username?.trim() || !opts.password) throw new PairingError(400, "INVALID_VALUE");
        if (state.local_ready && opts.verifyLocal) {
          const r = await opts.verifyLocal(slug, opts.username, opts.password);
          if (!r.ok) throw new PairingError(401, String(r.code ?? "WRONG_LOGIN"), typeof r.retry_after === "string" ? r.retry_after : null);
          if (r.is_admin !== true) throw new PairingError(403, "OWNER_ONLY");
        } else {
          const login = await post("/functions/v1/staff-login", { slug, username: opts.username, password: opts.password });
          if (login.status !== 200 || typeof login.body.token !== "string") {
            const loginCode = String(login.body.code ?? (login.status === 401 ? "WRONG_LOGIN" : login.status === 429 ? "LOGIN_BLOCKED" : "LOGIN_UNAVAILABLE"));
            throw new PairingError(login.status === 401 ? 401 : login.status === 429 ? 429 : 400, loginCode,
              typeof login.body.retry_after === "string" ? login.body.retry_after : null);
          }
          if (login.body.is_admin !== true) throw new PairingError(403, "OWNER_ONLY");
        }
      }
      await empty();
      await look();
      unsure = false;
      answered = true;
    },

    /** The business was copied here (download.ts) and the cloud knows: the PC now takes logins and orders. Its mode is 'hybrid' from
     *  this moment. Why not at the next look at the cloud: until then, up to half an hour, emergency mode stayed off. Example: Riva
     *  switches at 17:00 and the internet drops at 17:10; no tablet could have found her PC. */
    async markReady() {
      await opts.own.open(state.id_business!);
      Object.assign(state, { local_ready: true, sync_type: "hybrid", switch_requested_to: null });
    },
    /** The business moved back to the cloud (SYNC BARRIER; the database holds it: sync_barrier_end): this PC carries on for it in
     *  cloud mode, and a later switch never goes on from its old copy: the cloud has taken new orders since. */
    markMoved() { Object.assign(state, { local_ready: false, moved: true, sync_type: "cloud", switch_requested_to: null }); },
    /** The cloud refused this PC (SERVER_REPLACED from any call): it stops for good (the database holds it: mark_server_replaced). */
    markReplaced() { state.replaced = true; },
  };
}

export type Pairing = Awaited<ReturnType<typeof createPairing>>;
