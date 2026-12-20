// shared/services/supabase/push-forget.test.ts — signing out with no internet (supabase/push.ts, forget): the cloud cannot be
// told, so a customer's phone and an admin's device give up their notifications themselves; a shared staff tablet keeps its
// own. Why the admin (owner, 2026-12-20): an admin's alerts name every business's failures, and a signed-out laptop must not
// keep receiving them. The one stand-in is the browser's own push subscription (a device a test cannot reach); the cloud call
// is real and fails as it does with no internet: nothing answers at the address.
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { createClient } from "@supabase/supabase-js";
import { supabasePush } from "./push.ts";

const g = globalThis as Record<string, unknown>;
const saved = { window: g.window, navigator: Object.getOwnPropertyDescriptor(globalThis, "navigator") };
after(() => {
  g.window = saved.window;
  if (saved.navigator) Object.defineProperty(globalThis, "navigator", saved.navigator);
});

/** This device as the browser shows it: push on, one subscription. Says whether the subscription was given up. */
function deviceWithPush() {
  const given = { up: false };
  const sub = { endpoint: "https://push.example.test/laptop", unsubscribe: async () => { given.up = true; return true; } };
  g.window = { PushManager: class {}, Notification: class {} };
  Object.defineProperty(globalThis, "navigator", { configurable: true,
    value: { serviceWorker: { ready: Promise.resolve({ pushManager: { getSubscription: async () => sub } }) } } });
  return given;
}
// no internet: nothing answers at this address, so the cloud's remove fails
const offline = () => createClient("http://127.0.0.1:9", "publishable", { auth: { persistSession: false, autoRefreshToken: false } });

for (const [app, gives] of [["admin", true], ["customer", true], ["staff", false]] as const) {
  test(`${app}: signing out with no internet ${gives ? "gives up this device's notifications" : "keeps the shared tablet's own"}`, async () => {
    const given = deviceWithPush();
    await supabasePush(offline(), app, "BPublicKey").forget();   // never fails: signing out goes on
    assert.equal(given.up, gives);
  });
}
