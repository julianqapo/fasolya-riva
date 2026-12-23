// shared/ui/install.test.ts — each browser gets the right way to install (CLAUDE.md section 6, Install guide).
import { test } from "node:test";
import assert from "node:assert/strict";
import { installCase, snoozed, SNOOZE_MS } from "./install.ts";

const of = (ua: string, touchPoints = 0, hasPrompt = false) => installCase({ ua, touchPoints, hasPrompt });
const IPHONE_SAFARI = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
const IPAD_AS_MAC = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15";
const CHROME_WIN = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36";

test("the browser's own install event wins over its name", () => {
  assert.equal(of(CHROME_WIN, 0, true), "prompt");
  assert.equal(of(CHROME_WIN), "other");   // Chrome without the event (already installed elsewhere, or not allowed)
});

test("iPhone and iPad get Safari's Share steps, and an iPad that says Mac is an iPad", () => {
  assert.equal(of(IPHONE_SAFARI), "ios-safari");
  assert.equal(of(IPAD_AS_MAC, 5), "ios-safari");
  assert.equal(of(IPAD_AS_MAC, 0), "mac-safari");   // a real Mac with Safari 18
  assert.equal(of(IPHONE_SAFARI.replace("Version/18.0", "CriOS/131.0")), "ios-other");
  assert.equal(of(IPAD_AS_MAC.replace("Version/18.0", "Version/16.6")), "mac-old");
});

test("Firefox and the apps' own browsers are told where to go instead", () => {
  assert.equal(of("Mozilla/5.0 (Android 14; Mobile; rv:132.0) Gecko/132.0 Firefox/132.0"), "firefox-android");
  assert.equal(of("Mozilla/5.0 (Windows NT 10.0; rv:132.0) Gecko/20100101 Firefox/132.0"), "firefox-desktop");
  assert.equal(of(IPHONE_SAFARI + " WhatsApp/2.24"), "in-app");
  assert.equal(of("Mozilla/5.0 (Linux; Android 14; wv) AppleWebKit/537.36 Instagram 300.0", 5, true), "in-app");   // never installable there
});

test("Fasolya's own Android app is not taken for an app's built-in browser", () => {
  // Android's web window as it really names itself, with what MainActivity adds: its install window must show the newer Android app
  const window_ = "Mozilla/5.0 (Linux; Android 14; SM-X200 Build/UP1A.231005.007; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/143.0.0.0 Safari/537.36";
  assert.equal(of(window_, 5), "in-app");                       // any other app's web window
  assert.equal(of(`${window_} FasolyaAndroid/1.0.0`, 5), "other");
  assert.equal(of(`${window_} FasolyaAndroid/evil`, 5), "in-app");   // only a real version says it is ours
});

test("Not now hides the banner for 30 days", () => {
  const now = 1_000_000_000_000;
  assert.equal(snoozed(null, now), false);
  assert.equal(snoozed(String(now - 1000), now), true);
  assert.equal(snoozed(String(now - SNOOZE_MS - 1), now), false);
});

test("a blocked switch names where this device keeps the Notifications setting", async () => {
  const { blockedPlace } = await import("./install.ts");
  const at = (ua: string, standalone = false, touchPoints = 0) => blockedPlace({ ua, touchPoints }, standalone);
  assert.equal(at(IPHONE_SAFARI, true), "ios");
  assert.equal(at(IPAD_AS_MAC, true, 5), "ios");                 // an iPad that says Mac
  assert.equal(at(IPAD_AS_MAC), "safari");                       // a real Mac in Safari
  assert.equal(at(IPAD_AS_MAC, true), "mac-app");                // added to the Dock
  assert.equal(at(CHROME_WIN), "bar");
  assert.equal(at(CHROME_WIN.replace("Windows NT 10.0; Win64; x64", "Linux; Android 14"), true), "android-app");
  assert.equal(at(CHROME_WIN.replace("Windows NT 10.0; Win64; x64", "Linux; Android 14")), "bar");   // a Chrome tab on Android
});
