// shared/services/supabase/auth.ts — the staff app's login on the cloud (Supabase). The owner signs in with their email
// and a 6-digit code sent to it (email OTP, no password);
// the database's access token hook adds their business and staff row to the login (custom_access_token_hook). The
// session is built from the login's own claims and the rows the database lets this login read, never from the app.
import type { SupabaseClient, Session } from "@supabase/supabase-js";
import type { AuthService, StaffSession } from "../auth.ts";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";

/** The claims inside a login (a JWT's middle part). */
function claimsOf(session: Session | null): Record<string, unknown> | null {
  if (!session) return null;
  try {
    const part = session.access_token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(part), (ch) => ch.charCodeAt(0)))) as Record<string, unknown>;
  } catch { return null; }
}

export function supabaseAuth(client: SupabaseClient): AuthService {
  // the business and staff row of a login, read through RLS (business_staff_read): only this login's own business
  const load = async (session: Session | null): Promise<StaffSession | null> => {
    const c = claimsOf(session);
    const idBusiness = Number(c?.id_business), idStaff = Number(c?.id_staff);
    if (!c || !idBusiness || !idStaff) return null;
    const { data, error } = await client.from("business").select("name, organization_slug, business_type(name)").eq("id", idBusiness).single();
    if (error) throw toDbError(error);
    const type = (data.business_type as unknown as { name: string } | null)?.name ?? "";
    // the hook gives business claims to the owner's email only (custom_access_token_hook)
    return { idBusiness, idStaff, isOwner: true, business: { name: data.name, slug: data.organization_slug, type } };
  };

  return {
    async current() {
      const { data } = await client.auth.getSession();
      return load(data.session);
    },

    async sendOwnerCode(email) {
      // shouldCreateUser false: logging in never makes an account; sign-up is its own page
      const { error } = await withTimeout(client.auth.signInWithOtp({ email: email.trim().toLowerCase(), options: { shouldCreateUser: false } }));
      if (error) {
        const msg = error.message.toLowerCase();
        if (error.status === 429 || msg.includes("security purposes") || msg.includes("rate limit")) throw new DbError("CODE_TOO_SOON", error.message);
        if (msg.includes("signups not allowed") || msg.includes("not found")) throw new DbError("NOT_STAFF", error.message);
        if (msg.includes("invalid") && msg.includes("email")) throw new DbError("INVALID_VALUE", error.message);
        throw toDbError(error);
      }
    },

    async verifyOwnerCode(email, code) {
      const { data, error } = await withTimeout(client.auth.verifyOtp({ email: email.trim().toLowerCase(), token: code.trim(), type: "email" }));
      if (error) {
        if (error.status === 429) throw new DbError("LOGIN_BLOCKED", error.message);
        if (/expired|invalid|token/i.test(error.message)) throw new DbError("WRONG_CODE", error.message);
        throw toDbError(error);
      }
      const s = await load(data.session);
      if (!s) {
        // a customer's account, or an email that owns no business: it must not stay signed in on the staff app
        await client.auth.signOut();
        throw new DbError("NOT_STAFF");
      }
      return s;
    },

    async signOut() {
      await client.auth.signOut();
    },

    onChange(listener) {
      const { data } = client.auth.onAuthStateChange((event, session) => {
        if (event === "SIGNED_OUT") listener(null);
        else if (event === "SIGNED_IN" || event === "TOKEN_REFRESHED") void load(session).then(listener, () => listener(null));
      });
      return () => data.subscription.unsubscribe();
    },
  };
}
