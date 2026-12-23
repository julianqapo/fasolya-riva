// scripts/android-app.test.ts — the Android staff app (apps/staff-android) and what it leans on elsewhere stay the same (docs/staff-android/README.md).
// Its own tests are Java and run in .github/workflows/android.yml; this one needs no Java, so every commit runs it. It checks the places where a
// change on one side would break the other in silence: the names the shop PC announces, the messages on the Wi-Fi, the app's name in
// the browser's own, the colours, the logo and the words.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { readFileSync } from "node:fs";
import light from "../apps/staff/themes/restaurant/light.ts";
import dark from "../apps/staff/themes/restaurant/dark.ts";
import { androidAppVersion } from "../shared/ui/install.ts";
import { nextAndroid } from "./release/publish-android.ts";
import { messageFor, type Language } from "../cloud/functions/push-sender/message.ts";

const read = (p: string) => readFileSync(new URL(`../${p}`, import.meta.url));
const text = (p: string) => read(p).toString("utf8");
const APP = "apps/staff-android/app/src/main/", JAVA = `${APP}java/com/fasolya/staff/`;

test("the shop PC's own library reads the app's question, and the app's test reads the library's own answer", () => {
  // the library the shop PC announces with, from its own place: never from how npm laid out the folders
  const pc = createRequire(new URL("../shop-pc/server/package.json", import.meta.url));
  const dns = createRequire(pc.resolve("multicast-dns"))("dns-packet") as { decode: (b: Buffer) => { questions: { name: string; type: string; class: string }[] }; encode: (p: object) => Buffer };
  const java = text("apps/staff-android/app/src/test/java/com/fasolya/staff/MdnsNameTest.java");
  const question = /assertEquals\("([0-9a-f ]+)"\.replace\(" ", ""\),\s*hex\(MdnsName\.question/.exec(java)![1].replaceAll(" ", "");
  const asked = dns.decode(Buffer.from(question, "hex")).questions;
  assert.deepEqual(asked.map((q) => [q.name, q.type, q.class]), [["riva-fasolya.local", "A", "IN"]]);
  const answer = /String ANSWER = "([0-9a-f ]+)"/.exec(java)![1].replaceAll(" ", "");
  assert.equal(dns.encode({ type: "response", id: 0, flags: 0x400, answers: [{ name: "riva-fasolya.local", type: "A", ttl: 120, data: "192.168.1.20" }] }).toString("hex"), answer);
});

test("the names the PC announces are the names the app asks for", () => {
  const pc = text("shop-pc/server/src/network/emergency.ts"), app = text(`${JAVA}MdnsName.java`);
  assert.match(pc, /for \(let n = 1; n < 10; n\+\+\)/);
  assert.match(pc, /n === 1 \? `\$\{opts\.slug\}-fasolya\.local` : `\$\{opts\.slug\}-fasolya-\$\{n\}\.local`/);
  assert.match(app, /all\.add\(slug \+ "-fasolya\.local"\);\s*for \(int n = 2; n <= 9; n\+\+\) all\.add\(slug \+ "-fasolya-" \+ n \+ "\.local"\);/);
  // the certificate's name, and the database's rule for a link name
  assert.match(text("shop-pc/server/src/network/https.ts"), /`\$\{opts\.slug\}\.local\.fasolya\.com`/);
  assert.match(text(`${JAVA}LinkName.java`), /return name \+ "\.local\.fasolya\.com";/);
  assert.ok(text("sql/tables/business.sql").includes("'^[a-z][a-z0-9-]{1,38}[a-z0-9]$'"));
  assert.ok(text(`${JAVA}LinkName.java`).includes('"[a-z][a-z0-9-]{1,38}[a-z0-9]"'));
});

test("the staff app knows it is in the Android app", () => {
  const said = /getUserAgentString\(\) \+ "([^"]+)" \+ BuildConfig\.VERSION_NAME/.exec(text(`${JAVA}MainActivity.java`))![1];
  assert.equal(androidAppVersion(`Mozilla/5.0 (Linux; Android 14; wv) Chrome/143.0 Safari/537.36${said}1.0.0`), "1.0.0");
});

test("nothing unencrypted, and no certificate a person added", () => {
  const rules = text(`${APP}res/xml/network_security_config.xml`);
  assert.match(rules, /<base-config cleartextTrafficPermitted="false">/);
  assert.ok(!/src="user"|cleartextTrafficPermitted="true"|debug-overrides/.test(rules));
  const app = text(`${JAVA}MainActivity.java`);
  assert.ok(!/\.proceed\(\)/.test(app), "a wrong certificate is never let through");
  assert.match(text(`${JAVA}ShopFinder.java`), /setEndpointIdentificationAlgorithm\("HTTPS"\)/);
});

test("the first screen: every word in every language, the staff app's own colours, Fasolya's logo", () => {
  const words = new Function(`${text(`${APP}assets/start/words.js`)}; return WORDS;`)() as Record<string, Record<string, string>>;
  assert.deepEqual(Object.keys(words), ["en", "ar", "ku", "syr"]);
  const used = new Set([...text(`${APP}assets/start/start.js`).matchAll(/(?<![A-Za-z])t\("([a-z.]+)"\)/g)].map((m) => m[1]));
  for (const [l, w] of Object.entries(words)) {
    assert.deepEqual(Object.keys(w), Object.keys(words.en), l);
    for (const k of used) assert.ok(w[k], `${l}: ${k}`);
    for (const [k, v] of Object.entries(w)) assert.ok(v.trim() && v.length <= 140, `${l}: ${k}`);
    // where the staff app says the same thing, the same words
    const app = JSON.parse(text(`shared/ui/i18n/${l}.json`)) as Record<string, string>;
    for (const [ours, theirs] of [["unreachable.title", "emergency.unreachable.title"], ["unreachable.1", "emergency.check_pc"], ["retrying", "emergency.retrying"], ["other", "emergency.other_shop"]]) {
      assert.equal(w[ours], app[theirs], `${l}: ${ours}`);
    }
  }
  const css = text(`${APP}assets/start/start.css`), [day, night] = css.split("@media (prefers-color-scheme: dark)");
  for (const [part, theme] of [[day, light], [night, dark]] as const) {
    for (const [, name, color] of part.matchAll(/--([a-z-]+): (#[0-9A-F]{6});/g)) assert.equal(color, (theme.tokens as Record<string, string>)[name], `${theme.id}: ${name}`);
  }
  assert.ok(read(`${APP}assets/start/logo.svg`).equals(read("apps/staff/public/brand/icon.svg")), "copy apps/staff/public/brand/icon.svg again");
  assert.ok(read(`${APP}res/drawable-nodpi/icon_front.png`).equals(read("apps/staff/public/brand/icon-maskable-512.png")), "copy apps/staff/public/brand/icon-maskable-512.png again");
});

test("the alerts say what a push says, in every language", () => {
  const java = text(`${JAVA}AlertWords.java`);
  const languages = [.../LANGUAGES = Arrays\.asList\(([^)]*)\)/.exec(java)![1].matchAll(/"(\w+)"/g)].map((m) => m[1]) as Language[];
  assert.deepEqual([...languages].sort(), ["ar", "en", "ku", "syr"]);
  const words = Object.fromEntries([...java.matchAll(/static final String\[\] (\w+) = \{([\s\S]*?)\};/g)].map((m) => [m[1], [...m[2].matchAll(/"([^"]*)"/g)].map((w) => w[1])]));
  for (const [name, w] of Object.entries(words)) assert.ok(w.length === 4 && w.every((s) => s.trim() && s.length <= 60), name);
  languages.forEach((l, i) => {
    for (const [type, name] of [["takeaway", "TAKEAWAY"], ["delivery", "DELIVERY"], ["on_site", "ON_SITE"]] as const) {
      const order = messageFor("online_order", "staff", { order_type: type, lines: 3 }, l), ready = messageFor("order_done", "staff", { order_type: type, bill: 412 }, l);
      assert.deepEqual([words.NEW_ORDER[i], `${words[name][i]} · ${words.DISHES[i].replace("{n}", "3")}`], [order.title, order.body], `${l} ${type}`);
      assert.deepEqual([words.READY[i], words.READY_BODY[i].replace("{bill}", "412").replace("{type}", words[name][i])], [ready.title, ready.body], `${l} ${type}`);
    }
  });
  assert.equal(/ORDERS_PAGE = "([^"]+)"/.exec(text(`${JAVA}MainActivity.java`))![1], messageFor("online_order", "staff", { order_type: "takeaway", lines: 1 }, "en").url);
});

test("the alerts ask the shop PC for what it has, in the words it speaks", () => {
  const watch = text(`${JAVA}OrderWatch.java`), line = text(`${JAVA}LiveLine.java`), live = text("shop-pc/server/src/tablets/live.ts");
  assert.ok(line.includes("/realtime/v1/websocket?vsn=2.0.0") && live.includes('"/realtime/v1/websocket"') && live.includes('reason: "LOGIN_AGAIN"') && line.includes('"LOGIN_AGAIN".equals'));
  for (const table of [/WAITING = "(\w+)"/, /STEPS = "(\w+)"/].map((r) => r.exec(watch)![1])) assert.ok(text(`sql/tables/${table}.sql`), table);
  const waiting = text("sql/tables/reservation_order_pending.sql");
  for (const column of ["order_group", "order_type", "status", "is_gift_wish"]) assert.ok(new RegExp(`^  ${column}\\s`, "m").test(waiting) && watch.includes(column), column);
  const list = text("sql/rpc/list_app_orders.sql");
  for (const input of ["p_sort", "p_descending", "p_offset"]) assert.ok(list.includes(`${input} `) && watch.includes(input), input);
  // the shop PC closes a connection it has not heard for 90 seconds: the app says "I'm here" well before
  const beat = Number(/beat = ([\d_]+)/.exec(watch)![1].replaceAll("_", ""));
  const silent = Number(/SILENT_LOOKS = (\d+)/.exec(live)![1]) * Number(/LOOK_MS = ([\d_]+)/.exec(live)![1].replaceAll("_", ""));
  assert.ok(beat * 3 <= silent, `${beat} ms`);
});

test("the page and the app mean the same wishes, and the alert's small icon is the logo's shape", () => {
  const page = text("shared/services/android-push.ts"), app = text(`${JAVA}MainActivity.java`);
  const asked = new Set([...page.matchAll(/ask\("(\w+)"/g)].map((m) => m[1]));
  assert.deepEqual([...asked].sort(), ["follow", "off", "on", "pause", "settings", "state"]);
  for (const want of asked) if (want !== "state") assert.ok(app.includes(`case "${want}":`), want);
  assert.ok(app.includes('case "alerts": alerts(m, reply)') && app.includes('BRIDGE = "fasolyaApp"') && text("apps/staff/services.container.ts").includes("fasolyaApp"));
  const badge = [...text("shared/ui/brand/brand-badge.svg").matchAll(/<path d="([^"]+)" transform="translate\((\S+) (\S+)\)( rotate\(90\))? scale\((\S+) (\S+)\)"/g)].map((m) => [m[1], m[2], m[3], m[4] ? "90" : "0", m[5], m[6]]);
  const icon = [...text(`${APP}res/drawable/alert.xml`).matchAll(/<group android:translateX="(\S+)" android:translateY="(\S+)"(?: android:rotation="(\d+)")? android:scaleX="(\S+)" android:scaleY="(\S+)"><path android:fillColor="#FFFFFF" android:pathData="([^"]+)"/g)]
    .map((m) => [m[6], m[1], m[2], m[3] ?? "0", m[4], m[5]]);
  assert.equal(icon.length, 4);
  assert.deepEqual(icon, badge);
});

test("publishing: a higher version only, a real app file only", () => {
  const apk = Buffer.concat([Buffer.from("PK"), Buffer.alloc(2000)]);
  const first = nextAndroid(null, "1.0.0", apk, "2026-12-22");
  assert.equal(first.name, "Fasolya-Android-1.0.0.apk");
  assert.equal(nextAndroid(first, "1.0.1", apk, "2026-12-23").version, "1.0.1");
  assert.equal(nextAndroid({ ...first, version: "1.9.0" }, "1.10.0", apk, "2026-12-23").version, "1.10.0");
  for (const v of ["1.0.0", "0.9.9", "1.0", "1.0.100", "v1.0.1", ""]) assert.throws(() => nextAndroid(first, v, apk, "2026-12-23"), undefined, v);
  assert.throws(() => nextAndroid(null, "1.0.0", Buffer.from("<html>"), "2026-12-22"));
});
