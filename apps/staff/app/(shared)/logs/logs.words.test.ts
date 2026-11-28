// apps/staff/app/(shared)/logs/logs.words.test.ts — guard: every table a database function writes to the change history
// (fn_log) has its own words on this page, in every language, so the owner never reads a raw name such as "product img".
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const here = new URL(".", import.meta.url).pathname;
const root = join(here, "../../../../..");

test("every table the change history can hold has its words, in every language", () => {
  const logged = new Set<string>();
  for (const dir of ["sql/rpc", "sql/triggers"]) {
    for (const f of readdirSync(join(root, dir))) {
      for (const m of readFileSync(join(root, dir, f), "utf8").matchAll(/fn_log\([^,]+,\s*'([a-z_]+)'/g)) logged.add(m[1]);
    }
  }
  assert.ok(logged.size > 10, "the fn_log calls were found");
  const listed = readFileSync(join(here, "logs.sections.tsx"), "utf8").match(/const TABLES = \[([^\]]+)\]/)![1];
  for (const lang of ["en", "ar", "syr", "ku"]) {
    const words = JSON.parse(readFileSync(join(here, "i18n", `${lang}.json`), "utf8"));
    for (const t of logged) {
      assert.ok(listed.includes(`"${t}"`), `${t} is not in TABLES (logs.sections.tsx)`);
      assert.ok(words[`table.${t}`], `${lang}.json has no words for table.${t}`);
    }
  }
});
