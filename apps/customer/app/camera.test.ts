// apps/customer/app/camera.test.ts — the camera is never left on after Scan is closed. The one stand-in is the phone's camera.
import { test } from "node:test";
import assert from "node:assert/strict";
import { openCamera } from "./camera.ts";

function phone() {
  let give!: (s: { getTracks(): { stop(): void }[] }) => void, refuse!: () => void;
  const asked = new Promise<{ getTracks(): { stop(): void }[] }>((ok, no) => { give = ok; refuse = () => no(new Error("NotAllowedError")); });
  const seen: string[] = [];
  const stream = { getTracks: () => [{ stop: () => { seen.push("off"); } }] };
  return { seen, give: () => give(stream), refuse, open: () => openCamera(() => asked, () => seen.push("shown"), () => seen.push("blocked")) };
}
const settled = () => new Promise((r) => setImmediate(r));

test("closed while it shows: off", async () => {
  const p = phone(), close = p.open();
  p.give(); await settled();
  assert.deepEqual(p.seen, ["shown"]);
  close();
  assert.deepEqual(p.seen, ["shown", "off"]);
});
test("closed before the phone gave it: off as soon as it is given, never shown", async () => {
  const p = phone(); p.open()();
  p.give(); await settled();
  assert.deepEqual(p.seen, ["off"]);
});
test("refused, or a browser without a camera: said while the window is open, not after", async () => {
  const p = phone(); p.open(); p.refuse(); await settled();
  assert.deepEqual(p.seen, ["blocked"]);
  const late = phone(); late.open()(); late.refuse(); await settled();
  assert.deepEqual(late.seen, []);
  const none: string[] = [];
  openCamera(undefined, () => none.push("shown"), () => none.push("blocked"));
  assert.deepEqual(none, ["blocked"]);
});
