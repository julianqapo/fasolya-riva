// shop-pc/server/src/tablets/jwt.test.ts — only a login this PC signed, with HS256, inside its 12 hours, is accepted (jwt.ts). In cloud mode, when the cloud's keys are read.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { signJwt, verifyJwt } from "./jwt.ts";
import { claimsFor } from "../../../../cloud/functions/staff-login/login.ts";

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

// before, a login that looked made in the future was refused: the PC's clock 4 minutes fast, set right by Windows at 8 pm on a
// Friday, and every waiter was sent back to the login page for 3 minutes. Only this PC signs its logins: its signature is enough
test("the PC's clock set back: every login it made keeps working", async () => {
  const made = claimsFor(1, 1000, NOW + 4 * 60, "s");
  assert.equal(verifyJwt(await signJwt(made, KEY), KEY, NOW)?.id_staff, 1000);
});

// before, a login made with the clock far ahead worked until that wrong time plus 12 hours, also after a password change, which
// is dated with the right time and so is earlier than the login (fn_staff_token_stale). Example: the PC's clock a day ahead when
// Omar logged in; Riva changed his password that night and his phone kept working 36 hours
test("the PC's clock was far ahead when it signed: once it is right the login is refused, up to an hour ahead is kept", async () => {
  const at = async (ahead: number) => signJwt(claimsFor(1, 1000, NOW + ahead, "s"), KEY);
  assert.equal(verifyJwt(await at(24 * 3600), KEY, NOW), null, "a day ahead: log in again");
  assert.equal(verifyJwt(await at(3601), KEY, NOW), null, "more than an hour ahead");
  assert.equal(verifyJwt(await at(3600), KEY, NOW)?.id_staff, 1000, "an hour ahead: kept");
});

test("refused: another key, a changed claim, alg none, expired, longer than a shift, bad claims", async () => {
  const good = claimsFor(1, 1000, NOW, "s");
  assert.equal(verifyJwt(await signJwt(good, "x".repeat(43)), KEY, NOW), null, "signed with another key (e.g. the cloud's)");
  const [h, , s] = (await signJwt(good, KEY)).split(".");
  assert.equal(verifyJwt(`${h}.${b64({ ...good, id_business: 2 })}.${s}`, KEY, NOW), null, "another business written in");
  assert.equal(verifyJwt(`${b64({ alg: "none" })}.${b64(good)}.`, KEY, NOW), null, "alg none");
  assert.equal(verifyJwt(forge({ alg: "HS512" }, good), KEY, NOW), null, "another algorithm");
  assert.equal(verifyJwt(forge({ alg: "HS256" }, good), KEY, good.exp), null, "expired");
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
  assert.equal(v.verify(make({ ...good, iat: now + 300 }), now)?.id_staff, 3, "this PC's clock is 5 minutes behind the cloud's: before, every new login was refused");
  assert.equal(v.verify(make({ ...good, exp: now + 13 * 3600 }), now), null, "longer than a shift");
  assert.equal(v.verify(make(good, "other"), now), null, "a key the cloud does not have");
  const stranger = generateKeyPairSync("ec", { namedCurve: "P-256" });
  assert.equal(v.verify(make(good, "k1", stranger.privateKey), now), null, "signed by anyone else");
  assert.equal(v.verify(make({ ...good, id_staff: undefined }), now), null, "not a staff login");
  assert.equal(v.verify(make({ ...good, id_business: 8 }), now), null, "another business's staff: the same cloud signed it, still refused");
  mine = null;
  assert.equal(v.verify(make(good), now), null, "a PC not paired yet takes no cloud login");
});

test("cloud mode: keys missing at start are read again within a minute; a new cloud key is read on its first login, at most once a minute", async () => {
  const { generateKeyPairSync, sign } = await import("node:crypto");
  const { createCloudVerifier } = await import("./jwt.ts");
  const a = generateKeyPairSync("ec", { namedCurve: "P-256" }), b = generateKeyPairSync("ec", { namedCurve: "P-256" });
  const jwk = (p: typeof a, kid: string) => ({ ...(p.publicKey.export({ format: "jwk" }) as object), kid });
  let internet = false, served = [jwk(a, "k1")], reads = 0, clock = 0;
  const v = createCloudVerifier("http://cloud", () => 7, async () => { reads++; if (!internet) throw new Error("no internet"); return { keys: served }; }, () => clock);
  const now = 1_800_000_000;
  const make = (kid: string, key: typeof a) => {
    const enc = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
    const head = enc({ alg: "ES256", kid, typ: "JWT" }), body = enc({ sub: "s", role: "authenticated", id_business: 7, id_staff: 3, iat: now - 10, exp: now + 3600 });
    return `${head}.${body}.${sign("sha256", Buffer.from(`${head}.${body}`), { key: key.privateKey, dsaEncoding: "ieee-p1363" }).toString("base64url")}`;
  };
  const settle = () => new Promise((r) => setTimeout(r, 10));
  // the PC starts before the internet (a power cut): no keys, every cloud login refused
  v.tick(); await settle();
  assert.equal(v.verify(make("k1", a), now), null);
  assert.equal(v.ready(), false, "which says nothing about the person (server.ts: CLOUD_UNREACHABLE)");
  internet = true;
  clock = 30_000; v.tick(); await settle();
  assert.equal(reads, 1, "not before a minute: a dead line is not hammered");
  clock = 60_000; v.tick(); await settle();
  assert.equal(v.verify(make("k1", a), now)?.id_staff, 3, "a minute later the keys are there: before, an hour");
  assert.equal(v.ready(), true);
  // with keys, the minute tick does not read them again until the hour
  clock = 120_000; v.tick(); await settle();
  assert.equal(reads, 2);
  // the cloud changes its keys: the first login with the new key makes the PC read them, the next one passes
  served = [jwk(b, "k2")];
  clock = 200_000;
  assert.equal(v.verify(make("k2", b), now), null, "the first one, refused while the keys are read");
  await settle();
  assert.equal(reads, 3);
  assert.equal(v.verify(make("k2", b), now)?.id_staff, 3, "the next one passes");
  // made-up keys never flood the cloud: at most one read a minute
  for (let i = 0; i < 50; i++) v.verify(make(`fake${i}`, a), now);
  await settle();
  assert.equal(reads, 3, "within the minute of the last read: none");
  clock = 260_000;
  for (let i = 0; i < 50; i++) v.verify(make(`fake${i}`, a), now);
  await settle();
  assert.equal(reads, 4, "a minute later: one");
  // the hour: read again
  clock = 260_000 + 3_600_000; v.tick(); await settle();   // an hour after the last read
  assert.equal(reads, 5);
});
