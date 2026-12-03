// shop-pc/server/src/pairing.ts — making this PC the business's server (CLAUDE.md section 2, Installation and pairing;
// sql/RULES.md SERVER APPROVAL RULE, ONE ACTIVE SERVER RULE, TOKEN SIGNING RULE b):
//   1. the PC has its own random id, made once and kept in its data folder; it is the PC's credential with the cloud;
//   2. any active staff member (or the owner) logs in on the PC's setup page: the PC checks that login with the cloud's
//      signing function and, as that person, asks to become the server (request_local_server). The PC only waits;
//   3. only the owner approves it, from anywhere (Settings → Shop PC); from then on the signing function gives this PC its
//      device token (reads and answers on the cloud) and its sync token (sends its changes), for one day each, and the PC
//      asks again before they run out. A PC switched off (a newer one approved) gets nothing more: it stops for good.
// What the person typed is never stored: only the business's link name and who asked.
import { randomUUID } from "node:crypto";
import { mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";

/** Where the PC is in pairing, as the setup page shows it. */
export type Stage = "unpaired" | "waiting" | "request_gone" | "approved" | "preparing" | "ready" | "replaced" | "closed";

/** What the PC keeps about its pairing (data folder, pairing.json). */
export type PairingFile = {
  id_local_server: string;
  slug: string | null;
  asked_by: string | null;
  asked_at: string | null;
  paired: boolean;                          // the cloud gave it tokens at least once
  answer: string | null;                    // the cloud's last answer while not paired (SERVER_NOT_APPROVED, SERVER_NOT_ACTIVE)
  id_business: number | null;
  type: string | null;
  sync_type: "cloud" | "hybrid" | null;
  switch_requested_to: "cloud" | "hybrid" | null;
  expires_at: number | null;                // the tokens' end (seconds)
  local_ready: boolean;                     // the business was copied here (LOCAL START RULE): the PC takes logins
  moved: boolean;                           // the business went back to the cloud: this PC prints for it, and its own copy is old (SYNC BARRIER)
  replaced: boolean;                        // switched off for good (ONE ACTIVE SERVER RULE)
  closed: boolean;                          // the business was closed (CLOSED BUSINESS RULE)
};

/** A pairing step refused, with the code the setup page has words for. */
export class PairingError extends Error {
  status: number;
  code: string;
  retryAfter: string | null;
  constructor(status: number, code: string, retryAfter: string | null = null) { super(code); this.status = status; this.code = code; this.retryAfter = retryAfter; }
}

const RENEW_BEFORE_S = 12 * 3600;   // tokens last 24 hours; renewed once fewer than 12 are left, so a day offline loses nothing

export function createPairing(opts: { dataDir: string; cloudUrl: string; cloudKey: string; fetch?: typeof fetch; now?: () => number }) {
  const doFetch = opts.fetch ?? fetch;
  const now = opts.now ?? (() => Math.floor(Date.now() / 1000));
  const base = opts.cloudUrl.replace(/\/+$/, "");
  const file = join(opts.dataDir, "pairing.json");
  mkdirSync(opts.dataDir, { recursive: true, mode: 0o700 });

  const fresh = (): PairingFile => ({ id_local_server: randomUUID(), slug: null, asked_by: null, asked_at: null, paired: false, answer: null,
    id_business: null, type: null, sync_type: null, switch_requested_to: null, expires_at: null, local_ready: false, moved: false, replaced: false, closed: false });
  let state: PairingFile;
  try { state = { ...fresh(), ...JSON.parse(readFileSync(file, "utf8")) as PairingFile }; } catch { state = fresh(); }
  // written whole to a new file, then renamed: a crash mid-write never leaves a half file (the PC's id would be lost)
  const save = () => {
    writeFileSync(`${file}.new`, JSON.stringify(state, null, 2), { mode: 0o600 });
    renameSync(`${file}.new`, file);
  };
  save();
  const writeToken = (name: string, token: string) => {
    writeFileSync(join(opts.dataDir, `${name}.new`), token, { mode: 0o600 });
    renameSync(join(opts.dataDir, `${name}.new`), join(opts.dataDir, name));
  };

  async function post(path: string, body: unknown, token?: string): Promise<{ status: number; body: Record<string, unknown> }> {
    let r: Response;
    try {
      r = await doFetch(base + path, { method: "POST", signal: AbortSignal.timeout(10_000),
        headers: { "content-type": "application/json", apikey: opts.cloudKey, ...(token ? { authorization: `Bearer ${token}` } : {}) },
        body: JSON.stringify(body) });
    } catch { throw new PairingError(502, "CLOUD_UNREACHABLE"); }
    const text = await r.text();
    let parsed: Record<string, unknown> = {};
    try { parsed = text ? JSON.parse(text) : {}; } catch { /* a proxy's page */ }
    if (r.status >= 500 && !parsed.code) throw new PairingError(502, "CLOUD_UNREACHABLE");
    return { status: r.status, body: parsed };
  }
  /** The code inside a database refusal (ERROR LAYERS RULE: fn_raise puts it in `details`). */
  const dbCode = (b: Record<string, unknown>) => {
    try { return (JSON.parse(String(b.details)) as { code?: string }).code ?? null; } catch { return null; }
  };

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
    state: () => state as Readonly<PairingFile>,
    /** The business this PC serves, once the cloud said so. */
    identity: () => (state.paired && state.slug && state.type && state.id_business !== null
      ? { slug: state.slug, type: state.type, id_business: state.id_business } : null),

    /** Step 2: a staff member's login, checked by the cloud, asks for this PC. Refused once the PC is paired (a PC switched
     *  off is reinstalled first: its database must start empty, LOCAL START RULE). */
    async ask(slug: string, username: string, password: string) {
      if (state.paired) throw new PairingError(409, state.replaced ? "SERVER_REPLACED" : "ALREADY_PAIRED");
      const login = await post("/functions/v1/staff-login", { slug, username, password });
      if (login.status !== 200 || typeof login.body.token !== "string") {
        throw new PairingError(login.status === 401 ? 401 : 400, String(login.body.code ?? "WRONG_LOGIN"),
          typeof login.body.retry_after === "string" ? login.body.retry_after : null);
      }
      const asked = await post("/rest/v1/rpc/request_local_server", { p_id_local_server: state.id_local_server }, login.body.token);
      if (asked.status !== 200) throw new PairingError(asked.status === 401 ? 401 : 400, dbCode(asked.body) ?? "UNKNOWN");
      Object.assign(state, { slug: slug.trim().toLowerCase(), asked_by: username.trim().toLowerCase(), asked_at: new Date(now() * 1000).toISOString(),
        answer: "SERVER_NOT_APPROVED" });
      save();
    },

    /** Asks the signing function for this PC's tokens: "waiting" until the owner approves, then fresh tokens each day, and
     *  the business's mode with them. Returns whether anything changed. */
    async renew(force = false): Promise<boolean> {
      if (!state.slug || state.replaced || state.closed) return false;
      if (state.paired && !force && state.expires_at !== null && state.expires_at - now() > RENEW_BEFORE_S) return false;
      const r = await post("/functions/v1/staff-login", { kind: "server", slug: state.slug, id_local_server: state.id_local_server });
      const before = JSON.stringify(state);
      if (r.status === 200 && typeof r.body.server_token === "string" && typeof r.body.sync_token === "string") {
        writeToken("cloud-token", r.body.server_token);
        writeToken("sync-token", r.body.sync_token);
        Object.assign(state, { paired: true, answer: null, id_business: Number(r.body.id_business), type: String(r.body.type),
          sync_type: r.body.sync_type as PairingFile["sync_type"], switch_requested_to: (r.body.switch_requested_to ?? null) as PairingFile["switch_requested_to"],
          expires_at: Number(r.body.expires_at) });
      } else if (r.body.code === "SERVER_NOT_APPROVED") {
        state.answer = "SERVER_NOT_APPROVED";
      } else if (r.body.code === "SERVER_NOT_ACTIVE") {
        // once paired, a newer PC was approved: this one stops for good; never paired: the owner said no, or someone
        // asked from another PC after this one, so the setup page offers to ask again
        if (state.paired) state.replaced = true; else state.answer = "SERVER_NOT_ACTIVE";
      } else if (r.body.code === "BUSINESS_CLOSED") {
        state.closed = true;
      } else {
        throw new PairingError(502, String(r.body.code ?? "CLOUD_UNREACHABLE"));
      }
      const changed = JSON.stringify(state) !== before;
      if (changed) save();
      return changed;
    },

    /** Asked again from the setup page after the owner said no: forgets the old request, keeps the PC's id. */
    startOver() {
      if (state.paired) throw new PairingError(409, state.replaced ? "SERVER_REPLACED" : "ALREADY_PAIRED");
      Object.assign(state, { slug: null, asked_by: null, asked_at: null, answer: null });
      save();
    },

    /** TRYING HYBRID AGAIN (sql/RULES.md): the owner's own login, checked by the cloud, empties this PC (`empty`: its
     *  database dropped and built again) and makes it a new PC (a new id, no cloud logins), which asks at once, as the
     *  owner, to become the business's server again; the owner approves it and switches, and the business is copied
     *  fresh. Only the owner: it erases what this PC holds (OWNER_ONLY for anyone else); a wrong password erases nothing. */
    async startAgain(username: string, password: string, empty: () => Promise<void>) {
      const slug = state.slug;
      if (!slug || !state.paired) throw new PairingError(409, "INVALID_VALUE");
      const login = await post("/functions/v1/staff-login", { slug, username, password });
      if (login.status !== 200 || typeof login.body.token !== "string") {
        throw new PairingError(login.status === 401 ? 401 : 400, String(login.body.code ?? "WRONG_LOGIN"),
          typeof login.body.retry_after === "string" ? login.body.retry_after : null);
      }
      if (login.body.is_admin !== true) throw new PairingError(403, "OWNER_ONLY");
      await empty();
      for (const f of ["cloud-token", "sync-token"]) rmSync(join(opts.dataDir, f), { force: true });
      state = fresh();
      save();
      const asked = await post("/rest/v1/rpc/request_local_server", { p_id_local_server: state.id_local_server }, login.body.token);
      // emptied already: a refusal here leaves an empty, unpaired PC whose setup page asks again
      if (asked.status !== 200) throw new PairingError(asked.status === 401 ? 401 : 400, dbCode(asked.body) ?? "UNKNOWN");
      Object.assign(state, { slug, asked_by: username.trim().toLowerCase(), asked_at: new Date(now() * 1000).toISOString(), answer: "SERVER_NOT_APPROVED" });
      save();
    },

    /** The business was copied here (download.ts): the PC now takes logins and orders. */
    markReady() { state.local_ready = true; save(); },
    /** The business moved back to the cloud (SYNC BARRIER): this PC carries on for it in cloud mode. Saved, so a restart does
     *  not open the old copy, and a later switch never goes on from it: the cloud has taken new orders since. */
    markMoved() { Object.assign(state, { local_ready: false, moved: true, sync_type: "cloud", switch_requested_to: null }); save(); },
    /** The cloud refused this PC (SERVER_REPLACED from any call): it stops for good. */
    markReplaced() { if (!state.replaced) { state.replaced = true; save(); } },
  };
}

export type Pairing = ReturnType<typeof createPairing>;
