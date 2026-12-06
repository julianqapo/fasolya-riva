// shop-pc/server/src/business-types/index.test.ts — each business type's own words (business-types/<type>.ts): the right
// file is chosen by the business's type, every type fills every word, and no other file of the program holds a type's
// words or names a type (CLAUDE.md section 1, Business types: one file per type decides what that type gets).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { BUSINESS_TYPES, ticketWords } from "./index.ts";
import { restaurant } from "./restaurant.ts";

test("a restaurant's tickets get the restaurant's words; a type with no file yet, or none known yet, gets them too", () => {
  assert.equal(ticketWords("restaurant"), restaurant.ticket);
  assert.equal(ticketWords(null), restaurant.ticket, "a PC that does not know its business yet");
  assert.equal(ticketWords("hotel"), restaurant.ticket, "a type not built yet: as before types had files");
  assert.equal(ticketWords("toString"), restaurant.ticket, "a name that is not a type, even one every object has");
  assert.equal(restaurant.ticket.place, "طاولة", "Table, as the tickets always said");
});

test("every type fills every ticket word", () => {
  for (const [name, type] of Object.entries(BUSINESS_TYPES)) {
    for (const [key, word] of Object.entries(type.ticket)) assert.ok(word.trim(), `${name}: ${key} is empty`);
  }
});

// the rule that keeps itself: a type's words written anywhere else would print on every type's tickets
test("GUARD: only business-types/ holds words in Arabic script or names a business type", () => {
  const src = new URL("../", import.meta.url);
  // the one place that names a type outside this folder: the icons before the PC knows its business (tablets/server.ts)
  const ALLOWED = [/serveApp\(deps\.appDir, me\.type \?\? "restaurant"/];
  const bad: string[] = [];
  for (const f of readdirSync(src, { recursive: true, encoding: "utf8" }).filter((x) => x.endsWith(".ts") && !x.endsWith(".test.ts") && !x.startsWith("business-types/"))) {
    readFileSync(new URL(f, src), "utf8").split("\n").forEach((line, i) => {
      if (/^\s*(\/\/|\*|\/\*)/.test(line) || ALLOWED.some((a) => a.test(line))) return;
      if (/[؀-ۿ܀-ݏ]/.test(line)) bad.push(`${f}:${i + 1} words in Arabic script`);
      if (/["'`](restaurant|hotel|clinic|retailer)["'`]/.test(line)) bad.push(`${f}:${i + 1} names a type`);
    });
  }
  assert.deepEqual(bad, [], "put it in business-types/<type>.ts");
});
