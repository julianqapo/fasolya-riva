// shop-pc/server/src/tablets/rest.test.ts — the table reads (rest.ts): what the staff app sends becomes the right SQL, and
// anything else, above all a name that is not in the catalog, is refused before it reaches SQL.
import { test } from "node:test";
import assert from "node:assert/strict";
import { buildRead, joinedOverCap, overCap, parseSelect, READ_CAP, RequestError } from "./rest.ts";
import type { Catalog } from "../database/schema.ts";

const catalog: Catalog = {
  columns: new Map([
    ["reservation", new Set(["id", "id_business", "id_place", "total", "is_discharged", "created_at"])],
    ["place", new Set(["id", "id_business", "number", "status"])],
    ["reservation_order", new Set(["id", "id_business", "id_reservation", "quantity", "is_deleted", "parent_order_id"])],
    ["product", new Set(["id", "id_business", "name", "id_menu"])],
    ["menu", new Set(["id", "id_business", "name"])],
  ]),
  foreignKeys: [
    { name: "reservation_place_fkey", from: "reservation", fromCols: ["id_business", "id_place"], to: "place", toCols: ["id_business", "id"] },
    { name: "reservation_order_reservation_fkey", from: "reservation_order", fromCols: ["id_business", "id_reservation"], to: "reservation", toCols: ["id_business", "id"] },
    { name: "product_menu_fkey", from: "product", fromCols: ["id_business", "id_menu"], to: "menu", toCols: ["id_business", "id"] },
  ],
  functions: new Map(),
};
const read = (table: string, qs: string, count = false) => buildRead(catalog, table, new URLSearchParams(qs), count);
const refused = (fn: () => unknown, code: string) =>
  assert.throws(fn, (e: unknown) => e instanceof RequestError && e.code === code);

test("columns, aliases and a joined row by its two-column foreign key", () => {
  const r = read("reservation", "select=id,total,place:place!reservation_place_fkey(id,number)&order=id.desc&limit=50&offset=50");
  assert.match(r.sql, /t0\."id" AS "id", t0\."total" AS "total"/);
  assert.match(r.sql, /SELECT pg_catalog\.row_to_json\(e\) FROM \(SELECT t1\."id" AS "id", t1\."number" AS "number" FROM public\."place" t1 WHERE t1\."id_business" = t0\."id_business" AND t1\."id" = t0\."id_place" LIMIT 1\) e\) AS "place"/);
  assert.match(r.sql, /ORDER BY t0\."id" DESC LIMIT 50 OFFSET 50/);
  assert.equal(r.offset, 50);
  assert.equal(r.countSql, null);
});

test("a column read as text keeps the catalog check: t0.\"total\"::text, and an unknown column is still refused", () => {
  assert.match(read("reservation", "select=id,total::text").sql, /t0\."total"::text AS "total"/);
  refused(() => read("reservation", "select=nope::text"), "PGRST100");
});

test("a joined list (one bill's lines) and a join without a hint when only one key fits", () => {
  const r = read("reservation", "select=id,lines:reservation_order(id,quantity)");
  assert.match(r.sql, /COALESCE\(pg_catalog\.json_agg\(e\), '\[\]'::json\) FROM \(SELECT .* FROM public\."reservation_order" t1 WHERE t1\."id_business" = t0\."id_business" AND t1\."id_reservation" = t0\."id" LIMIT 101\) e\) AS "lines"/);
  assert.deepEqual(r.lists, [["lines"]]);
});

test("the rows joined to a read are held too: 100 in a list, no list inside a list, two lists, 50 things in all", () => {
  // the business is one row: before, this built every bill and every line of a year as one text in memory
  refused(() => read("place", "select=*,reservation(*,reservation_order(*))"), "PGRST100");
  refused(() => read("menu", "select=id,product(id,menu(id,product(id)))"), "PGRST100");   // back and forth, through a single row
  refused(() => read("reservation", "select=a:reservation_order(id),b:reservation_order(id),c:reservation_order(id)"), "PGRST100");
  refused(() => read("place", `select=${Array.from({ length: 51 }, (_, i) => `a${i}:id`).join()}`), "PGRST100");
  refused(() => read("place", `select=${Array.from({ length: 30 }, (_, i) => `a${i}:id`).join()},reservation(${Array.from({ length: 30 }, (_, i) => `a${i}:id`).join()})`), "PGRST100");
  // what screens ask for: rows through single rows, and a list beside one
  assert.deepEqual(read("reservation_order", "select=id,bill:reservation(id,place(number))").lists, []);
  const deep = read("reservation_order", "select=id,bill:reservation(id,place(number),lines:reservation_order(id))").lists;
  assert.deepEqual(deep, [["bill", "lines"]]);
  const rows = (n: number) => [{ bill: null }, { bill: { lines: Array.from({ length: n }, (_, i) => ({ id: i })) } }];
  assert.equal(joinedOverCap(rows(100), deep), false, "100 come back whole");
  assert.equal(joinedOverCap(rows(101), deep), true, "more are refused, never shortened");
  assert.equal(joinedOverCap([{ details: Array(500) }], deep), false, "a column that holds a list is not a joined list");
});

test("filters become parameters, never SQL text", () => {
  const r = read("reservation_order", "select=id&id_reservation=eq.7&is_deleted=eq.false&parent_order_id=is.null&quantity=not.gt.3&id=in.(1,2,3)", true);
  assert.match(r.sql, /t0\."id_reservation" = \$1 AND t0\."is_deleted" = \$2 AND t0\."parent_order_id" IS NULL AND NOT \(t0\."quantity" > \$3\) AND t0\."id" = ANY\(\$4\)/);
  assert.deepEqual(r.params, ["7", "false", "3", ["1", "2", "3"]]);
  assert.match(r.countSql ?? "", /^SELECT pg_catalog\.count\(\*\) AS n FROM public\."reservation_order" t0 WHERE/);
  const hostile = read("product", `select=id&name=eq.${encodeURIComponent("x'); DROP TABLE product; --")}`);
  assert.deepEqual(hostile.params, ["x'); DROP TABLE product; --"]);
  assert.doesNotMatch(hostile.sql, /DROP/);
});

test("or groups, like with * and ilike, and nulls last", () => {
  const r = read("place", "select=id&or=(status.eq.free,number.not.is.null,status.ilike.*ab*)&order=number.asc.nullslast");
  assert.match(r.sql, /\(t0\."status" = \$1 OR NOT \(t0\."number" IS NULL\) OR t0\."status" ILIKE \$2\)/);
  assert.deepEqual(r.params, ["free", "%ab%"]);
  assert.match(r.sql, /ORDER BY t0\."number" ASC NULLS LAST/);
});

test("refused: unknown tables, columns and keys, bad names, unknown operators and filters on joined tables", () => {
  refused(() => read("staff_secret", "select=id"), "PGRST205");
  refused(() => read("place", "select=password_hash"), "PGRST100");
  refused(() => read("place", "select=id;drop table place"), "PGRST100");
  refused(() => read("place", 'select="id"'), "PGRST100");
  assert.deepEqual(read("place", "select=id&number=eq.1;x=1").params, ["1;x=1"], "an odd value is only ever a parameter");
  refused(() => read("place", "select=id&number=between.1"), "PGRST100");
  refused(() => read("place", "select=id&menu.name=eq.x"), "PGRST100");
  refused(() => read("place", "select=id&order=number.sideways"), "PGRST100");
  refused(() => read("place", "select=id&limit=-1"), "PGRST100");
  refused(() => read("place", "select=id&limit=1 OR 1=1"), "PGRST100");
  refused(() => read("place", "select=id&number=is.maybe"), "PGRST100");
  refused(() => read("reservation", "select=id,menu(id)"), "PGRST200");
  refused(() => read("reservation", "select=id,place!wrong_fkey(id)"), "PGRST200");
  refused(() => read("place", "select=id,(select 1)"), "PGRST100");
});

test("one answer holds at most 100 rows, and a read with no limit is not shortened", () => {
  assert.equal(READ_CAP, 100);
  const open = read("place", "select=id");
  assert.equal(open.open, true);
  assert.match(open.sql, /LIMIT 101/);
  const page = read("place", "select=id&limit=100&offset=100");
  assert.equal(page.open, false);
  assert.match(page.sql, /LIMIT 100 OFFSET 100/);
  refused(() => read("reservation", "select=id&limit=5000"), "PGRST100");
  refused(() => read("place", "select=id&limit=101"), "PGRST100");
  assert.equal(overCap(true, "GET", 101), true);
  assert.equal(overCap(true, "GET", 100), false, "a table of 100 comes back whole");
  assert.equal(overCap(false, "GET", 101), false, "a page that asked for 100 is not this check");
  assert.equal(overCap(true, "HEAD", 101), false, "a count sends no rows");
});

test("the select list reader", () => {
  assert.deepEqual(parseSelect(""), [{ kind: "star" }]);
  assert.deepEqual(parseSelect("a,b:c"), [{ kind: "col", name: "a", key: "a" }, { kind: "col", name: "c", key: "b" }]);
  assert.deepEqual(parseSelect("x:invoice!invoice_fkey(id,s:supplier(name))"), [{ kind: "embed", table: "invoice", hint: "invoice_fkey", key: "x",
    items: [{ kind: "col", name: "id", key: "id" }, { kind: "embed", table: "supplier", hint: undefined, key: "s", items: [{ kind: "col", name: "name", key: "name" }] }] }]);
  refused(() => parseSelect("a,(b"), "PGRST100");
  // a column read as text (an exchange rate keeps every digit); no other cast, and nothing after it
  assert.deepEqual(parseSelect("id_currency_from,rate::text,r:rate::text"), [{ kind: "col", name: "id_currency_from", key: "id_currency_from" },
    { kind: "col", name: "rate", key: "rate", text: true }, { kind: "col", name: "rate", key: "r", text: true }]);
  for (const bad of ["rate::int", "rate::text::text", "rate::", "rate::TEXT", "rate::text;drop", "rate ::text", "(rate)::text"]) refused(() => parseSelect(bad), "PGRST100");
});
