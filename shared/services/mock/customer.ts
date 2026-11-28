// shared/services/mock/customer.ts — a pretend customer back end for the unit tests (CLAUDE.md section 5: every
// interface has a mock; the app itself always runs on the development database). It keeps the same rules the database
// keeps for these calls: a code is 6 digits, a nickname at most 30 characters, a name is required.
import type { CustomerServices, CustomerSession, Place, Profile } from "../customer.ts";
import { DbError } from "../errors.ts";

const PLACES: Place[] = [
  { id: 1, slug: "riva", name: "Riva", type: "restaurant", takesOrders: true, pinned: true, distanceKm: null, city: { en: "Erbil", ar: "أربيل", syr: "ܐܪܒܝܠ", ku: "هەولێر" } },
  { id: 2, slug: "adam-grill", name: "Adam Grill", type: "restaurant", takesOrders: true, pinned: false, distanceKm: null, city: null },
  { id: 3, slug: "kaf-cafe", name: "Kaf Café", type: "restaurant", takesOrders: false, pinned: false, distanceKm: null, city: null },
];

export function mockCustomerServices(): CustomerServices & { sentTo: string[] } {
  const places = PLACES.map((p) => ({ ...p }));
  let session: CustomerSession | null = null;
  const sentTo: string[] = [];
  const listeners = new Set<(s: CustomerSession | null) => void>();
  const tell = () => listeners.forEach((l) => l(session));
  return {
    sentTo,
    auth: {
      async current() { return session; },
      async sendCode(email) {
        if (!/^\S+@\S+\.\S+$/.test(email.trim())) throw new DbError("INVALID_VALUE");
        sentTo.push(email.trim().toLowerCase());
      },
      async verifyCode(email, code) {
        if (code !== "123456") throw new DbError("WRONG_CODE");
        session = { email: email.trim().toLowerCase(), profile: null };
        tell();
        return session;
      },
      async register(name, nickname) {
        if (!session) throw new DbError("NO_PERMISSION");
        if (nickname.trim().length > 30) throw new DbError("INVALID_VALUE");
        const p: Profile = { id: "00000000-0000-4000-8000-000000000001", name: name.trim(), email: session.email,
          nickname: nickname.trim() || null, themeId: null, colorMode: "system" };
        session = { ...session, profile: p };
        tell();
        return p;
      },
      async signOut() { session = null; tell(); },
      onChange(l) { listeners.add(l); return () => { listeners.delete(l); }; },
    },
    profile: {
      async update(p) {
        if (!session?.profile) throw new DbError("NOT_FOUND");
        if ((p.nickname ?? "").length > 30) throw new DbError("INVALID_VALUE");
        session = { ...session, profile: { ...session.profile, ...p } };
      },
    },
    places: {
      async search(q) {
        if (q.text.length > 100) throw new DbError("INVALID_VALUE");
        const t = q.text.trim().toLowerCase();
        const hit = places.filter((p) => (!q.type || p.type === q.type) && (!t || `${p.name} ${p.slug}`.toLowerCase().includes(t)))
          .sort((a, b) => Number(b.pinned) - Number(a.pinned) || a.name.localeCompare(b.name));
        return { results: hit.slice(q.offset, q.offset + 30), hasMore: hit.length > q.offset + 30 };
      },
      async pin(id, on) {
        const p = places.find((x) => x.id === id);
        if (!p) throw new DbError("NOT_FOUND");
        p.pinned = on;
      },
    },
  };
}
