// shared/ui/boot.test.ts — the first-frame script and the breakpoints (CLAUDE.md section 6).
import { test } from "node:test";
import assert from "node:assert/strict";
import { runInNewContext } from "node:vm";
import { bootScript, STORAGE } from "./boot.ts";
import { deviceLanguage } from "./i18n.ts";
import { layoutClassFor } from "./layout-class.ts";
import restaurant from "../../apps/staff/themes/restaurant/index.ts";

function boot(stored: Record<string, string>, deviceDark: boolean, fixed?: "en" | "ar", languages?: string[]) {
  const attrs: Record<string, string> = {};
  const html = { lang: "", dir: "", setAttribute(k: string, v: string) { attrs[k] = v; } };
  runInNewContext(bootScript(restaurant, fixed), {
    document: { documentElement: html },
    localStorage: { getItem: (k: string) => stored[k] ?? null },
    matchMedia: () => ({ matches: deviceDark }),
    ...(languages ? { navigator: { languages } } : {}),
    JSON,
  });
  return { theme: attrs["data-theme"], lang: html.lang, dir: html.dir, ...("data-reduce-motion" in attrs ? { reduce: true } : {}) };
}

test("nothing remembered: Automatic and Arabic, right to left", () => {
  assert.deepEqual(boot({}, false), { theme: "light", lang: "ar", dir: "rtl" });
  assert.equal(boot({}, true).theme, "dark");
});
test("the remembered theme and language are drawn first", () => {
  assert.deepEqual(boot({ [STORAGE.appearance]: '{"theme":"light"}', [STORAGE.language]: "en" }, true),
    { theme: "light", lang: "en", dir: "ltr" });
});
test("a removed theme, a broken memory or an unknown language fall back safely", () => {
  assert.equal(boot({ [STORAGE.appearance]: '{"theme":"sapphire-champagne"}' }, false).theme, "light");
  // a theme removed on 2026-11-27 (the old Violet) is drawn as Automatic, never as a broken screen
  assert.equal(boot({ [STORAGE.appearance]: '{"theme":"violet"}' }, true).theme, "dark");
  assert.equal(boot({ [STORAGE.appearance]: "{broken" }, false).theme, "light");
  assert.equal(boot({ [STORAGE.language]: "fr" }, false).lang, "ar");
});
test("a page whose address names its language draws it, whatever the browser remembers", () => {
  // fasolya.com/en/ read by someone who chose Arabic before: still English, left to right (the address is the language)
  assert.deepEqual(boot({ [STORAGE.language]: "ar" }, false, "en"), { theme: "light", lang: "en", dir: "ltr" });
  assert.deepEqual(boot({ [STORAGE.language]: "en" }, false, "ar"), { theme: "light", lang: "ar", dir: "rtl" });
});
test("nothing chosen yet: the device's own language when the app has it, else Arabic (owner, 2026-12-12)", () => {
  assert.deepEqual(boot({}, false, undefined, ["en-CA", "fr-CA"]), { theme: "light", lang: "en", dir: "ltr" });
  assert.equal(boot({}, false, undefined, ["ckb-IQ", "ar"]).lang, "ku", "Kurdish Sorani's code on most phones");
  assert.equal(boot({}, false, undefined, ["fr-FR", "syr"]).lang, "syr", "the first one the app has, in the person's order");
  assert.equal(boot({}, false, undefined, ["fr-FR", "de"]).lang, "ar", "none of ours: Arabic");
  assert.equal(boot({ [STORAGE.language]: "ar" }, false, undefined, ["en-US"]).lang, "ar", "a choice made on this device always wins");
  assert.equal(boot({ [STORAGE.language]: "en" }, false, "ar", ["ku"]).lang, "ar", "an address that names its language wins over both");
  assert.equal(boot({ [STORAGE.reduceMotion]: "1" }, false).reduce, true, "no navigator at all: the rest is still drawn");
  // the app's own pick, after the first frame, is the same as the script's
  for (const tags of [["en-CA"], ["ckb-IQ"], ["KU"], ["syr"], ["fr", "de"], [], ["ar_IQ"]])
    assert.equal(deviceLanguage(tags), boot({}, false, undefined, tags).lang, tags.join(","));
});
test("the device's Reduce animations switch is drawn first too", () => {
  assert.equal(boot({ [STORAGE.reduceMotion]: "1" }, false).reduce, true);
  assert.equal(boot({ [STORAGE.reduceMotion]: "0" }, false).reduce, undefined);
});
test("breakpoints: phone below 768, tablet below 1200, desktop from 1200", () => {
  assert.deepEqual([375, 767, 768, 1199, 1200, 1920].map(layoutClassFor), ["phone", "phone", "tablet", "tablet", "desktop", "desktop"]);
});
