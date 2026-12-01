// shared/ui/shell-words.test.ts — guard: a page's own words never rename the words the shared shell draws. Every page
// speaks with its own dictionary on top of the shared one, so a page key with the same name wins on that page. Example
// (2026-12-01): Corrections had "more" = "One more" (for its + button), and on Corrections the phone's More tab read
// "One more". Every key the shells draw (AppShell, the staff shell) is found by itself, so a new one is covered.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";

const shells = ["shared/ui/components/AppShell.tsx", "apps/staff/app/staff-shell.tsx"];
const shellKeys = new Set(shells.flatMap((f) => [...readFileSync(f, "utf8").matchAll(/\bt\("([\w.]+)"/g)].map((m) => m[1])));

test("the shells' own words are found", () => assert.ok(shellKeys.has("more") && shellKeys.size >= 5));

test("no page dictionary gives a word the shell draws other wording", () => {
  const clashes = globSync("apps/staff/app/**/i18n/*.json").flatMap((f) => {
    const lang = f.split("/").pop()!.replace(".json", "");
    const shared = JSON.parse(readFileSync(`shared/ui/i18n/${lang}.json`, "utf8")) as Record<string, string>;
    const page = JSON.parse(readFileSync(f, "utf8")) as Record<string, string>;
    return Object.keys(page).filter((k) => shellKeys.has(k) && page[k] !== shared[k]).map((k) => `${f}: "${k}" = "${page[k]}"`);
  });
  assert.deepEqual(clashes, [], "rename the page's key (e.g. more_one), so the shell keeps its own word");
});
