// shop-pc/server/src/tablets/rpc.test.ts — function calls (rpc.ts): named inputs with the catalog's types, the answer shaped like
// Supabase's, and a body that does not fit the function refused.
import { test } from "node:test";
import assert from "node:assert/strict";
import { buildCall, pickFunction } from "./rpc.ts";
import { RequestError } from "./rest.ts";
import type { DbFunction } from "../database/schema.ts";

const sendOrder: DbFunction = { name: "send_order", shape: "scalar", args: [
  { name: "p_request_key", type: "uuid", hasDefault: false }, { name: "p_id_reservation", type: "bigint", hasDefault: false },
  { name: "p_lines", type: "jsonb", hasDefault: false }] };
const withDefault: DbFunction = { name: "f", shape: "set", args: [
  { name: "p_a", type: "bigint", hasDefault: false }, { name: "p_ids", type: "bigint[]", hasDefault: true }] };

test("named inputs, each cast to the catalog's type; jsonb sent as JSON", () => {
  const body = { p_lines: [{ id_product: 1000, quantity: 2 }], p_id_reservation: 1, p_request_key: "k" };
  const c = buildCall(pickFunction([sendOrder], body), body);
  assert.equal(c.sql, `SELECT pg_catalog.to_json(public."send_order"("p_request_key" => $1::uuid, "p_id_reservation" => $2::bigint, "p_lines" => $3::jsonb))::text AS body`);
  assert.deepEqual(c.params, ["k", "1", '[{"id_product":1000,"quantity":2}]']);
});

test("an input with a default may be left out; a list goes as a list; a set comes back as a list", () => {
  const c = buildCall(pickFunction([withDefault], { p_a: 5 }), { p_a: 5 });
  assert.match(c.sql, /^SELECT COALESCE\(pg_catalog\.json_agg\(f\), '\[\]'::json\)::text AS body FROM public\."f"\("p_a" => \$1::bigint\) f$/);
  assert.deepEqual(buildCall(withDefault, { p_a: 1, p_ids: [1, 2] }).params, ["1", [1, 2]]);
  assert.throws(() => buildCall(withDefault, { p_a: 1, p_ids: "1,2" }), RequestError);
});

test("refused: an extra input (e.g. the business), a missing one", () => {
  const refused = (body: Record<string, unknown>) =>
    assert.throws(() => pickFunction([sendOrder], body), (e: unknown) => e instanceof RequestError && e.code === "PGRST202");
  refused({ p_request_key: "k", p_id_reservation: 1, p_lines: [], p_id_business: 2 });
  refused({ p_request_key: "k", p_id_reservation: 1 });
  refused({ "p_lines\" => 1); DROP TABLE x; --": 1, p_request_key: "k", p_id_reservation: 1 });
});
