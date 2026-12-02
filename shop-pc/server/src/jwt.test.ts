// shop-pc/server/src/jwt.test.ts — only a login this PC signed, with HS256, inside its 12 hours, is accepted (jwt.ts).
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { signJwt, verifyJwt } from "./jwt.ts";
import { claimsFor } from "../../../cloud/functions/staff-login/login.ts";

const KEY = "k".repeat(43);
const NOW = 1_800_000_000;
const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
const forge = (header: object, claims: object, key = KEY) => {
  const body = `${b64(header)}.${b64(claims)}`;
  return `${body}.${createHmac("sha256", key).update(body).digest("base64url")}`;
};

test("the PC's own login is accepted with its claims", async () => {
  const token = await signJwt(claimsFor(1, 1000, NOW, "s"), KEY);
  assert.deepEqual(verifyJwt(token, KEY, NOW + 60), { ...claimsFor(1, 1000, NOW, "s") });
});

test("refused: another key, a changed claim, alg none, expired, from the future, longer than a shift, bad claims", async () => {
  const good = claimsFor(1, 1000, NOW, "s");
  assert.equal(verifyJwt(await signJwt(good, "x".repeat(43)), KEY, NOW), null, "signed with another key (e.g. the cloud's)");
  const [h, , s] = (await signJwt(good, KEY)).split(".");
  assert.equal(verifyJwt(`${h}.${b64({ ...good, id_business: 2 })}.${s}`, KEY, NOW), null, "another business written in");
  assert.equal(verifyJwt(`${b64({ alg: "none" })}.${b64(good)}.`, KEY, NOW), null, "alg none");
  assert.equal(verifyJwt(forge({ alg: "HS512" }, good), KEY, NOW), null, "another algorithm");
  assert.equal(verifyJwt(forge({ alg: "HS256" }, good), KEY, good.exp), null, "expired");
  assert.equal(verifyJwt(forge({ alg: "HS256" }, { ...good, iat: NOW + 3600, exp: NOW + 7200 }), KEY, NOW), null, "issued in the future");
  assert.equal(verifyJwt(forge({ alg: "HS256" }, { ...good, exp: NOW + 13 * 3600 }), KEY, NOW), null, "longer than 12 hours");
  assert.equal(verifyJwt(forge({ alg: "HS256" }, { ...good, role: "service_role" }), KEY, NOW), null, "another role");
  assert.equal(verifyJwt(forge({ alg: "HS256" }, { ...good, id_staff: "1000" }), KEY, NOW), null, "a staff id that is not a number");
  assert.equal(verifyJwt("not.a.token", KEY, NOW), null);
  assert.equal(verifyJwt("", KEY, NOW), null);
});

test("cloud mode: a staff login the cloud signed (ES256) is checked with the cloud's public key", async () => {
  const { generateKeyPairSync, sign } = await import("node:crypto");
  const { createCloudVerifier } = await import("./jwt.ts");
  const pair = generateKeyPairSync("ec", { namedCurve: "P-256" });
  const pub = pair.publicKey.export({ format: "jwk" }) as Record<string, unknown>;
  let mine: number | null = 7;
  const v = createCloudVerifier("http://cloud", () => mine, async () => ({ keys: [{ ...pub, kid: "k1" }] }));
  await v.refresh();
  const now = 1_800_000_000;
  const make = (claims: object, kid = "k1", key = pair.privateKey) => {
    const b = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
    const head = b({ alg: "ES256", kid, typ: "JWT" }), body = b(claims);
    return `${head}.${body}.${sign("sha256", Buffer.from(`${head}.${body}`), { key, dsaEncoding: "ieee-p1363" }).toString("base64url")}`;
  };
  const good = { sub: "s", role: "authenticated", id_business: 7, id_staff: 3, iat: now - 10, exp: now + 3600 };
  assert.equal(v.verify(make(good), now)?.id_business, 7, "the cloud's own login");
  assert.equal(v.verify(make({ ...good, exp: now - 1 }), now), null, "expired");
  assert.equal(v.verify(make(good, "other"), now), null, "a key the cloud does not have");
  const stranger = generateKeyPairSync("ec", { namedCurve: "P-256" });
  assert.equal(v.verify(make(good, "k1", stranger.privateKey), now), null, "signed by anyone else");
  assert.equal(v.verify(make({ ...good, id_staff: undefined }), now), null, "not a staff login");
  assert.equal(v.verify(make({ ...good, id_business: 8 }), now), null, "another business's staff: the same cloud signed it, still refused");
  mine = null;
  assert.equal(v.verify(make(good), now), null, "a PC not paired yet takes no cloud login");
});
