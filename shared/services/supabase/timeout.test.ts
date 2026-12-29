// shared/services/supabase/timeout.test.ts — no endless loading (CLAUDE.md section 9: "every request has a timeout"): every
// request a cloud service waits for gives up after its time (withTimeout, or rpc.ts's call and rows, which use it).
// 2026-12-23: the Online orders reads (the waiting orders, the base currency, the nicknames), the customer's photo link and
// the Menu's two photo clean-ups were awaited with no timer. Example: the tablet's Wi-Fi stalls while the side menu reads
// the waiting orders (reservation_order_pending.status 'pending'); the read never answers, and the Kitchen count of the
// same round is never shown. Reads the source of every service, so a new one cannot wait for good.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";

const folder = new URL("./", import.meta.url);
/** A request to the cloud: a table read, a function, a file in storage, a cloud function. (getPublicUrl asks nothing.) */
const REQUEST = /\bclient\.(from\(|rpc\(|functions\.invoke\(|storage\.from\([^)]*\)\.(?!getPublicUrl))/g;

/** Replaces comments with spaces (preserving line count) so a comment between `,` and `client.from(...)` cannot hide an untimed call. */
const stripComments = (src: string) =>
  src.replace(/\/\*[\s\S]*?\*\/|(?<![:\\])\/\/[^\n]*/g, (m) => m.replace(/[^\n]/g, " "));

/** Waited for with no timer: awaited as it is, or handed to Promise.all as it is. Wrapped in withTimeout(…), rows(…), read(…)
 *  or call(…), built first and passed on later (`let q = client.from…`), or not waited for at all (`void …`), it is fine. */
function untimed(src: string): string[] {
  const clean = stripComments(src);
  const found: string[] = [];
  for (const m of clean.matchAll(REQUEST)) {
    const before = clean.slice(0, m.index).trimEnd();
    const bare = /(\bawait|\breturn|,|\[)$/.test(before) || (/\bawait Promise\.resolve\($/.test(before));
    if (bare) found.push(`line ${clean.slice(0, m.index).split("\n").length}: ${src.slice(m.index, m.index + 60).split("\n")[0]}`);
  }
  return found;
}

test("the check sees a request awaited or collected with no timer, and passes the wrapped ones", () => {
  assert.equal(untimed('const r = await client.from("x").select("id");').length, 1);
  assert.equal(untimed('await Promise.resolve(client.rpc("f", {})).catch(() => undefined);').length, 1);
  assert.equal(untimed('await Promise.all([\n  rows(client.from("a").select()),\n  client.from("b").select(),\n]);').length, 1);
  assert.equal(untimed('await Promise.all([\n  rows(client.from("a").select()),\n  // a comment must not hide an untimed query\n  client.from("b").select(),\n]);').length, 1);
  assert.equal(untimed('const { data } = await client.storage.from("b").createSignedUrl(p, 60);').length, 1);
  assert.deepEqual(untimed('const r = await withTimeout(Promise.resolve(client.from("x").select("id")));\n'
    + 'await rows(client.from("x").select());\nlet q = client.from("x").select();\nvoid client.storage.from("b").remove([p]);\n'
    + 'const u = client.storage.from("b").getPublicUrl(p).data.publicUrl;'), []);
});

test("every cloud service's requests give up after their time", () => {
  for (const f of readdirSync(folder)) {
    if (!f.endsWith(".ts") || f.endsWith(".test.ts") || f.endsWith(".int.ts")) continue;
    assert.deepEqual(untimed(readFileSync(new URL(f, folder), "utf8")), [], `${f} waits for a request with no timeout`);
  }
});
