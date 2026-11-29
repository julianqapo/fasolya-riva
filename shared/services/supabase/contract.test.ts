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

// COST READ RULE (sql/rpc/read_costs.sql): no login may read the cost and profit columns from their tables; a screen reads
// the rows, then asks read_costs for those ids. A select of one of them fails on the real database (column privilege), so
// it is caught here, in every adapter, at the top level and inside an embedded table.
const HIDDEN: Record<string, string[]> = {
  product_finish: ["cost", "cost_base", "total_cost"], reservation_order: ["price_buy"], reservation: ["profit", "final_profit"],
};
for (const file of files) {
  const src = readFileSync(file, "utf8");
  test(`${file}: never selects a cost or profit column (COST READ RULE)`, () => {
    for (const m of src.matchAll(/\.from\("(\w+)"\)\s*\.select\(\s*((?:"[^"]*"\s*\+?\s*)+)/g)) {
      const list = [...m[2].matchAll(/"([^"]*)"/g)].map((x) => x[1]).join("");
      for (const [table, cols] of Object.entries(HIDDEN)) {
        // the columns of this table: the top level when it is the one read, and every embed of it (alias:table!fk(...))
        const parts = [m[1] === table ? list.replace(/\([^()]*\)/g, "") : "",
          ...[...list.matchAll(new RegExp(`${table}(?:![\\w]+)?\\(([^()]*)\\)`, "g"))].map((x) => x[1])];
        for (const part of parts)
          for (const c of part.split(",").map((x) => x.trim()))
            assert.ok(!cols.includes(c), `${file}: reads ${table}.${c} directly; use read_costs`);
      }
    }
  });
}

// CUSTOMER NAME READ RULE (0054): logins may read only some customer columns (never the name or email); any other one
// fails on the real database with "permission denied for table customer", and the whole screen with it. Example: the App
// orders page read customer.name, so every tablet showed "Something went wrong" as soon as one order waited. The allowed
// list is read from the latest migration that grants it, so a column added there is allowed here at once.
const grant = globSync("sql/migrations/*.sql").sort().map((f) => readFileSync(f, "utf8")
  .match(/GRANT SELECT \(([^)]*)\) ON public\.customer TO authenticated/)).filter(Boolean).pop();
const CUSTOMER_READ = new Set(grant![1].split(",").map((x) => x.trim()));
test("the customer columns logins may read are found", () => {
  assert.ok(CUSTOMER_READ.has("nickname") && !CUSTOMER_READ.has("name") && !CUSTOMER_READ.has("email"));
});
for (const file of files) {
  const src = readFileSync(file, "utf8");
  test(`${file}: reads only the customer columns logins may read (CUSTOMER NAME READ RULE)`, () => {
    for (const m of src.matchAll(/\.from\("(\w+)"\)\s*\.select\(\s*((?:"[^"]*"\s*\+?\s*)+)/g)) {
      const list = [...m[2].matchAll(/"([^"]*)"/g)].map((x) => x[1]).join("");
      // the top level when customer is the table read, and every embed of it (alias:customer!fk(...))
      const parts = [m[1] === "customer" ? list.replace(/\([^()]*\)/g, "") : "",
        ...[...list.matchAll(/(?<![\w])customer(?:![\w]+)?\(([^()]*)\)/g)].map((x) => x[1])];
      for (const part of parts)
        for (const c of part.split(",").map((x) => x.trim()).filter((x) => x && !x.includes(":")))
          assert.ok(CUSTOMER_READ.has(c), `${file}: reads customer.${c}, which logins may not read (0054)`);
    }
  });
}
