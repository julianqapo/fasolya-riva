// shared/services/supabase/auth.ts — the staff app's login on the cloud (Supabase), two ways:
//   the owner: their email and a 6-digit code sent to it (email OTP, no password: EMAIL CODE LOGIN RULE); the database
//   adds their business and staff row to the login (custom_access_token_hook);
//   staff and the owner's POS login: link name, username and password, checked by the signing function
//   (cloud/functions/staff-login), which answers with a 12-hour login kept on this device (STAFF TOKEN RULE).
// The session is built from the login's own claims and the rows the database lets that login read, never from the app.
import type { SupabaseClient, Session } from "@supabase/supabase-js";
import type { AuthService, StaffSession } from "../auth.ts";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";
import type { StaffToken } from "./staff-token.ts";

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

  // the business of a login, read through RLS (business_staff_read): only this login's own business
  const load = async (jwt: string | null | undefined, isOwner: boolean): Promise<StaffSession | null> => {
    const c = claimsOf(jwt);
    const idBusiness = Number(c?.id_business), idStaff = Number(c?.id_staff);
    if (!c || !idBusiness || !idStaff) return null;
    const { data, error } = await dataClient.from("business").select("name, organization_slug, business_type(name)").eq("id", idBusiness).single();
    if (error) throw toDbError(error);
    const type = (data.business_type as unknown as { name: string } | null)?.name ?? "";
    return { idBusiness, idStaff, isOwner, business: { name: data.name, slug: data.organization_slug, type } };
  };
  const ownerSession = (session: Session | null) => load(session?.access_token, true);   // the hook gives claims to the owner only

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
      if (t) { watchExpiry(); return load(t.token, t.isOwner); }
      const { data } = await authClient.auth.getSession();
      return ownerSession(data.session);
    },

    async sendOwnerCode(email) {
      // shouldCreateUser false: logging in never makes an account; sign-up is its own page
      const { error } = await withTimeout(authClient.auth.signInWithOtp({ email: email.trim().toLowerCase(), options: { shouldCreateUser: false } }));
      if (error) {
        const msg = error.message.toLowerCase();
        if (error.status === 429 || msg.includes("security purposes") || msg.includes("rate limit")) throw new DbError("CODE_TOO_SOON", error.message);
        if (msg.includes("signups not allowed") || msg.includes("not found")) throw new DbError("NOT_STAFF", error.message);
        if (msg.includes("invalid") && msg.includes("email")) throw new DbError("INVALID_VALUE", error.message);
        throw toDbError(error);
      }
    },

    async verifyOwnerCode(email, code) {
      const { data, error } = await withTimeout(authClient.auth.verifyOtp({ email: email.trim().toLowerCase(), token: code.trim(), type: "email" }));
      if (error) {
        if (error.status === 429) throw new DbError("LOGIN_BLOCKED", error.message);
        if (/expired|invalid|token/i.test(error.message)) throw new DbError("WRONG_CODE", error.message);
        throw toDbError(error);
      }
      staffToken.clear();   // one login per device
      const s = await ownerSession(data.session);
      if (!s) {
        // a customer's account, or an email that owns no business: it must not stay signed in on the staff app
        await authClient.auth.signOut();
        throw new DbError("NOT_STAFF");
      }
      return s;
    },

    async signInStaff(slug, username, password) {
      let res: Response;
      try {
        res = await withTimeout(fetch(`${functionsUrl}/staff-login`, {
          method: "POST", headers: { "Content-Type": "application/json", apikey: publishableKey },
          body: JSON.stringify({ slug, username, password }),
        }));
      } catch (e) {
        throw e instanceof DbError ? e : new DbError("OFFLINE");
      }
      const body = await res.json().catch(() => ({})) as { token?: string; expires_at?: number; is_admin?: boolean; code?: string; retry_after?: string | null };
      if (!res.ok || !body.token || !body.expires_at) {
        const err = new DbError(body.code ?? (res.status >= 500 ? "LOGIN_UNAVAILABLE" : "WRONG_LOGIN"));
        if (body.retry_after) err.retryAt = new Date(body.retry_after);
        throw err;
      }
      await authClient.auth.signOut();   // one login per device
      staffToken.set({ token: body.token, expiresAt: body.expires_at, isOwner: !!body.is_admin });
      watchExpiry();
      const s = await load(body.token, !!body.is_admin);
      if (!s) { staffToken.clear(); throw new DbError("LOGIN_UNAVAILABLE"); }
      tell(s);
      return s;
    },

    async signOut() {
      clearTimeout(expiry);
      staffToken.clear();
      await authClient.auth.signOut();
      tell(null);
    },

    onChange(listener) {
      listeners.add(listener);
      const { data } = authClient.auth.onAuthStateChange((event, session) => {
        if (staffToken.get()) return;   // a staff login is told about by this service itself
        if (event === "SIGNED_OUT") listener(null);
        else if (event === "SIGNED_IN" || event === "TOKEN_REFRESHED") void ownerSession(session).then(listener, () => listener(null));
      });
      return () => { listeners.delete(listener); data.subscription.unsubscribe(); };
    },
  };
}
