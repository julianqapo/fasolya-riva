// shared/services/supabase/admin.ts — the admin app's services on the cloud (Supabase): the admin's email login (the
// 6-digit code, EMAIL CODE LOGIN RULE, then admin_sign_in) and every admin function (sql/rpc/admin_*.sql). Each function
// checks the admin itself (fn_admin_login: an admin_user row not switched off, an email-code login, and for a change a code
// from the last 10 minutes), so nothing here decides who may do what. Built from the project's address and public key, from
// the environment (DEVELOPMENT DATABASE RULE).
import { createClient } from "@supabase/supabase-js";
import type { AdminAuth, AdminDb, AdminServices, AdminSession } from "../admin.ts";
import { DbError } from "../errors.ts";
import { caller } from "./rpc.ts";
import { deviceLogin, leaveDevice } from "./device-login.ts";
import { sendEmailCode, verifyEmailCode } from "./email-code.ts";
import { supabasePush } from "./push.ts";

export function supabaseAdmin(url: string, publishableKey: string, pushKey?: string): AdminServices {
  // its own storage key, so an owner's login kept by the staff app on another address can never be read as an admin's
  const client = createClient(url, publishableKey, { auth: { persistSession: true, autoRefreshToken: true, storageKey: "fasolya-admin" } });
  const listeners = new Set<(s: AdminSession | null) => void>();
  const tell = (s: AdminSession | null) => { for (const l of listeners) l(s); };
  // an expired login: this device signs out, and the app shows the login
  const { call: callAs } = caller(client, () => { void auth.signOut(); });
  /** Every admin function. "Not an admin" (NO_PERMISSION or EMAIL_LOGIN_NEEDED, which only fn_admin_login raises) means this
   *  admin was switched off or deleted meanwhile: this device signs out at once, and the app shows the login. Why: the
   *  database refused them already, but the open app stayed on its pages, with an error under every new read. Example:
   *  support deletes Omar; Omar's laptop, open on Businesses, shows the login at its next read. */
  const call = async <R = Record<string, unknown>>(fn: string, args: Record<string, unknown>): Promise<R> => {
    try { return await callAs<R>(fn, args); }
    catch (e) {
      if (e instanceof DbError && (e.code === "NO_PERMISSION" || e.code === "EMAIL_LOGIN_NEEDED")) void auth.signOut();
      throw e;
    }
  };
  /** admin_sign_in: the admin row of this login (linked the first time). Not an admin: signed out again, never kept here. */
  const signIn = async (): Promise<AdminSession> => {
    try { return await callAs<AdminSession>("admin_sign_in", {}); }
    catch (e) {
      if (e instanceof DbError && (e.code === "NO_PERMISSION" || e.code === "EMAIL_LOGIN_NEEDED")) await leaveDevice(client);
      throw e;
    }
  };

  const auth: AdminAuth = {
    async current() {
      const s = await deviceLogin(client);
      if (!s) return null;
      try { return await signIn(); }
      catch (e) { if (e instanceof DbError && (e.code === "NO_PERMISSION" || e.code === "EMAIL_LOGIN_NEEDED")) return null; throw e; }
    },
    onChange(listener) {
      listeners.add(listener);
      // only signing out is heard from the library: signing in is told by verifyCode, after admin_sign_in said yes
      const { data } = client.auth.onAuthStateChange((event) => { if (event === "SIGNED_OUT") listener(null); });
      return () => { listeners.delete(listener); data.subscription.unsubscribe(); };
    },
    sendCode: (email, language) => sendEmailCode(client, email, undefined, language),
    async verifyCode(email, code) {
      await verifyEmailCode(client, email, code);
      const admin = await signIn();
      tell(admin);
      return admin;
    },
    async sendFreshCode(language) {
      const s = await deviceLogin(client);
      if (!s?.user.email) throw new DbError("LOGIN_AGAIN");
      await sendEmailCode(client, s.user.email, undefined, language);
    },
    async verifyFreshCode(code) {
      const s = await deviceLogin(client);
      if (!s?.user.email) throw new DbError("LOGIN_AGAIN");
      await verifyEmailCode(client, s.user.email, code, true);   // already signed in: the code is always checked
    },
    async signOut() { await leaveDevice(client); tell(null); },
  };

  type Raw = Record<string, unknown>;
  const db: AdminDb = {
    counts: () => call("admin_business_counts", {}),
    businesses: (q) => call("admin_list_businesses", { p_type: q.type, p_status: q.status, p_search: q.search, p_sort: q.sort,
      p_descending: q.descending, p_offset: q.offset }),
    business: (idBusiness) => call("admin_business_detail", { p_id_business: idBusiness }),
    addMonth: (requestKey, idBusiness, idPlan, reason) => call("admin_add_month", { p_request_key: requestKey, p_id_business: idBusiness,
      p_id_subscription_plan: idPlan, p_reason: reason }),
    reverseMonth: (idMonth, reason) => call("admin_reverse_month", { p_id_business_subscription: idMonth, p_reason: reason }),
    shopPcs: (q) => call("admin_list_shop_pcs", { p_show: q.show, p_search: q.search, p_sort: q.sort, p_descending: q.descending, p_offset: q.offset }),
    errors: (q) => call("admin_list_errors", { p_period: q.period, p_severity: q.severity, p_search: q.search, p_sort: q.sort,
      p_descending: q.descending, p_offset: q.offset }),
    errorRows: (q) => call("admin_error_rows", { p_error_code: q.code, p_id_business: q.idBusiness, p_period: q.period }),
    alerts: (q) => call("admin_list_alerts", { p_show: q.show, p_offset: q.offset }),
    async markSeen(ids) { if (ids.length) await call<Raw>("admin_mark_alerts_seen", { p_ids: ids }); },
    backups: () => call("admin_list_backups", {}),
    admins: () => call("admin_list_admins", {}),
    addAdmin: (email, reason) => call("admin_add_admin", { p_email: email, p_reason: reason }),
    disableAdmin: (idAdmin, reason) => call("admin_disable_admin", { p_id_admin_user: idAdmin, p_reason: reason }),
    deleteAdmin: (idAdmin, reason) => call("admin_delete_admin", { p_id_admin_user: idAdmin, p_reason: reason }),
    alertEmails: () => call("admin_list_alert_emails", {}),
    addAlertEmail: (email, reason) => call("admin_add_alert_email", { p_email: email, p_reason: reason }),
    removeAlertEmail: (idEmail, reason) => call("admin_remove_alert_email", { p_id_admin_alert_email: idEmail, p_reason: reason }),
    actions: (offset) => call("admin_list_actions", { p_offset: offset }),
  };
  return { auth, db, push: supabasePush(client, "admin", pushKey, () => { void auth.signOut(); }) };
}

