// shared/services/supabase/staff-token.ts — the staff login the signing function gave this device, kept in the browser
// until its 12 hours end or the person logs out (STAFF TOKEN RULE). An expired or broken one counts as none.
export type StaffLogin = { token: string; expiresAt: number; isOwner: boolean };   // expiresAt: seconds since 1970
export type StaffToken = { get(): StaffLogin | null; set(login: StaffLogin): void; clear(): void };

const KEY = "fasolya:staff-login";

export function browserStaffToken(store: Pick<Storage, "getItem" | "setItem" | "removeItem"> | null = typeof localStorage === "undefined" ? null : localStorage,
                                  now: () => number = Date.now): StaffToken {
  return {
    get() {
      try {
        const v = JSON.parse(store?.getItem(KEY) ?? "null") as StaffLogin | null;
        if (!v || typeof v.token !== "string" || typeof v.expiresAt !== "number") return null;
        if (v.expiresAt * 1000 <= now()) { store?.removeItem(KEY); return null; }
        return v;
      } catch { return null; }
    },
    set(login) { try { store?.setItem(KEY, JSON.stringify(login)); } catch { /* private mode: this page only */ } },
    clear() { try { store?.removeItem(KEY); } catch { /* nothing kept */ } },
  };
}
