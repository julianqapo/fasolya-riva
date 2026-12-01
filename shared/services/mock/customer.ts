// shared/services/mock/customer.ts — a pretend customer back end for the unit tests (CLAUDE.md section 5: every
// interface has a mock; the app itself always runs on the development database). It keeps the same rules the database
// keeps for these calls: a code is 6 digits, a nickname at most 30 characters, a name is required.
import type { CustomerServices, CustomerSession, Dish, Place, Profile, Seat } from "../customer.ts";
import { DbError } from "../errors.ts";
import { mockPush } from "./push.ts";

const PLACES: Place[] = [
  { id: 1, slug: "riva", name: "Riva", type: "restaurant", takesOrders: true, pinned: true, distanceKm: null, city: { en: "Erbil", ar: "أربيل", syr: "ܐܪܒܝܠ", ku: "هەولێر" } },
  { id: 2, slug: "adam-grill", name: "Adam Grill", type: "restaurant", takesOrders: true, pinned: false, distanceKm: null, city: null },
  { id: 3, slug: "kaf-cafe", name: "Kaf Café", type: "restaurant", takesOrders: false, pinned: false, distanceKm: null, city: null },
];

const W = (en: string) => ({ en, ar: en, syr: en, ku: en });
const DISHES: Dish[] = [
  { id: 10, idSection: 1, section: W("Grills"), name: W("Mixed grill"), description: { en: "Lamb, chicken and kofta" }, price: 15000, available: true, photos: [] },
  { id: 11, idSection: 2, section: W("Drinks"), name: W("Ayran"), description: null, price: 1500, available: true, photos: [] },
];

export function mockCustomerServices(): CustomerServices & { sentTo: string[]; sent: { key: string; lines: number }[]; seat: Seat | null } {
  const places = PLACES.map((p) => ({ ...p }));
  const sent: { key: string; lines: number }[] = [];
  const state = { seat: null as Seat | null };
  let session: CustomerSession | null = null;
  const sentTo: string[] = [];
  const listeners = new Set<(s: CustomerSession | null) => void>();
  const tell = () => listeners.forEach((l) => l(session));
  return {
    sentTo, sent, get seat() { return state.seat; }, set seat(v) { state.seat = v; },
    place: {
      async get(slug) {
        const p = places.find((x) => x.slug === slug);
        return p ? { id: p.id, slug, name: p.name, type: p.type, isClosed: false, takesOrders: p.takesOrders, city: p.city,
          currency: { code: "IQD", symbol: "IQD", decimals: 0 } } : null;
      },
      async menu(id) { if (!places.some((p) => p.id === id)) throw new DbError("NOT_FOUND"); return DISHES; },
      async seat() { return state.seat; },
      async photos() { return {}; },
      async checkout(key, idBusiness, lines, type) {
        if (!session?.profile) throw new DbError("NO_PERMISSION");
        if (!lines.length || lines.some((l) => !(l.quantity > 0))) throw new DbError("INVALID_VALUE");
        if (type === "on_site" && state.seat?.idBusiness !== idBusiness) throw new DbError("NOT_SEATED");
        if (lines.some((l) => !DISHES.some((d) => d.id === l.idProduct))) throw new DbError("PRODUCT_UNAVAILABLE");
        if (!sent.some((o) => o.key === key)) sent.push({ key, lines: lines.length });   // a retry with the same key saves once
        return `group-${key}`;
      },
    },
    orders: {
      async mine() { return { waiting: [], tracking: [], places: [] }; },
      async cancel() { throw new DbError("ORDER_NOT_PENDING"); },
      async visits() { return { visits: [], hasMore: false }; },
    },
    account: {
      async contacts() { return []; }, async addContact(phone) { if (!/^\+?\d{7,15}$/.test(phone.trim())) throw new DbError("INVALID_VALUE"); },
      async removeContact() {}, async addresses() { return []; }, async cities() { return []; },
      async addAddress(idCity, street) { if (!street.trim()) throw new DbError("INVALID_VALUE"); }, async removeAddress() {},
      async debts() { return []; }, async answerDebt() {}, async blocks() { return []; }, async unblock() {},
      async setChat(on) { if (session?.profile) session = { ...session, profile: { ...session.profile, enableChat: on } }; },
      async setPhoto(choice, file) {
        if (choice === "own" && !file) throw new DbError("INVALID_VALUE");
        if (!session?.profile) throw new DbError("NO_PERMISSION");
        const photoPath = choice === "own" ? `${session.profile.id}/00000000-0000-4000-8000-0000000000ff.webp` : null;
        session = { ...session, profile: { ...session.profile, photoChoice: choice, photoPath } };
        return { photoChoice: choice, photoPath };
      },
      async photoUrl() { return null; },
      async deleteAccount() { session = null; tell(); },
    },
    push: mockPush(),
    table: {
      async join(idBusiness) { state.seat = { idBusiness, slug: "riva", name: "Riva", type: "restaurant", place: "5", since: new Date(0).toISOString() }; },
      async bill() { return null; }, async askForBill() { if (!state.seat) throw new DbError("NOT_SEATED"); }, async leave() { state.seat = null; },
      async wishes() { return []; }, async makeWish() {}, async gift() {}, async people() { return []; }, async chats() { return []; },
      async askToChat() {}, async answerChat() {}, async block() {}, async messages() { return []; }, async send() {},
      watch() { return () => {}; },
    },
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
          nickname: nickname.trim() || null, themeId: null, colorMode: "system", photoChoice: "default", photoPath: null, enableChat: true };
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
