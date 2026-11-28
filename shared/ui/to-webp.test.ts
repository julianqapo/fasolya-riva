// shared/ui/to-webp.test.ts — the photo's new size keeps its shape, never grows, and its long side is at most 1280px.
import { test } from "node:test";
import assert from "node:assert/strict";
import { fitSize } from "./to-webp.ts";

test("a photo is made at most 1280px on its long side, keeps its shape, and is never made bigger", () => {
  assert.deepEqual(fitSize(4032, 3024), { w: 1280, h: 960 });
  assert.deepEqual(fitSize(3024, 4032), { w: 960, h: 1280 });
  assert.deepEqual(fitSize(800, 600), { w: 800, h: 600 });
});
