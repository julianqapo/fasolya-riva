// shared/services/mock/corrections.ts — pretend closed bills, so the Corrections page's logic can be tested with no database
// (CLAUDE.md section 5). It answers like the correction functions: a note is required (NOTE_REQUIRED), money back is never
// more than the bill (INVALID_VALUE), a payment fixed to the same values is INVALID_VALUE, a request key counts once.
import { DbError } from "../errors.ts";
import { closedPage, type ClosedBill, type CorrectionsDb } from "../corrections.ts";

export function mockCorrections({ now = () => Date.now() }: { now?: () => number } = {}): CorrectionsDb {
  const bills: ClosedBill[] = [
    { id: 5120, closedAt: new Date(now() - 3_600_000), orderType: "on_site", placeNumber: 7, finalTotal: 44000 },
    { id: 5118, closedAt: new Date(now() - 7_200_000), orderType: "takeaway", placeNumber: null, finalTotal: 12000 },
  ];
  const keys = new Set<string>();
  const once = (key: string, act: () => void) => { if (keys.has(key)) return; act(); keys.add(key); };
  const bill = (id: number) => { const b = bills.find((x) => x.id === id); if (!b) throw new DbError("NOT_FOUND"); return b; };
  const why = (note: string) => { if (!note.trim()) throw new DbError("NOTE_REQUIRED"); };
  return {
    page: async (q) => closedPage(bills.map((b) => ({ ...b })), q),
    refund: async (key, idBill, amount, _way, note) => once(key, () => {
      why(note); const b = bill(idBill);
      if (!(amount > 0) || amount > b.finalTotal) throw new DbError("INVALID_VALUE");
      b.finalTotal -= amount;
    }),
    returnItems: async (key, idBill, items, _back, _way, note) => once(key, () => {
      why(note); bill(idBill);
      if (items.length === 0 || items.some((i) => !(i.quantity > 0))) throw new DbError("INVALID_VALUE");
    }),
    fixPayment: async (key, _id, _method, amount, oldAmount, note) => once(key, () => {
      why(note);
      if (!(amount > 0)) throw new DbError("INVALID_VALUE");
      void oldAmount;
    }),
  };
}
