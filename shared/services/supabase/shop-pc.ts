// shared/services/supabase/shop-pc.ts — the Shop PC service: on the cloud the owner's pairing functions (owner only, the
// business from the login), on the shop PC its own setup calls (/setup/v1/, answered by the PC program itself, never by a
// database). Failures come back as DbError codes like every service (ERROR LAYERS RULE).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PcVersion, PhotoMoves, SetupStatus, ShopPcDb, ShopPcStatus, UnsentCard } from "../shop-pc.ts";
import { DbError, heardNoAnswer, withTimeout } from "../errors.ts";
import { caller } from "./rpc.ts";

type SetupAnswer = { stage: SetupStatus["stage"]; slug: string | null; asked_by: string | null; asked_at: string | null;
  progress: { tablesDone: number; tables: number; rows: number; total?: number | null } | null; problem: string | null;
  move?: SetupStatus["move"]; start_again?: { unsent: number | null } | null; sign_out?: { unsent: number | null; hybrid: boolean; needs_login: boolean; local_copy?: boolean } | null;
  emergency?: SetupStatus["emergency"]; photos?: PhotoAnswer | null;
  network?: SetupStatus["network"]; clock_wrong?: boolean; update?: SetupStatus["update"]; update_here?: boolean; update_problem?: string | null };
type PhotoAnswer = { fetched: number; to_fetch: number; sent: number; to_send: number };
const photoMoves = (p: PhotoAnswer | null | undefined): PhotoMoves | null => (p
  ? { fetched: Number(p.fetched), toFetch: Number(p.to_fetch), sent: Number(p.sent), toSend: Number(p.to_send) } : null);
const setup = (a: SetupAnswer): SetupStatus => ({ stage: a.stage, slug: a.slug, askedBy: a.asked_by, askedAt: a.asked_at ? new Date(a.asked_at) : null,
  progress: a.progress ? { tablesDone: a.progress.tablesDone, tables: a.progress.tables, rows: a.progress.rows, total: a.progress.total ?? null } : null, problem: a.problem,
  move: a.move ?? null, startAgain: a.start_again ?? null,
  signOut: a.sign_out ? { unsent: a.sign_out.unsent, hybrid: a.sign_out.hybrid, needsLogin: a.sign_out.needs_login, localCopy: a.sign_out.local_copy ?? true } : null,
  emergency: a.emergency ?? null, photos: photoMoves(a.photos),
  network: a.network ?? null, clockWrong: a.clock_wrong ?? false, update: a.update ?? null, updateHere: a.update_here ?? false, updateProblem: a.update_problem ?? null });

/** `shopPc`: the shop PC's address and the login's token when the app runs on the PC; none on the cloud. */
export function supabaseShopPc(client: SupabaseClient, base: string, onLoginGone: (code: string) => void,
  shopPc?: { base: string; token: () => Promise<string | null> }): ShopPcDb {
  const { call } = caller(client, onLoginGone);
  /** The PC's own version calls (/setup/v1/updates, /setup/v1/update-now), with the staff login. */
  async function versionCall<T>(path: string, post: boolean): Promise<T> {
    let r: Response;
    try {
      r = await withTimeout(fetch(`${shopPc!.base}/setup/v1/${path}`, { method: post ? "POST" : "GET",
        headers: { authorization: `Bearer ${await shopPc!.token() ?? ""}` } }));
    } catch (e) { if (!(e instanceof DbError)) heardNoAnswer(); throw e instanceof DbError ? e : new DbError("OFFLINE"); }
    if (r.status === 401) { onLoginGone("LOGIN_AGAIN"); throw new DbError("LOGIN_AGAIN"); }
    const answer = await r.json().catch(() => null) as (T & { code?: string }) | null;
    if (!r.ok) throw new DbError(answer?.code ?? "UNKNOWN");
    return answer as T;
  }
  /** One of the shop PC's own setup calls; its refusals carry {code} like the database's. `login` gives the person's
   *  login when the page was opened away from the PC itself (the status, Check now, Ask again and the network choice). A refused login signs
   *  the person out; a call that sent no login does not, so the setup page on this computer stays open before anyone
   *  has logged in. */
  async function pc(path: string, body?: object, ms = 15_000, login?: () => Promise<string | null>): Promise<SetupStatus> {
    let r: Response, token: string | null = null;
    try {
      // a login that cannot be renewed (no internet) is none here: this computer's own setup page needs none
      token = await login?.().catch(() => null) ?? null;
      // the setup calls exist only on the PC itself, so they go to the address the page was opened on (the installer opens
      // it at http://localhost:<port>/setup/, before the PC has any name of its own)
      const origin = typeof window !== "undefined" ? window.location.origin : base;
      const headers: Record<string, string> = {};
      if (body) headers["content-type"] = "application/json";
      if (token) headers.authorization = `Bearer ${token}`;
      r = await withTimeout(fetch(`${origin}/setup/v1/${path}`, { method: body ? "POST" : "GET",
        ...(Object.keys(headers).length ? { headers } : {}), ...(body ? { body: JSON.stringify(body) } : {}) }), ms);
    } catch (e) {
      if (!(e instanceof DbError)) heardNoAnswer();
      throw e instanceof DbError ? e : new DbError("OFFLINE");
    }
    const answer = await r.json().catch(() => ({})) as SetupAnswer & { code?: string; retry_after?: string | null };
    if (r.status === 401 && token) { onLoginGone("LOGIN_AGAIN"); throw new DbError("LOGIN_AGAIN"); }
    if (!r.ok) {
      const err = new DbError(answer.code ?? "UNKNOWN");
      if (answer.retry_after) err.retryAt = new Date(answer.retry_after);
      throw err;
    }
    return setup(answer);
  }
  return {
    async status() {
      // get_local_server_status exists only on the cloud; refuse locally on a shop PC without sending a 409 request
      if (shopPc) throw new DbError("CLOUD_ONLY");
      const s = await call<{ sync_type: "cloud" | "hybrid"; switch_requested_to: "cloud" | "hybrid" | null; has_server: boolean; approved_at: string | null;
        owner_pos_login: boolean; pending: { id: string; requested_by: string | null; requested_at: string } | null;
        copy?: { rows: number; to_copy: number } | null; move?: { sent: number; to_send: number } | null; pos_reset_at?: string | null; unsent?: number | null; last_synced_at?: string | null; pc_seen_at?: string | null;
        photos?: PhotoAnswer | null; sync_problem?: ShopPcStatus["syncProblem"] }>("get_local_server_status", {});
      const out: ShopPcStatus = { syncType: s.sync_type, switchRequestedTo: s.switch_requested_to, hasServer: s.has_server,
        approvedAt: s.approved_at ? new Date(s.approved_at) : null, ownerPosLogin: s.owner_pos_login,
        pending: s.pending ? { id: s.pending.id, requestedBy: s.pending.requested_by, requestedAt: new Date(s.pending.requested_at) } : null,
        copy: s.copy ? { rows: Number(s.copy.rows), toCopy: Number(s.copy.to_copy) } : null,
        move: s.move ? { sent: Number(s.move.sent), toSend: Number(s.move.to_send) } : null,
        posResetAt: s.pos_reset_at ? new Date(s.pos_reset_at) : null, unsent: s.unsent ?? null, photos: photoMoves(s.photos),
        lastSyncedAt: s.last_synced_at ? new Date(s.last_synced_at) : null, pcSeenAt: s.pc_seen_at ? new Date(s.pc_seen_at) : null,
        syncProblem: s.sync_problem ?? null };
      return out;
    },
    async pcVersion() {
      if (!shopPc) return null;
      return versionCall<PcVersion | null>("updates", false);
    },
    async updateNow() {
      if (!shopPc) throw new DbError("CLOUD_ONLY");
      await versionCall("update-now", true);
    },
    async approve(id) { await call("approve_local_server", { p_id_local_server: id }); },
    async reject() { await call("reject_local_server", {}); },
    async disconnect() { await call("disconnect_local_server", {}); },
    async switchToShopPc() { await call("request_mode_switch", { p_to: "hybrid" }); },
    async moveToCloud() { await call("request_mode_switch", { p_to: "cloud" }); },
    async cancelMove() {
      // the function's only INVALID_VALUE: no move back to the cloud is going on any more
      try { await call("cancel_move_to_cloud", {}); } catch (e) { throw e instanceof DbError && e.code === "INVALID_VALUE" ? new DbError("SWITCH_FINISHED") : e; }
    },
    async goBackToCloud() {
      // the function's only INVALID_VALUE: no switch to the shop PC is going on any more
      try { await call("go_back_to_cloud", {}); } catch (e) { throw e instanceof DbError && e.code === "INVALID_VALUE" ? new DbError("SWITCH_FINISHED") : e; }
    },
    async unsentChanges() {
      type E = { id: number; table_name: string; record_id: number | null; action: string; details: Record<string, unknown>; id_staff: number | null;
        username: string | null; is_owner: boolean; created_at: string; product: Record<string, string> | null; currency: { code: string } | null };
      const r = await call<{ total: number; cards: { id_reservation: number | null; place: number | null; order_type: string | null; opened_at: string | null;
        entries: E[] }[] }>("list_unsent_changes", {});
      const cards: UnsentCard[] = r.cards.map((c) => ({
        bill: c.id_reservation === null ? null : { id: Number(c.id_reservation), place: c.place, orderType: c.order_type, openedAt: c.opened_at ? new Date(c.opened_at) : null },
        entries: c.entries.map((e) => ({ id: Number(e.id), table: e.table_name, recordId: e.record_id, action: e.action, details: e.details ?? {},
          who: { id: e.id_staff, name: e.username, isOwner: e.is_owner }, at: new Date(e.created_at), product: e.product, currency: e.currency })) }));
      return { total: Number(r.total), cards };
    },
    setupStatus: () => pc("status", undefined, 15_000, shopPc?.token),
    ask: (slug, username, password) => pc("ask", { slug, username, password }),
    async updateThisPc() { await pc("update-now", {}); },
    // the same login as the status: they answer it (a stranger on the Wi-Fi must not read who asked, nor cancel the request)
    check: () => pc("check", {}, 15_000, shopPc?.token),
    startOver: () => pc("start-over", {}, 15_000, shopPc?.token),
    // the setup page is served only by the PC; at its own localhost the PC needs no login, from another device the staff
    // login of this PC (a stranger on the Wi-Fi must not point the tablets away)
    chooseNetwork: (card) => pc("network", { card }, 15_000, shopPc?.token),
    // the PC empties and rebuilds its database meanwhile: up to two minutes
    startAgain: (username, password, confirm) => pc("start-again", { username, password, confirm }, 120_000),
    signOutPc: (opts) => pc("sign-out", opts, 120_000),
  };
}
