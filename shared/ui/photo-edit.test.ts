// shared/ui/photo-edit.test.ts — the photo editor's maths: the crop square stays inside the photo, a turn or a mirror
// moves the picture on screen the way the button says (also on a mirrored photo), a drag moves it with the finger, and
// the saved size is the square's own pixels, at most 1280.
import { test } from "node:test";
import assert from "node:assert/strict";
import { NO_EDIT, clamp, filterOf, flip, matrix, outSize, pan, turn, type PhotoEdit } from "./photo-edit.ts";

const at = (m: number[], u: number, v: number) => [m[0] * u + m[2] * v + m[4], m[1] * u + m[3] * v + m[5]].map((n) => Math.round(n * 1000) / 1000 + 0);

test("a wide photo is cropped to its centre square, filling the output", () => {
  const m = matrix(200, 100, NO_EDIT, 100);
  assert.deepEqual(at(m, 50, 0), [0, 0]);
  assert.deepEqual(at(m, 150, 100), [100, 100]);
});

test("turning clockwise turns the picture clockwise on screen, mirrored or not, and the other way back", () => {
  for (const flipped of [false, true]) {
    const e: PhotoEdit = { ...NO_EDIT, flip: flipped };
    const before = matrix(100, 100, e, 100), after = matrix(100, 100, turn(100, 100, e, 1), 100);
    for (const [u, v] of [[10, 20], [90, 5], [33, 77]]) {
      const [x, y] = at(before, u, v);
      assert.deepEqual(at(after, u, v), [100 - y, x], `flip ${flipped}`);
    }
    assert.deepEqual(turn(100, 100, turn(100, 100, e, 1), -1), e);
  }
});

test("mirroring flips the picture left to right on screen", () => {
  const e = turn(100, 100, NO_EDIT, 1);
  const before = matrix(100, 100, e, 100), after = matrix(100, 100, flip(100, 100, e), 100);
  const [x, y] = at(before, 10, 20);
  assert.deepEqual(at(after, 10, 20), [100 - x, y]);
});

test("a drag moves the picture with the finger, and never past the photo's edge", () => {
  const e = { ...NO_EDIT, zoom: 2 };
  const moved = pan(100, 100, e, 10, -5, 100);
  assert.deepEqual(at(matrix(100, 100, moved, 100), 50, 50), [60, 45]);
  const far = pan(100, 100, e, 10_000, 10_000, 100);
  assert.deepEqual(at(matrix(100, 100, far, 100), 0, 0), [0, 0]);   // the photo's corner stops at the square's corner
});

test("zoom stays between 1 and 4", () => {
  assert.equal(clamp(100, 100, { ...NO_EDIT, zoom: 9 }).zoom, 4);
  assert.equal(clamp(100, 100, { ...NO_EDIT, zoom: 0.2 }).zoom, 1);
});

test("the saved square is its own pixels, at most 1280", () => {
  assert.equal(outSize(4032, 3024, NO_EDIT), 1280);
  assert.equal(outSize(4032, 3024, { ...NO_EDIT, zoom: 4 }), 756);
  assert.equal(outSize(800, 600, NO_EDIT), 600);
});

test("the filter is the look and only the sliders that were moved", () => {
  assert.equal(filterOf(NO_EDIT), "none");
  assert.equal(filterOf({ ...NO_EDIT, look: "mono", light: 1.2 }), "grayscale(1) contrast(1.1) brightness(1.2)");
});
