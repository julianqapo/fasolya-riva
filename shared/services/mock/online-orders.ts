// shared/services/mock/online-orders.ts — pretend app orders, so the Online orders page can be built and tested with no
// database (CLAUDE.md section 5: every interface has a mock). It answers like approve_online_order_cloud: the same
// checks, the same error codes. One order has a price that changed (PRICE_CHANGED), and a new order arrives a while
// after the page opens, so every state of the page can be seen.
import { DbError } from "../errors.ts";
import { nextStep, type ApprovedOrder, type OnlineOrdersDb, type OrderConflict, type RejectedLine, type WaitingOrder } from "../online-orders.ts";

type Options = { delayMs?: number; newOrderAfterMs?: number; now?: () => number };

const MIN = 60_000;

export function mockOnlineOrders({ delayMs = 450, newOrderAfterMs = 25_000, now = Date.now }: Options = {}): OnlineOrdersDb {
  const at = (minutesAgo: number) => new Date(now() - minutesAgo * MIN);
  const order = (o: Omit<WaitingOrder, "expiresAt" | "gift">): WaitingOrder => ({ ...o, gift: null, expiresAt: new Date(o.createdAt.getTime() + 30 * MIN) });
  let orders: WaitingOrder[] = [
    order({ orderGroup: "a1", orderType: "delivery", customerName: "Sara Youssef", phone: "0750 123 4567",
      address: "Iraq, Erbil, Erbil (أربيل), 100m Street, building 4, floor 2", table: null, idBill: null, createdAt: at(12),
      lines: [{ id: 11, product: { en: "Grilled chicken", ar: "دجاج مشوي" }, quantity: 2, priceShown: 15000, note: "No onions" },
              { id: 12, product: { en: "Lemon mint", ar: "ليمون ونعناع" }, quantity: 2, priceShown: 3000, note: null },
              { id: 13, product: { en: "Hummus", ar: "حمص" }, quantity: 1, priceShown: 5000, note: null }] }),
    order({ orderGroup: "b2", orderType: "takeaway", customerName: "Adam Karim", phone: null, address: null, table: null, idBill: null,
      createdAt: at(6), lines: [{ id: 21, product: { en: "Burger", ar: "برغر" }, quantity: 1, priceShown: 12000, note: "Well done" },
                                 { id: 22, product: { en: "Tea", ar: "شاي" }, quantity: 2, priceShown: 1500, note: null }] }),
    // the owner raised the kebab's price after Rami ordered: approval refuses (SHOWN PRICE RULE)
    order({ orderGroup: "c3", orderType: "on_site", customerName: "Rami Toma", phone: null, address: null, table: "7", idBill: 5107,
      createdAt: at(3), lines: [{ id: 31, product: { en: "Kebab", ar: "كباب" }, quantity: 3, priceShown: 14000, note: null }] }),
    // Lana at table 4 gifts Mona's wish (table 2): billed to Lana's bill, and it never expires on the 30-minute clock
    { orderGroup: "g4", orderType: "on_site", customerName: "Mona Aziz", phone: null, address: null, table: null, idBill: 5102, createdAt: at(40),
      expiresAt: null, gift: { from: "Lana Hadi", fromTable: "4", fromBill: 5104 },
      lines: [{ id: 41, product: { en: "Cheesecake", ar: "تشيز كيك" }, quantity: 1, priceShown: 6000, note: null }] },
  ];
  const changedPrice = new Set([31]);
  // still waiting: a gift has no 30-minute clock (GIFT WISH RULE)
  const live = (o: WaitingOrder) => !o.expiresAt || o.expiresAt.getTime() > now();
  const listeners = new Set<() => void>();
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));

  let arrived = false;
  const arrive = () => {
    if (arrived) return;
    arrived = true;
    orders = [...orders, order({ orderGroup: "d4", orderType: "delivery", customerName: "Lina Hanna", phone: "0770 987 6543",
      address: "Iraq, Erbil, Ankawa (عنكاوا), Main Street, house 12", table: null, idBill: null, createdAt: new Date(now()),
      lines: [{ id: 41, product: { en: "Falafel", ar: "فلافل" }, quantity: 4, priceShown: 4000, note: null },
              { id: 42, product: { en: "Ayran", ar: "لبن عيران" }, quantity: 4, priceShown: 1500, note: "Cold, please" }] })];
    listeners.forEach((l) => l());
  };

  // the approved orders on their way: a delivery on the way, a takeaway ready and paid, a delivery preparing
  const onWay: ApprovedOrder[] = [
    { id: 1, idBill: 5122, orderType: "delivery", step: "shipping", since: new Date(now() - 600_000), customer: "Zainab", phone: "0750", address: "Ankawa", total: 16000, paid: 0 },
    { id: 2, idBill: 5124, orderType: "takeaway", step: "done", since: new Date(now() - 300_000), customer: "Huda", phone: null, address: null, total: 26000, paid: 26000 },
    { id: 3, idBill: 5125, orderType: "delivery", step: "preparing", since: new Date(now() - 60_000), customer: null, phone: "0751", address: "Gulan", total: 12500, paid: 0 },
  ];
  const conflicts: OrderConflict[] = [
    { idPending: 9001, idBill: 412, status: "cancelled", product: { en: "Pizza", ar: "بيتزا", syr: "ܦܝܬܙܐ", ku: "پیتزا" }, quantity: 1,
      orderType: "delivery", place: null },
  ];
  return {
    approved: (q) => wait(() => {
      const key = (o: ApprovedOrder) => ({ bill: o.idBill, type: o.orderType === "delivery" ? 1 : 0, step: ["preparing", "done", "shipping"].indexOf(o.step), total: o.total })[q.sort];
      const live = onWay.filter((o) => o.step === "preparing" || o.step === "done" || o.step === "shipping");
      const sorted = [...live].sort((a, b) => { const c = key(a) - key(b) || a.idBill - b.idBill; return q.descending ? -c : c; });
      return { rows: sorted.slice(q.offset, q.offset + 50).map((o) => ({ ...o })), total: live.length };
    }),
    setStep: (id, step) => wait(() => {
      const o = onWay.find((x) => x.id === id);
      if (!o) throw new DbError("NOT_FOUND");
      if (nextStep(o) !== step) throw new DbError("STATUS_ALREADY_CHANGED");
      if (step === "delivered" || step === "picked_up") onWay.splice(onWay.indexOf(o), 1); else o.step = step;
    }),
    cancelOrder: (id, reason) => wait(() => {
      const o = onWay.find((x) => x.id === id);
      if (!o) throw new DbError("NOT_FOUND");
      if (!reason.trim()) throw new DbError("NOTE_REQUIRED");
      if (o.step === "shipping") throw new DbError("STATUS_ALREADY_CHANGED");
      if (o.paid > 0) throw new DbError("REFUND_FIRST");
      onWay.splice(onWay.indexOf(o), 1);
    }),
    // a hybrid shop's PC: one pizza the customer cancelled after it went on bill 412 (the cloud's own answer is null)
    conflicts: () => wait(() => conflicts.map((c) => ({ ...c }))),
    keepConflict: (idPending) => wait(() => {
      const i = conflicts.findIndex((c) => c.idPending === idPending);
      if (i < 0) throw new DbError("NOT_FOUND");
      conflicts.splice(i, 1);
    }),
    listWaiting: () => wait(() => ({
      currency: { code: "IQD", decimals: 0 },
      orders: orders.filter(live).map((o) => ({ ...o, lines: [...o.lines] })),
    })),

    approve: (orderGroup: string, rejected: RejectedLine[]) => wait(() => {
      const o = orders.find((x) => x.orderGroup === orderGroup);
      if (!o || !live(o)) throw new DbError("ORDER_NOT_PENDING");
      if (rejected.some((r) => !o.lines.some((l) => l.id === r.id))) throw new DbError("INVALID_VALUE");
      if (rejected.some((r) => !r.reason.trim())) throw new DbError("NOTE_REQUIRED");
      const approved = o.lines.filter((l) => !rejected.some((r) => r.id === l.id));
      if (approved.some((l) => changedPrice.has(l.id))) throw new DbError("PRICE_CHANGED");
      orders = orders.filter((x) => x !== o);
      return { idReservation: approved.length ? 400 + Math.floor(Math.random() * 100) : null };
    }),

    watch(onChange) {
      listeners.add(onChange);
      const timer = setTimeout(arrive, newOrderAfterMs);
      return () => { listeners.delete(onChange); clearTimeout(timer); };
    },
  };
}
