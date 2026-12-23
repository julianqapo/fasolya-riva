// cloud/functions/staff-login/login.test.ts — the signing function signs only what the database said, for 12 hours,
// counts tries by the address the proxy saw, and refuses odd requests before they reach the database.
import { test } from "node:test";
import assert from "node:assert/strict";
import { allowedOrigin, claimsFor, clientAddress, readInput, readServerSecret, readSigningKey, serverClaimsFor, signJwt } from "./login.ts";

const h = (o: Record<string, string>) => ({ get: (n: string) => o[n.toLowerCase()] ?? null });

test("what was typed: trimmed, lower-cased link name and username, the password as typed", () => {
  assert.deepEqual(readInput({ slug: " Riva ", username: "Sara", password: "Pa ss#1x" }), { slug: "riva", username: "sara", password: "Pa ss#1x", device: null });
  // the tablet's own name (LOGIN TRY LIMIT RULE point 7): passed on as it is, and what is not a name counts as none, never a refusal
  const login = { slug: "riva", username: "sara", password: "Pa ss#1x" };
  assert.equal(readInput({ ...login, device: "3f2a9c1e-7b4d-4e8a-9c0b-5d6e7f8a9b0c" })?.device, "3f2a9c1e-7b4d-4e8a-9c0b-5d6e7f8a9b0c");
  for (const odd of ["short", "x".repeat(65), "has spaces in the name!", "", 5, null, { a: 1 }, ["3f2a9c1e-7b4d-4e8a-9c0b-5d6e7f8a9b0c"]])
    assert.equal(readInput({ ...login, device: odd })?.device, null, JSON.stringify(odd));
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
test("the signature is ES256 with the imported key's kid, and the key's public half checks it", async () => {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]) as CryptoKeyPair;
  const jwk = { ...(await crypto.subtle.exportKey("jwk", pair.privateKey)), kid: "k-1" };
  const key = await readSigningKey(JSON.stringify(jwk));
  assert.ok(key);
  const jwt = await signJwt({ a: 1 }, key);
  const [head, body, sig] = jwt.split(".");
  assert.deepEqual(JSON.parse(Buffer.from(head, "base64url").toString()), { alg: "ES256", kid: "k-1", typ: "JWT" });
  assert.deepEqual(JSON.parse(Buffer.from(body, "base64url").toString()), { a: 1 });
  assert.ok(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pair.publicKey, Buffer.from(sig, "base64url"),
    new TextEncoder().encode(`${head}.${body}`)), "the cloud's public key accepts it");
  // no key, the old plain legacy secret, a key without its kid, or the public half only: nothing is signed
  const { d: _d, ...publicOnly } = jwk;
  for (const bad of [undefined, "", "the-legacy-secret", JSON.stringify({ ...jwk, kid: undefined }), JSON.stringify(publicOnly),
    JSON.stringify({ ...jwk, crv: "P-384" })]) assert.equal(await readSigningKey(bad), null, String(bad));
});
test("only the staff app's addresses may read the answer", () => {
  for (const ok of ["https://restaurant.fasolya.com", "https://riva.local.fasolya.com", "http://localhost:3100", "http://restaurant.localhost:3100"]) assert.equal(allowedOrigin(ok), ok);
  for (const bad of ["https://fasolya.com.evil.example", "https://evilfasolya.com", "http://restaurant.fasolya.com", "http://localhost.evil.example:3100",
    "http://restaurant.localhost.evil.example:3100", "https://restaurant.localhost:3100", null]) assert.equal(allowedOrigin(bad), null);
});

test("a shop PC asks with its own secret only, never with an id copied from a log; its logins last a day and are no person's", () => {
  const id = "cccccccc-0000-4000-8000-000000000001", secret = "s".repeat(43);
  assert.equal(readServerSecret({ kind: "server", secret }), secret);
  for (const bad of [null, "server", { secret }, { kind: "server" }, { kind: "staff", secret }, { kind: "server", secret: id }, { kind: "server", secret: `${secret}s` },
    { kind: "server", secret: [secret] }, { kind: "server", secret: `${secret.slice(1)}'` }, { kind: "server", slug: "riva", id_local_server: id }])
    assert.equal(readServerSecret(bad), null, JSON.stringify(bad));
  const c = serverClaimsFor(37, id, "sync", 1000, "u");
  assert.equal(c.exp - c.iat, 24 * 3600);
  assert.deepEqual([c.id_business, c.login_kind, c.id_local_server, c.role], [37, "sync", id, "authenticated"]);
  assert.ok(!("id_staff" in c) && !("email" in c), "no person: every staff or owner check refuses it");
});
