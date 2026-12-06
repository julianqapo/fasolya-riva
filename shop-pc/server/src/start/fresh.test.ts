// shop-pc/server/src/start/fresh.test.ts — guard for fresh.ts and the installer's first run: every database the shop PC creates holds
// Arabic, Kurdish and Syriac (UTF8, from template0), never the system's default. Why: "Start again" made its new database with the
// PC's default encoding; on a Windows PC whose default is not UTF8, the copy from the cloud failed on the first Arabic dish name.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const here = new URL("../", import.meta.url).pathname;   // the whole program, every folder
const files = [
  ...readdirSync(here, { recursive: true, encoding: "utf8" }).filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts")).map((f) => join(here, f)),
  ...readdirSync(join(here, "../../installer")).filter((f) => f.endsWith(".ts")).map((f) => join(here, "../../installer", f)),
];

test("every database the shop PC creates is UTF8, from template0", () => {
  let seen = 0;
  for (const f of files) {
    for (const line of readFileSync(f, "utf8").split("\n").filter((l) => /CREATE DATABASE/i.test(l) && !l.trim().startsWith("//"))) {
      seen++;
      assert.match(line, /ENCODING 'UTF8'.*TEMPLATE template0/, `${f}: ${line.trim()}`);
    }
  }
  assert.ok(seen >= 2, "found the installer's and Start again's");
});
