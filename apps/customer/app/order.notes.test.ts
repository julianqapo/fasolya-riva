// apps/customer/app/order.notes.test.ts — each dish's note for the kitchen in the order being built (order.notes.ts): it
// leaves with its dish, is trimmed and kept to 200 characters, and an empty one is no note. Why: a note left behind for a
// dish taken out of the order came back, unasked, when the dish was added again. Plain rules on what the customer typed;
// no business data is involved (NO DUMMY DATA RULE: the note reaching the bill is tested in sql_test/50_cloud_customers.sql).
import { test } from "node:test";
import assert from "node:assert/strict";
import { notesFor, NOTE_MAX } from "./order.notes.ts";

test("a dish taken out of the order takes its note with it", () => {
  assert.deepEqual(notesFor({ 1: 2, 2: 0 }, { 1: "no onions", 2: "well done" }), { 1: "no onions" });
  assert.deepEqual(notesFor({ 1: 1 }, { 3: "a dish never ordered" }), {});
});

test("a note is trimmed, and an empty one is no note", () => {
  assert.deepEqual(notesFor({ 1: 1, 2: 1 }, { 1: "  no salt  ", 2: "   " }), { 1: "no salt" });
});

test("a note is kept to the waiter's 200 characters", () => {
  assert.equal(NOTE_MAX, 200);
  assert.equal(notesFor({ 1: 1 }, { 1: "x".repeat(600) })[1].length, NOTE_MAX);
});
