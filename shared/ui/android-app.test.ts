// shared/ui/android-app.test.ts — which device is offered the Android app, and never a broken or strange link (android-app.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { androidList, androidOffer, askAndroidApp } from "./android-app.ts";
import { androidAppVersion, isAndroid } from "./install.ts";

const CLOUD = "https://cloud.test/", LIST = { version: "1.2.0", name: "Fasolya-Android-1.2.0.apk", size: 2_000_000, sha256: "a".repeat(64) };
const HREF = "https://cloud.test/storage/v1/object/public/releases/Fasolya-Android-1.2.0.apk?download=Fasolya.apk";

test("a browser is offered the app; the app itself only a newer one", () => {
  assert.equal(androidList(CLOUD), "https://cloud.test/storage/v1/object/public/releases/android.json");
  assert.deepEqual(androidOffer(LIST, CLOUD, null), { href: HREF, update: false });
  for (const old of ["1.1.9", "0.9.99", "1.1.10"]) assert.deepEqual(androidOffer(LIST, CLOUD, old), { href: HREF, update: true }, old);
  for (const same of ["1.2.0", "1.2.1", "1.10.0", "2.0.0", "x"]) assert.equal(androidOffer(LIST, CLOUD, same), null, same);
  // a version typed with a zero in front is the same number: its last part still decides
  const zero = { ...LIST, version: "1.02.1", name: "Fasolya-Android-1.02.1.apk" };
  assert.equal(androidOffer(zero, CLOUD, "1.2.0")?.update, true);
  assert.equal(androidOffer(zero, CLOUD, "1.2.1"), null);
  assert.equal(androidOffer(zero, CLOUD, "1.2.2"), null);
});

test("a list that is not the workflow's gives no link", () => {
  for (const bad of [null, undefined, [], "x", {}, { ...LIST, version: "1.2" }, { ...LIST, version: 1 }, { ...LIST, name: "../../x.apk" }, { ...LIST, name: "https://evil.com/x.apk" },
    { ...LIST, name: "Setup.exe" }, { ...LIST, name: null }, { statusCode: "404", error: "not_found", message: "Object not found" }]) {
    assert.equal(androidOffer(bad, CLOUD, null), null, JSON.stringify(bad));
  }
});

test("which device is an Android one, and which page is shown in our app", () => {
  const chrome = "Mozilla/5.0 (Linux; Android 14; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36";
  const tablet = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36";
  assert.ok(isAndroid({ ua: chrome, touchPoints: 5 }));
  assert.ok(isAndroid({ ua: tablet, touchPoints: 10 }), "a big Android tablet's Chrome calls itself Linux");
  assert.ok(!isAndroid({ ua: tablet, touchPoints: 0 }), "a Linux computer");
  assert.ok(!isAndroid({ ua: "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X)", touchPoints: 5 }));
  assert.equal(androidAppVersion(`${chrome} FasolyaAndroid/1.2.0`), "1.2.0");
  assert.equal(androidAppVersion(chrome), null);
  assert.equal(androidAppVersion("x FasolyaAndroid/evil"), null);
});

test("asking: the published app, nothing when it cannot be read, and no answer once the page is gone", async (c) => {
  const ask = (reply: () => Promise<Response>, cloud: string | undefined = CLOUD) => new Promise((done) => {
    c.mock.method(globalThis, "fetch", reply);
    askAndroidApp(cloud, null, done);
  });
  assert.deepEqual(await ask(async () => Response.json(LIST)), { href: HREF, update: false });
  assert.equal(await ask(async () => new Response("no such file", { status: 400 })), null);
  assert.equal(await ask(async () => new Response("<html>", { status: 200 })), null, "not a list at all");
  assert.equal(await ask(async () => { throw new TypeError("no internet"); }), null);
  assert.equal(await ask(async () => Response.json(LIST), ""), null, "a build with no cloud address");
  let told = false;
  c.mock.method(globalThis, "fetch", async () => Response.json(LIST));
  askAndroidApp(CLOUD, null, () => { told = true; })();
  await new Promise((r) => setTimeout(r, 20));
  assert.equal(told, false);
});
