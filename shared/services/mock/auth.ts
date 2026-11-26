// shared/services/mock/auth.ts — a pretend login, so the app runs with no database: starts signed in as Riva's
// owner; any email gets a code, and the code is 123456 (anything else: WRONG_CODE), like the real one answers.
import type { AuthService, StaffSession } from "../auth.ts";
import { DbError } from "../errors.ts";

const RIVA: StaffSession = { idBusiness: 1, idStaff: 1, isOwner: true, business: { name: "Riva Restaurant", slug: "riva", type: "restaurant" } };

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
    async signOut() { set(null); },
    onChange(listener) { listeners.add(listener); return () => { listeners.delete(listener); }; },
  };
}
