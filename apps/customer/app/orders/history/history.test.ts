// apps/customer/app/orders/history/history.test.ts — History groups visits by place, newest place first, with what was
// spent there.
import { test } from "node:test";
import assert from "node:assert/strict";
import { againOf, placesOf } from "./history.places.ts";

const c = { code: "IQD", symbol: "IQD", decimals: 0 };
const riva = { id: 1, slug: "riva", name: "Riva", currency: c }, adam = { id: 2, slug: "adam", name: "Adam Grill", currency: c };
const v = (place: typeof riva, at: string, total: number) => ({ place, idReservation: total, closedAt: at, type: "on_site" as const, table: "5", total, lines: [] });

test("visits grouped by place, newest first, with the total spent", () => {
  const p = placesOf([v(riva, "2026-11-16T20:00:00Z", 27000), v(adam, "2026-11-22T21:00:00Z", 32000), v(riva, "2026-11-26T20:00:00Z", 16500)]);
  assert.deepEqual(p.map((x) => x.place.name), ["Riva", "Adam Grill"]);
  assert.equal(p[0].visits.length, 2);
  assert.equal(p[0].spent, 43500);
  assert.equal(p[0].visits[0].closedAt, "2026-11-26T20:00:00Z");
});

test("Order again lists table visits and handed-over orders, each place once, newest first", () => {
  const kaf = { id: 3, slug: "kaf", name: "Kaf", currency: c };
  const tr = (idBusiness: number, status: string, createdAt: string) => ({ idBusiness, status, createdAt }) as never;
  const mine = { waiting: [], places: [riva, adam, kaf],
    tracking: [tr(3, "picked_up", "2026-11-25T12:00:00Z"), tr(2, "preparing", "2026-11-27T12:00:00Z"), tr(1, "delivered", "2026-11-10T12:00:00Z")] };
  // only a table visit at Riva (newest), Kaf picked up, Adam still preparing (not finished), an older delivery from Riva
  const a = againOf(mine as never, [v(riva, "2026-11-26T20:00:00Z", 16500)]);
  assert.deepEqual(a.map((p) => p.slug), ["riva", "kaf"]);
  assert.deepEqual(againOf(null, []), []);
});
