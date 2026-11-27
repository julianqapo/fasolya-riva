// shared/services/supabase/contract.test.ts — the API contract: every database function the cloud services call exists
// in sql/rpc with every input name the service sends, and every column a service reads exists in its sql/tables file.
// Why: these calls are strings the type check cannot see; a typo ("p_id_bill" for "p_id_reservation", "item_lef") would
// only fail on a live database, in front of a waiter. Finds every service file by itself.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync, existsSync } from "node:fs";

/** Each function's input names, from its CREATE FUNCTION line in sql/rpc (the source of truth). */
const inputs = new Map<string, Set<string>>();
for (const f of globSync("sql/rpc/*.sql")) {
  const m = readFileSync(f, "utf8").match(/CREATE FUNCTION public\.(\w+)\(([\s\S]*?)\)\s*RETURNS/);
  if (m) inputs.set(m[1], new Set([...m[2].matchAll(/\b(p_\w+)\s/g)].map((x) => x[1])));
}
const columns = (table: string) => {
  const f = `sql/tables/${table}.sql`;
  if (!existsSync(f)) return null;
  const body = readFileSync(f, "utf8").split(/^CREATE TABLE/m)[1] ?? "";
  return new Set([...body.matchAll(/^ {2}([a-z_]+) +[a-z]/gm)].map((x) => x[1]));
};

const files = globSync("shared/services/supabase/*.ts").filter((f) => !f.endsWith(".test.ts"));

test("the contract finds the calls", () => {
  assert.ok(inputs.has("send_order") && inputs.get("send_order")!.has("p_lines"));
  assert.ok(files.length >= 4);
});

for (const file of files) {
  const src = readFileSync(file, "utf8");
  test(`${file}: every database function and input it sends exists in sql/rpc`, () => {
    // call("fn", { p_a: …, p_b: … }) and client.rpc("fn", { … })
    for (const m of src.matchAll(/(?:\bcall|\.rpc)\(\s*"(\w+)"\s*,\s*\{([^}]*)\}/g)) {
      const fn = m[1];
      assert.ok(inputs.has(fn), `${file}: "${fn}" is not a function in sql/rpc`);
      for (const k of m[2].matchAll(/\b(p_\w+)\s*:/g))
        assert.ok(inputs.get(fn)!.has(k[1]), `${file}: ${fn} has no input "${k[1]}"`);
    }
  });
  test(`${file}: every column it reads exists in its table`, () => {
    // .from("table").select("a, b, alias:other!fk(c)") — the plain top-level columns are checked
    for (const m of src.matchAll(/\.from\("(\w+)"\)\s*\.select\(\s*((?:"[^"]*"\s*\+?\s*)+)/g)) {
      const cols = columns(m[1]);
      assert.ok(cols, `${file}: no sql/tables/${m[1]}.sql`);
      const list = [...m[2].matchAll(/"([^"]*)"/g)].map((x) => x[1]).join("");
      let depth = 0, cur = "";
      const top: string[] = [];
      for (const ch of list) {
        if (ch === "(") depth++;
        if (ch === ")") depth--;
        if (ch === "," && depth === 0) { top.push(cur.trim()); cur = ""; } else cur += ch;
      }
      top.push(cur.trim());
      for (const c of top.filter((c) => c && !c.includes("(") && !c.includes(":")))
        assert.ok(cols!.has(c), `${file}: ${m[1]} has no column "${c}"`);
    }
  });
}
