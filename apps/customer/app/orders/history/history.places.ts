// apps/customer/app/orders/history/history.places.ts — History's visits grouped by place: each place once, with its
// visits newest first, how many, the last one, and the total spent there. Plain TypeScript (tested in history.test.ts).
import type { MyOrders, PlaceRef, Visit } from "../../../../../shared/services/customer.ts";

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

/** Order again (Places, beside the list on large screens), as designed: every place the customer finished an order at,
 *  a table visit (a closed bill) or a takeaway or delivery handed over, each once, the most recent first. Why both: the
 *  design lists the places of every finished order; with only takeaways and deliveries, someone who always eats at the
 *  table never saw Order again. */
export function againOf(mine: MyOrders | null, visits: Visit[]): PlaceRef[] {
  const last = new Map<number, { place: PlaceRef; at: number }>();
  const seen = (place: PlaceRef | undefined, at: string) => {
    if (!place) return;
    const t = Date.parse(at), was = last.get(place.id);
    if (!was || t > was.at) last.set(place.id, { place, at: t });
  };
  for (const v of visits) seen(v.place, v.closedAt);
  for (const x of mine?.tracking ?? []) if (x.status === "delivered" || x.status === "picked_up") seen(mine!.places.find((p) => p.id === x.idBusiness), x.createdAt);
  return [...last.values()].sort((a, b) => b.at - a.at).map((x) => x.place);
}
