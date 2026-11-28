// shared/services/mock/logs.ts — a pretend change history, so the Activity log can be built and tested with no database
// (CLAUDE.md section 5): the same shapes the database writes (a value, {old_value, new_value}, a whole old row), newest
// first, with the filters and paging the real one has.
import { logPage, type LogEntry, type LogsDb } from "../logs.ts";

export function mockLogs({ delayMs = 300, now = () => Date.now() }: { delayMs?: number; now?: () => number } = {}): LogsDb {
  const min = (n: number) => new Date(now() - n * 60_000);
  const owner = { id: 1, name: "riva", isOwner: true };
  const sara = { id: 2, name: "sara", isOwner: false };
  const rows: LogEntry[] = [
    { id: 12, table: "reservation_transaction", recordId: 88, action: "insert", details: { type: "payment", amount: 20000, method: "card", id_currency: 1 }, who: { ...sara }, at: min(4) },
    { id: 11, table: "reservation_order", recordId: 120, action: "insert", details: { id_product: 2, quantity: 3 }, who: { ...sara }, at: min(14) },
    { id: 10, table: "product_price", recordId: 2, action: "update", details: { price: { old_value: 13000, new_value: 14000 } }, who: { ...owner }, at: min(50) },
    { id: 9, table: "add_take_money", recordId: 7, action: "insert", details: { amount: 200000, id_currency: 1, is_tip_payout: false }, who: { ...owner }, at: min(240) },
    { id: 8, table: "staff", recordId: 3, action: "update", details: { is_active: { old_value: true, new_value: false } }, who: { ...owner }, at: min(60 * 26) },
    { id: 7, table: "business_summary", recordId: 1, action: "update", details: { balance: { old_value: 339000, new_value: 340000 } },
      who: { id: null, name: null, isOwner: false }, at: min(60 * 30) },
  ];
  return {
    list: (q) => new Promise((resolve) => setTimeout(() => resolve(rows
      .filter((r) => (!q.from || r.at >= q.from) && (q.who === null || (q.who === "system" ? r.who.id === null : r.who.id === q.who))
        && (!q.table || r.table === q.table) && (q.before === null || r.id < q.before))
      .slice(0, q.limit).map((r) => ({ ...r, who: { ...r.who } }))), delayMs)),
    page: (q) => new Promise((resolve) => setTimeout(() => {
      const d = new Date(now());
      const from = new Date(d.getFullYear(), d.getMonth(), d.getDate() - (q.period === "today" ? 0 : q.period === "7_days" ? 6 : 29));
      resolve(logPage(rows.map((r) => ({ ...r, who: { ...r.who } })), q, from));
    }, delayMs)),
    people: () => new Promise((resolve) => setTimeout(() => resolve([owner, sara, { id: 3, name: "omar", isOwner: false }]), delayMs)),
  };
}
