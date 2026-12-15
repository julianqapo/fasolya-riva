// scripts/release/inputs-kept.test.ts — the release refuses a removed or renamed function input, and finds the inputs a
// release adds (which then need a default): inputs-kept.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { approvedRemovals, inputsAdded, inputsLost, parseInputs } from "./inputs-kept.ts";

const before = parseInputs(`VALUES
  ('send_order', 'p_request_key:key p_id_reservation:row p_note:text', '{id_product}'),
  ('close_bill', 'p_id_reservation:row', NULL);`);

test("the real input list is read whole: every function line", () => {
  const text = readFileSync(new URL("../../sql_test/attack/11_input_list.sql", import.meta.url), "utf8");
  assert.equal(parseInputs(text).size, [...text.matchAll(/^\s*\('[a-z0-9_]+',/gm)].length);
  assert.ok(parseInputs(text).get("send_order")?.includes("p_lines"));
});

test("nothing lost, nothing added: the same list passes", () => {
  assert.deepEqual(inputsLost(before, before), []);
  assert.deepEqual(inputsAdded(before, before), []);
});

test("a renamed input, a removed input and a removed function are refused", () => {
  const now = parseInputs(`('send_order', 'p_request_key:key p_id_reservation:row p_comment:text', NULL)`);
  assert.deepEqual(inputsLost(before, now), ["send_order.p_note", "close_bill (the whole function)"]);
});

test("an input added to an old function is found (it must have a default); a new function's inputs are not", () => {
  const now = parseInputs(`('send_order', 'p_request_key:key p_id_reservation:row p_note:text p_seat:count', NULL),
  ('close_bill', 'p_id_reservation:row', NULL), ('new_fn', 'p_x:row', NULL)`);
  assert.deepEqual(inputsLost(before, now), []);
  assert.deepEqual(inputsAdded(before, now), [["send_order", "p_seat"]]);
});

test("only an input the owner removed by name is let go, and the list names each with its reason", () => {
  const approved = approvedRemovals(readFileSync(new URL("./inputs-removed.json", import.meta.url), "utf8"));
  assert.ok(approved.has("create_product.p_is_prepared"));
  const j = JSON.parse(readFileSync(new URL("./inputs-removed.json", import.meta.url), "utf8")) as { removed: Record<string, string> };
  for (const [k, why] of Object.entries(j.removed)) assert.match(why, /owner, \d{4}-\d{2}-\d{2}/, `${k} names the owner's date`);
  const now = parseInputs(`('send_order', 'p_request_key:key p_id_reservation:row', NULL)`);
  assert.deepEqual(inputsLost(before, now).filter((x) => !approved.has(x)), ["send_order.p_note", "close_bill (the whole function)"]);
});
