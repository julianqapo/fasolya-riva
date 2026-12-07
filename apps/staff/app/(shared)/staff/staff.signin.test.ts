// apps/staff/app/(shared)/staff/staff.signin.test.ts — the owner can tell a person what to type at sign-in (owner, 2026-12-06):
// the Staff page shows the business's link name with their username, and Settings shows the link name and the customers'
// link. Each language must keep the link name in its sentence, or the hint says "the link name" with no name in it.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const words = (page: string, lang: string) => JSON.parse(readFileSync(`apps/staff/app/(shared)/${page}/i18n/${lang}.json`, "utf8"));

test("every language's sign-in hint names the link name", () => {
  for (const lang of ["en", "ar", "syr", "ku"]) assert.match(words("staff", lang).signs_in_hint, /\{slug\}/, lang);
});
test("the Staff page and Settings read the link name from the login, never from a typed value", () => {
  assert.match(readFileSync("apps/staff/app/(shared)/staff/staff.logic.ts", "utf8"), /slug: session\?\.business\.slug \?\? null/);
  assert.match(readFileSync("apps/staff/app/(shared)/settings/settings.logic.ts", "utf8"), /const slug = session\?\.business\.slug \?\? null/);
});
