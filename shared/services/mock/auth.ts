// shared/services/mock/auth.ts — a pretend login, so the app runs with no database: starts signed in as Riva's
// owner; any email gets a code, and the code is 123456 (anything else: WRONG_CODE); staff: riva / sara / Sara#2026
// (anything else: WRONG_LOGIN), like the real ones answer.
import type { AuthService, StaffSession } from "../auth.ts";
import { DbError } from "../errors.ts";

const RIVA: StaffSession = { idBusiness: 1, idStaff: 1, isOwner: true, username: null, business: { name: "Riva Restaurant", slug: "riva", type: "restaurant", syncType: "cloud", timeZone: "Asia/Baghdad" } };

export function mockAuth(): AuthService {
  let session: StaffSession | null = RIVA;
  const listeners = new Set<(s: StaffSession | null) => void>();
  const set = (s: StaffSession | null) => { session = s; listeners.forEach((l) => l(s)); };
  return {
    current: async () => session,
    async sendOwnerCode(email) {
      if (!/^\S+@\S+\.\S+$/.test(email.trim())) throw new DbError("INVALID_VALUE");
    },
    async verifyOwnerCode(_email, code) {
      if (code.trim() !== "123456") throw new DbError("WRONG_CODE");
      set(RIVA);
      return RIVA;
    },
    async pendingOwner() { return null; },
    async registerBusiness(b) {
      const s = { ...RIVA, business: { ...RIVA.business, name: b.name, slug: b.slug } };
      set(s);
      return s;
    },
    async signInStaff(slug, username, password) {
      if (slug.trim() !== "riva" || username.trim() !== "sara" || password !== "Sara#2026") throw new DbError("WRONG_LOGIN");
      const s = { ...RIVA, idStaff: 2, isOwner: false, username: "sara" };
      set(s);
      return s;
    },
    async signOut() { set(null); },
    onChange(listener) { listeners.add(listener); return () => { listeners.delete(listener); }; },
  };
}
