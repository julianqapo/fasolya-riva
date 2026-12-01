// shared/services/shop-pc.test.ts — the one photo bar both Shop PC screens show (photoBar, IMAGE SYNC RULE): both ways added
// up, and the words that fit what moves.
import { test } from "node:test";
import assert from "node:assert/strict";
import { photoBar } from "./shop-pc.ts";

test("one bar for the photos: both ways added up, with the words of what still moves", () => {
  assert.deepEqual(photoBar({ fetched: 120, toFetch: 300, sent: 0, toSend: 0 }), { done: 120, total: 300, kind: "fetched" });
  assert.deepEqual(photoBar({ fetched: 0, toFetch: 0, sent: 1, toSend: 3 }), { done: 1, total: 3, kind: "sent" });
  assert.deepEqual(photoBar({ fetched: 120, toFetch: 300, sent: 1, toSend: 3 }), { done: 121, total: 303, kind: "both" });
  // the copy finished, a new photo still on its way up: only the sending words
  assert.deepEqual(photoBar({ fetched: 300, toFetch: 300, sent: 0, toSend: 1 }), { done: 300, total: 301, kind: "sent" });
});
