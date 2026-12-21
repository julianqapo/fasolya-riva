// cloud/functions/admin-alert-sender/message.test.ts — each admin alert says the right thing in each language, its words are
// the admin app's own, the email carries only the problem and the link, and the email service's answers are read right.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { KIND, NO_BUSINESS, emailFor, emailOutcome, pushFor, type Alert, type Kind } from "./message.ts";

const base: Alert = { id: 1, kind: "critical_error", business: "Riva", slug: "riva", ref: "INVALID_VALUE", times: 500,
  first_at: "2026-12-20T21:10:00Z", email: true, push: true, emails: ["dev@fasolya.com"], devices: [] };

// skipped only while the admin app's words are not in the repo (they come in the admin app's own commit)
const ADMIN_WORDS = new URL("../../../apps/admin/app/i18n/en.json", import.meta.url);
test("the kinds are the admin app's own words, in every language", { skip: !existsSync(ADMIN_WORDS) && "no admin app yet" }, () => {
  for (const l of ["en", "ar", "syr", "ku"] as const) {
    const words = JSON.parse(readFileSync(new URL(`../../../apps/admin/app/i18n/${l}.json`, import.meta.url), "utf8")) as Record<string, string>;
    for (const k of Object.keys(KIND) as Kind[]) assert.equal(KIND[k][l], words[`alert.${k}`], `${k} ${l}`);
    assert.equal(NO_BUSINESS[l], words["alert.everywhere"], `everywhere ${l}`);
  }
});

test("the push: the kind, where, the code and how often; it opens the Alerts page", () => {
  assert.deepEqual(pushFor(base, "en"), { title: "Critical error", body: "Riva · INVALID_VALUE · 500 times", url: "/alerts/" });
  assert.deepEqual(pushFor({ ...base, kind: "backup_missing", business: null, ref: null, times: 1 }, "en"),
    { title: "Backup missing", body: "Not one business", url: "/alerts/" });
  for (const l of ["en", "ar", "syr", "ku"] as const) {
    const m = pushFor(base, l);
    assert.ok(m.title && m.body && !/undefined|\{n\}/.test(m.title + m.body), l);
  }
});

test("the email: English and Arabic, the link, and nothing a business name could inject", () => {
  const m = emailFor({ ...base, business: "<b>Riva</b>" });
  assert.equal(m.subject, "Fasolya: Critical error · <b>Riva</b> · INVALID_VALUE · 500 times");
  assert.ok(m.text.includes("خطأ حرج") && m.text.includes("https://admin.fasolya.com/alerts/"));
  assert.ok(m.html.includes("&lt;b&gt;Riva&lt;/b&gt;") && !m.html.includes("<b>Riva"));
  // the development project's alerts link to its own admin copy
  assert.ok(emailFor(base, "https://admin-dev.fasolya.com").text.includes("https://admin-dev.fasolya.com/alerts/"));
});

test("the email service's answers", () => {
  assert.equal(emailOutcome(200), "sent");
  assert.equal(emailOutcome(429), "later");
  assert.equal(emailOutcome(503), "later");
  assert.equal(emailOutcome(422), "refused");
});
