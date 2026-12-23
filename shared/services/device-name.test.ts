// shared/services/device-name.test.ts — the tablet's own name (device-name.ts): made once, the same at every login, in the
// shape both login servers take (cloud/functions/staff-login/login.ts: readInput), and never a failure where the browser
// keeps nothing. The one stand-in is the browser's storage, a device a test cannot reach.
import { test } from "node:test";
import assert from "node:assert/strict";
import { deviceName } from "./device-name.ts";
import { readInput } from "../../cloud/functions/staff-login/login.ts";

const browser = (kept: Record<string, string> = {}) => ({ kept, getItem: (k: string) => kept[k] ?? null, setItem: (k: string, v: string) => { kept[k] = v; } });

test("the name is made once and stays the same, in the shape the login servers take", () => {
  const tablet = browser(), name = deviceName(tablet);
  assert.ok(name);
  assert.equal(deviceName(tablet), name, "the same at the next login");
  assert.equal(readInput({ slug: "riva", username: "sara", password: "x", device: name })?.device, name, "the login servers take it");
  assert.notEqual(deviceName(browser()), name, "another tablet has another name");
});

test("a kept value that is no name is replaced; a browser that keeps nothing logs in without one", () => {
  const tablet = browser({ "fasolya:device": "<script>" });
  assert.match(deviceName(tablet)!, /^[A-Za-z0-9_-]{16,64}$/);
  assert.equal(deviceName(null), null, "no storage at all");
  assert.equal(deviceName({ getItem: () => { throw new Error("blocked"); }, setItem: () => undefined }), null, "storage switched off");
  assert.equal(deviceName({ getItem: () => null, setItem: () => { throw new Error("full"); } }), null, "nothing could be kept: no name that would change at every login");
});
