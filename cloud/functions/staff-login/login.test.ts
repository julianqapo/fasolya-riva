// cloud/functions/staff-login/login.test.ts — the signing function signs only what the database said, for 12 hours,
// counts tries by the address the proxy saw, and refuses odd requests before they reach the database.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { allowedOrigin, claimsFor, clientAddress, readInput, readServerInput, serverClaimsFor, signJwt } from "./login.ts";

const h = (o: Record<string, string>) => ({ get: (n: string) => o[n.toLowerCase()] ?? null });

test("what was typed: trimmed, lower-cased link name and username, the password as typed", () => {
  assert.deepEqual(readInput({ slug: " Riva ", username: "Sara", password: "Pa ss#1x" }), { slug: "riva", username: "sara", password: "Pa ss#1x" });
  for (const bad of [null, "x", {}, { slug: "riva", username: "sara" }, { slug: "riva", username: "", password: "x" },
    { slug: "r".repeat(41), username: "s", password: "x" }, { slug: "riva", username: "s", password: "x".repeat(73) }])
    assert.equal(readInput(bad), null, JSON.stringify(bad));
});
test("the address is the proxy's, never one the browser put in front", () => {
  assert.equal(clientAddress(h({ "cf-connecting-ip": "5.5.5.5", "x-forwarded-for": "1.1.1.1" })), "5.5.5.5");
  assert.equal(clientAddress(h({ "x-forwarded-for": "6.6.6.6, 7.7.7.7" })), "7.7.7.7");
  assert.equal(clientAddress(h({})), null);
});
test("the login lasts 12 hours, carries the database's ids, and no email or amr", () => {
  const c = claimsFor(37, 5, 1000, "u");
  assert.equal(c.exp - c.iat, 12 * 3600);
  assert.deepEqual([c.id_business, c.id_staff, c.role], [37, 5, "authenticated"]);
  assert.ok(!("email" in c) && !("amr" in c));
});
test("the signature is the HS256 Supabase checks", async () => {
  const jwt = await signJwt({ a: 1 }, "secret");
  const [head, body, sig] = jwt.split(".");
  const expected = createHmac("sha256", "secret").update(`${head}.${body}`).digest("base64url");
  assert.equal(sig, expected);
  assert.deepEqual(JSON.parse(Buffer.from(body, "base64url").toString()), { a: 1 });
});
test("only the staff app's addresses may read the answer", () => {
  for (const ok of ["https://restaurant.fasolya.com", "https://riva.local.fasolya.com", "http://localhost:3100"]) assert.equal(allowedOrigin(ok), ok);
  for (const bad of ["https://fasolya.com.evil.example", "https://evilfasolya.com", "http://restaurant.fasolya.com", null]) assert.equal(allowedOrigin(bad), null);
});

test("a shop PC asks with its link name and its own id only; its logins last a day and are no person's", () => {
  const id = "cccccccc-0000-4000-8000-000000000001";
  assert.deepEqual(readServerInput({ kind: "server", slug: " Riva ", id_local_server: id }), { slug: "riva", idLocalServer: id });
  for (const bad of [null, { slug: "riva", id_local_server: id }, { kind: "server", slug: "riva", id_local_server: "1" },
    { kind: "server", slug: "", id_local_server: id }, { kind: "staff", slug: "riva", id_local_server: id }])
    assert.equal(readServerInput(bad), null, JSON.stringify(bad));
  const c = serverClaimsFor(37, id, "sync", 1000, "u");
  assert.equal(c.exp - c.iat, 24 * 3600);
  assert.deepEqual([c.id_business, c.login_kind, c.id_local_server, c.role], [37, "sync", id, "authenticated"]);
  assert.ok(!("id_staff" in c) && !("email" in c), "no person: every staff or owner check refuses it");
});
