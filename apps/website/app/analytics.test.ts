// apps/website/app/analytics.test.ts — Google Analytics on fasolya.com (analytics.ts) counts only on the live address,
// never uses a visit for ads, and asks no cookie of a visitor where the law wants a yes first. The script is run against
// a stand-in for the browser's window (the one thing a test cannot reach; it holds no business data).
import { test } from "node:test";
import assert from "node:assert/strict";
import { analyticsScript, ASK_FIRST } from "./analytics.ts";

/** Runs the <head> script as a browser on `host` would, and returns what it left: Google's queue and the tag it added. */
function runOn(host: string, script: string) {
  const window: { dataLayer?: unknown[][] } = {};
  const added: { async?: boolean; src?: string }[] = [];
  const document = { createElement: () => ({}), head: { appendChild: (el: { src?: string }) => added.push(el) } };
  new Function("window", "location", "document", script)(window, { hostname: host }, document);
  return { queue: (window.dataLayer ?? []).map((args) => Array.from(args)), added };
}

test("no ID: the page carries no script at all", () => {
  assert.equal(analyticsScript(""), "");
});

test("on this computer or a Vercel preview, nothing is counted and nothing is loaded", () => {
  for (const host of ["localhost", "fasolya-website-git-main.vercel.app", "www.fasolya.com", "go.fasolya.com"]) {
    const { queue, added } = runOn(host, analyticsScript("G-TEST123"));
    assert.deepEqual(queue, [], host);
    assert.deepEqual(added, [], host);
  }
});

test("on fasolya.com: ads never, the ask-first countries without a cookie, then the tag loads async", () => {
  const { queue, added } = runOn("fasolya.com", analyticsScript("G-TEST123"));
  const [noAds, askFirst, , config] = queue;
  assert.deepEqual(noAds, ["consent", "default", { ad_storage: "denied", ad_user_data: "denied", ad_personalization: "denied" }]);
  assert.deepEqual(askFirst, ["consent", "default", { analytics_storage: "denied", region: ASK_FIRST }]);
  assert.ok(ASK_FIRST.includes("DE") && ASK_FIRST.includes("GB") && !ASK_FIRST.includes("IQ"), "Germany and the UK ask first, Iraq does not");
  assert.deepEqual(config, ["config", "G-TEST123"]);
  assert.equal(added.length, 1);
  assert.equal(added[0].async, true);
  assert.equal(added[0].src, "https://www.googletagmanager.com/gtag/js?id=G-TEST123");
});

test("an ID cannot break out of the script", () => {
  const { added } = runOn("fasolya.com", analyticsScript('G-X");alert(1);("'));
  assert.equal(added[0].src, "https://www.googletagmanager.com/gtag/js?id=" + encodeURIComponent('G-X");alert(1);("'));
});
