// shared/services/supabase/auth.ts — the staff app's login on the cloud (Supabase), two ways:
//   the owner: their email and a 6-digit code sent to it (email OTP, no password: EMAIL CODE LOGIN RULE); the database
//   adds their business and staff row to the login (custom_access_token_hook);
//   staff and the owner's POS login: link name, username and password, checked by the signing function
//   (cloud/functions/staff-login), which answers with a 12-hour login kept on this device (STAFF TOKEN RULE).
// The session is built from the login's own claims and the rows the database lets that login read, never from the app.
import type { SupabaseClient, Session } from "@supabase/supabase-js";
import type { AuthService, StaffSession } from "../auth.ts";
import { DbError, heardNoAnswer, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";
import type { StaffToken } from "./staff-token.ts";
import { keepEmailLanguage, sendEmailCode, verifyEmailCode } from "./email-code.ts";
import { deviceLogin, leaveDevice } from "./device-login.ts";
import { checkSignIn } from "../sign-in.ts";
import { deviceName } from "../device-name.ts";

/** The claims inside a login (a JWT's middle part). */
export function claimsOf(jwt: string | null | undefined): Record<string, unknown> | null {
  if (!jwt) return null;
  try {
    const part = jwt.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(part), (ch) => ch.charCodeAt(0)))) as Record<string, unknown>;
  } catch { return null; }
}

export function supabaseAuth(authClient: SupabaseClient, dataClient: SupabaseClient, staffToken: StaffToken,
                             functionsUrl: string, publishableKey: string): AuthService {
  const listeners = new Set<(s: StaffSession | null) => void>();
  const tell = (s: StaffSession | null) => listeners.forEach((l) => l(s));

  // the business of a login, read through RLS (business_staff_read): only this login's own business. A login the server refuses,
  // or that may no longer read its business, is LOGIN_AGAIN; anything else it could not read says nothing about the person
  const load = async (jwt: string | null | undefined, isOwner: boolean): Promise<StaffSession | null> => {
    const c = claimsOf(jwt);
    const idBusiness = Number(c?.id_business), idStaff = Number(c?.id_staff);
    if (!c || !idBusiness || !idStaff) return null;
    const { data, error, status } = await withTimeout(Promise.resolve(
      dataClient.from("business").select("name, organization_slug, sync_type, timezone, business_type(name)").eq("id", idBusiness).maybeSingle()));
    if (error && status !== 401) throw toDbError(error);
    if (!data) throw new DbError("LOGIN_AGAIN", error?.message);
    const type = (data.business_type as unknown as { name: string } | null)?.name ?? "";
    // the login's own row, for the user card and their look (staff_read: a login reads its own business's staff)
    const me = await withTimeout(Promise.resolve(
      dataClient.from("staff").select("username, color_mode, language").eq("id_business", idBusiness).eq("id", idStaff).maybeSingle()));
    if (me.error) throw me.status === 401 ? new DbError("LOGIN_AGAIN", me.error.message) : toDbError(me.error);
    const mode = me.data?.color_mode === "light" || me.data?.color_mode === "dark" ? me.data.color_mode : "system";
    const language = ["en", "ar", "syr", "ku"].includes(me.data?.language) ? me.data!.language as StaffSession["language"] : null;
    return { idBusiness, idStaff, isOwner, username: (me.data?.username as string | null | undefined) ?? null, colorMode: mode, language,
      business: { name: data.name, slug: data.organization_slug, type, syncType: data.sync_type === "hybrid" ? "hybrid" : "cloud",
        timeZone: data.timezone } };
  };
  // the hook gives claims to the owner only; their code emails follow the language saved on their staff row
  const ownerSession = async (session: Session | null) => {
    const s = await load(session?.access_token, true);
    if (s) await keepEmailLanguage(authClient, session, s.language);
    return s;
  };

  // a staff login ends by itself after its 12 hours: the device goes back to the login page then, not on its next tap
  let expiry: ReturnType<typeof setTimeout> | undefined;
  const watchExpiry = () => {
    clearTimeout(expiry);
    const t = staffToken.get();
    if (t) expiry = setTimeout(() => { staffToken.clear(); tell(null); }, Math.max(0, t.expiresAt * 1000 - Date.now()));
  };

  return {
    async current() {
      const t = staffToken.get();
      if (t) {
        watchExpiry();
        try { return await load(t.token, t.isOwner); }
        catch (e) {
          if (e instanceof DbError && (e.code === "LOGIN_AGAIN" || e.code === "STAFF_INACTIVE")) {
            clearTimeout(expiry); staffToken.clear();
          }
          throw e;
        }
      }
      try { return await ownerSession(await deviceLogin(authClient)); }
      catch (e) {
        if (e instanceof DbError && (e.code === "LOGIN_AGAIN" || e.code === "STAFF_INACTIVE")) {
          await leaveDevice(authClient);
        }
        throw e;
      }
    },

    async sendOwnerCode(email, language) {
      // the email's own button logs in on the device where it is opened: it comes back to this login page
      await sendEmailCode(authClient, email, typeof window === "undefined" ? undefined : `${window.location.origin}/login/`, language);
    },

    async verifyOwnerCode(email, code) {
      const session = await verifyEmailCode(authClient, email, code);
      // Clear any previous staff token ONLY after OTP verification succeeds so a typo or network failure never logs out an
      // active session, and BEFORE ownerSession() so dataClient uses the new owner token.
      clearTimeout(expiry);
      staffToken.clear();
      // null: signed in, but no business yet (a new owner, or a customer's account): the page asks for the business
      const s = await ownerSession(session);
      if (s) tell(s);
      return s;
    },

    async pendingOwner() {
      if (staffToken.get()) return null;
      const login = await deviceLogin(authClient);
      const c = claimsOf(login?.access_token);
      return login && c && !c.id_business ? { email: String(c.email ?? login.user.email ?? "") } : null;
    },

    async registerBusiness(b) {
      const { error } = await withTimeout(Promise.resolve(dataClient.rpc("register_business", {
        p_name: b.name.trim(), p_organization_slug: b.slug.trim().toLowerCase(), p_timezone: b.timezone,
        p_base_code: b.currency.code, p_base_symbol: b.currency.symbol })));
      if (error) throw toDbError(error);
      // a fresh login, now with the business in it (custom_access_token_hook)
      const { data, error: refreshError } = await withTimeout(authClient.auth.refreshSession());
      if (refreshError) throw toDbError(refreshError);
      const s = await ownerSession(data.session);
      if (!s) throw new DbError("LOGIN_UNAVAILABLE");   // the access token hook is not switched on in this project
      tell(s);
      return s;
    },

    async signInStaff(slug, username, password) {
      let res: Response;
      try {
        res = await withTimeout(fetch(`${functionsUrl}/staff-login`, {
          method: "POST", headers: { "Content-Type": "application/json", apikey: publishableKey },
          // device: this tablet's own name, so a shop PC knows it at any address (device-name.ts)
          body: JSON.stringify({ slug, username, password, device: deviceName() ?? undefined }),
        }));
      } catch (e) {
        if (!(e instanceof DbError)) heardNoAnswer();
        throw e instanceof DbError ? e : new DbError("OFFLINE");
      }
      const body = await res.json().catch(() => ({})) as { token?: string; expires_at?: number; is_admin?: boolean; code?: string; retry_after?: string | null };
      if (!res.ok || !body.token || !body.expires_at) {
        const err = new DbError(body.code ?? (res.status === 401 ? "WRONG_LOGIN" : res.status === 429 ? "LOGIN_BLOCKED" : "LOGIN_UNAVAILABLE"));
        if (body.retry_after) err.retryAt = new Date(body.retry_after);
        throw err;
      }
      await leaveDevice(authClient);   // one login per device: the owner's other devices stay logged in
      // its 12 hours are counted on this device's own clock. Why: the shop PC woke up in 2020, so the login it gave had "ended" 6
      // years ago for every tablet, and nobody could log in
      const c = claimsOf(body.token), lasts = Number(c?.exp) - Number(c?.iat);
      staffToken.set({ token: body.token, expiresAt: lasts > 0 ? Math.floor(Date.now() / 1000) + lasts : body.expires_at, isOwner: !!body.is_admin });
      let s: StaffSession | null;
      try {
        s = await load(body.token, !!body.is_admin);
      } catch (e) {
        clearTimeout(expiry); staffToken.clear();
        throw e;
      }
      if (!s) { clearTimeout(expiry); staffToken.clear(); throw new DbError("LOGIN_UNAVAILABLE"); }
      watchExpiry();
      tell(s);
      return s;
    },

    async saveColorMode(mode) {
      // p_theme_id: not saved since 0196, kept for older apps
      const { error } = await withTimeout(Promise.resolve(dataClient.rpc("set_my_theme", { p_theme_id: null, p_color_mode: mode })));
      if (error) throw toDbError(error);
    },

    async saveLanguage(language) {
      const { error } = await withTimeout(Promise.resolve(dataClient.rpc("set_my_language", { p_language: language })));
      if (error) throw toDbError(error);
      // the owner's email login (none under a username and password login: its next email sign-in copies it)
      await keepEmailLanguage(authClient, await deviceLogin(authClient), language);
    },

    async signOut() {
      clearTimeout(expiry);
      staffToken.clear();
      await leaveDevice(authClient);
      tell(null);
    },

    onChange(listener) {
      let told = 0;   // a session read before the last sign-in or log out is old news
      const say = (s: StaffSession | null) => { told++; listener(s); };
      listeners.add(say);
      const { data } = authClient.auth.onAuthStateChange((event, session) => {
        if (staffToken.get()) return;   // a staff login is told about by this service itself
        if (event === "SIGNED_OUT") say(null);
        // the login was renewed, or this tab was opened again: a read that fails on a weak signal changes nothing
        else if (event === "SIGNED_IN" || event === "TOKEN_REFRESHED") {
          const n = ++told;
          void checkSignIn(() => ownerSession(session)).then((r) => { if (n === told && !r.failed) say(r.session); });
        }
      });
      return () => { listeners.delete(say); data.subscription.unsubscribe(); };
    },
  };
}
