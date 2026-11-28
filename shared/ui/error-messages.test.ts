// shared/ui/error-messages.test.ts — CLEAR ERRORS (CLAUDE.md section 9): every error code the app can receive has a
// message of its own, in every language. Reads the code itself:
//   - the codes the services and cloud functions can answer: new DbError("X") in shared/services, and code: "X" in
//     cloud/functions;
//   - the codes each page handles: the KNOWN list in its <page>.logic.ts, each shown as t("error.X").
// Fails when a page handles a code without words for it (page or shared i18n, all four languages), or when a code the
// services can answer is handled by no page and has no shared message (it would only ever show "Something went wrong").
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";
import { dirname } from "node:path";
import { LANGUAGES } from "./i18n.ts";

const words = (dir: string, lang: string): Record<string, string> => {
  try { return JSON.parse(readFileSync(`${dir}/i18n/${lang}.json`, "utf8")); } catch { return {}; }
};
const SHARED = Object.fromEntries(Object.keys(LANGUAGES).map((l) => [l, words("shared/ui", l)]));

const serviceCodes = new Set<string>();
for (const f of globSync("shared/services/**/*.ts").filter((f) => !f.endsWith(".test.ts") && !f.includes("/mock/")))
  for (const m of readFileSync(f, "utf8").matchAll(/new DbError\("([A-Z_]+)"/g)) serviceCodes.add(m[1]);
for (const f of globSync("cloud/functions/**/*.ts").filter((f) => !f.endsWith(".test.ts")))
  for (const m of readFileSync(f, "utf8").matchAll(/code: "([A-Z_]+)"/g)) serviceCodes.add(m[1]);

const pages = globSync("apps/*/app/**/*.logic.ts").map((f) => {
  const known = readFileSync(f, "utf8").match(/const KNOWN = \[([^\]]*)\]/);
  return { file: f, dir: dirname(f), codes: known ? [...known[1].matchAll(/"([A-Z_]+)"/g)].map((m) => m[1]) : [] };
});

test("the codes are found", () => {
  assert.ok(serviceCodes.has("WRONG_CODE") && serviceCodes.has("LOGIN_UNAVAILABLE"));
  assert.ok(pages.some((p) => p.codes.includes("EMAIL_LIMIT")));
});

for (const p of pages.filter((x) => x.codes.length)) {
  test(`${p.dir}: every error it handles has its words in every language`, () => {
    for (const lang of Object.keys(LANGUAGES)) {
      // a customer page also speaks with the customer app's own words (apps/customer/app/i18n, added by withFrame)
      const page = { ...(p.dir.startsWith("apps/customer/") ? words("apps/customer/app", lang) : {}), ...words(p.dir, lang) };
      for (const code of p.codes)
        assert.ok(`error.${code}` in page || `error.${code}` in SHARED[lang], `${p.file}: "error.${code}" has no ${lang} text`);
    }
  });
}

test("every code the services and cloud functions answer has a message somewhere", () => {
  const handled = new Set(pages.flatMap((p) => p.codes));
  const missing = [...serviceCodes].filter((c) => c !== "UNKNOWN" && !handled.has(c) && !(`error.${c}` in SHARED.en));
  assert.deepEqual(missing, [], `no page handles and no shared message explains: ${missing.join(", ")}`);
});
