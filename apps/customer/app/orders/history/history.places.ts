// apps/customer/app/orders/history/history.places.ts — History's visits grouped by place: each place once, with its
// visits newest first, how many, the last one, and the total spent there. Plain TypeScript (tested in history.test.ts).
import type { PlaceRef, Visit } from "../../../../../shared/services/customer.ts";

export type PlaceVisits = { place: PlaceRef; visits: Visit[]; last: string; spent: number };

export function placesOf(visits: Visit[]): PlaceVisits[] {
  const by = new Map<number, PlaceVisits>();
  for (const v of visits) {
    const p = by.get(v.place.id) ?? { place: v.place, visits: [], last: v.closedAt, spent: 0 };
    p.visits.push(v); p.spent += v.total;
    if (Date.parse(v.closedAt) > Date.parse(p.last)) p.last = v.closedAt;
    by.set(v.place.id, p);
  }
  return [...by.values()].map((p) => ({ ...p, visits: p.visits.sort((a, b) => Date.parse(b.closedAt) - Date.parse(a.closedAt)) }))
    .sort((a, b) => Date.parse(b.last) - Date.parse(a.last));
}
