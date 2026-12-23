// shared/services/android-push.test.ts — the notifications switch inside Fasolya's Android app (android-push.ts): what it asks of the app, and that the app
// gets a login only when it should. The stand-in is the app's own side of the bridge (a device a test cannot reach; MainActivity.java: alerts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { androidPush, type AndroidBridge } from "./android-push.ts";
import { DbError, errorCode } from "./errors.ts";

type Wish = { do: string; id: number; want: string; token?: string; language?: string };
function phone(answer: "on" | "off" | "blocked" | null) {
  const wishes: Wish[] = [];
  let heard: (e: { data: unknown }) => void = () => undefined;
  const app: AndroidBridge = {
    addEventListener: (_, f) => { heard = f; },
    postMessage: (m) => {
      const w = JSON.parse(m) as Wish;
      wishes.push(w);
      heard({ data: "not JSON" }); heard({ data: JSON.stringify({ alerts: "on", id: w.id + 100 }) }); heard({ data: JSON.stringify({ alerts: "strange", id: w.id }) });
      if (answer) setTimeout(() => heard({ data: JSON.stringify({ alerts: answer, id: w.id }) }), 1);
    },
  };
  return { app, wishes };
}
const code = async (p: Promise<unknown>) => p.then(() => null, errorCode);
const yes = async () => undefined, no = async () => { throw new DbError("NO_PERMISSION"); };

test("turned on: the app gets this device's login and language; a no in Android is said", async () => {
  const p = phone("on"), push = androidPush(p.app, () => "a.b.c", yes);
  assert.equal(await push.state(), "on");
  await push.turnOn("ar");
  assert.deepEqual(p.wishes.map(({ id: _, ...w }) => w), [{ do: "alerts", want: "state" }, { do: "alerts", want: "on", token: "a.b.c", language: "ar" }]);
  const said = phone("blocked");
  assert.equal(await code(androidPush(said.app, () => "a.b.c", yes).turnOn("en")), "PUSH_BLOCKED");
});

test("no login of this device, or app orders are not theirs: refused, and the app hears nothing of it", async () => {
  const p = phone("on");
  assert.equal(await code(androidPush(p.app, () => null, yes).turnOn("en")), "PUSH_STAFF_LOGIN");
  assert.equal(await code(androidPush(p.app, () => "a.b.c", no).turnOn("en")), "NO_PERMISSION");
  assert.deepEqual(p.wishes, []);
});

test("the next person signed in: it follows them, or stops when app orders are not theirs; signed out it stops", async () => {
  const p = phone("on");
  await androidPush(p.app, () => "a.b.c", yes).refresh("ku");
  await androidPush(p.app, () => "a.b.c", async () => { throw new DbError("OFFLINE"); }).refresh("ku");
  await androidPush(p.app, () => "a.b.c", no).refresh("ku");
  await androidPush(p.app, () => null, yes).forget();
  await androidPush(p.app, () => "a.b.c", yes).turnOff();
  await androidPush(p.app, () => "a.b.c", yes).openSettings!("en");
  assert.deepEqual(p.wishes.map((w) => [w.want, w.token]), [["follow", "a.b.c"], ["follow", "a.b.c"], ["pause", undefined], ["pause", undefined], ["off", undefined], ["settings", "a.b.c"]]);
});

test("an app that does not answer never holds anyone up", async () => {
  const p = phone(null), push = androidPush(p.app, () => "a.b.c", yes, 20);
  assert.equal(await code(push.state()), "TIMEOUT");
  assert.equal(await code(push.forget()), null, "signing out goes on");
});
