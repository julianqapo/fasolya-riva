// shop-pc/server/src/tablets/jwt.ts — signs and checks the staff logins of this PC (HS256 with the local key: key.ts). The claims
// come from the signing function's own code (claimsFor in cloud/functions/staff-login/login.ts), so a login carries the
// same claims on both servers (STAFF TOKEN RULE); only the key differs (the cloud signs ES256 with its imported key). The database still refuses a login issued before a password change (fn_staff_token_stale).
import { createHmac, createPublicKey, timingSafeEqual, verify as cryptoVerify, type KeyObject } from "node:crypto";

export type Claims = { sub: string; role: string; id_business: number; id_staff: number; iat: number; exp: number };

const HOURS = 12;
/** How far ahead of this PC's time a login it signed may have been made (its clock fast, then set right). */
const AHEAD = 3600;

/** The emergency door (emergency.ts): while open, a plain http address on the shop's Wi-Fi. */
export type Door = { open: () => boolean };
/** Whether a login may be used at this address. A login of the emergency door (door "emergency") works only at the door
 *  and only while it is open; the door takes no other login. One rule for the web handler (server.ts) and the live
 *  updates (live.ts). Why one: the live updates once took any login on either address, so a login stolen on the plain
 *  page during an outage kept hearing the shop's changes for 12 hours after the door shut. */
export function fitsDoor(claims: Claims, door?: Door): boolean {
  const emergency = (claims as Claims & { door?: unknown }).door === "emergency";
  return door ? emergency && door.open() : !emergency;
}

/** Signs the claims HS256 with this PC's local key; only this PC checks them (verifyJwt below). */
export async function signJwt(claims: object, key: string): Promise<string> {
  const part = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const head = part({ alg: "HS256", typ: "JWT" }), body = part(claims);
  return `${head}.${body}.${createHmac("sha256", key).update(`${head}.${body}`).digest("base64url")}`;
}

/** The login's claims when the signature is ours, the algorithm is HS256, and it is inside its 12 hours; else null.
 *  Why each check: "alg":"none" or another algorithm would let anyone write their own claims; one lasting longer than a
 *  shift is not one this PC signs (STAFF TOKEN RULE). Made up to an hour in the future is fine: the PC's clock was fast and set
 *  right. Example: 4 minutes fast, set right at 8 pm on a Friday; every waiter was sent to the login page. More is refused: a
 *  password change dated with the right time is earlier than such a login, so it would not log it out (fn_staff_token_stale).
 *  Example: the clock a day ahead when Omar logged in; Riva changed his password that night and his phone worked 36 hours more. */
export function verifyJwt(token: string, key: string, nowSeconds: number): Claims | null {
  const claims = signedHere(token, key);
  if (!claims) return null;
  const { iat, exp, id_business, id_staff, role, sub } = claims;
  if (typeof iat !== "number" || typeof exp !== "number" || exp <= nowSeconds || exp - iat > HOURS * 3600
    || exp > nowSeconds + HOURS * 3600 + AHEAD) return null;
  if (!Number.isSafeInteger(id_business) || !Number.isSafeInteger(id_staff) || role !== "authenticated" || typeof sub !== "string") return null;
  return claims as Claims;
}

/** The claims of a login this PC signed (HS256, its own key), whatever its times say; else null. Only to tell such a login
 *  "log in again" where it is no use any more (cloud mode: server.ts), never to let anyone in: that is verifyJwt.
 *  Why without the times: one made more than an hour ahead, or out of date, was not seen as this PC's, went to the cloud and
 *  showed "Something went wrong". Example: the clock 2 hours fast when Omar logged in; after the move back to the cloud his
 *  tablet showed that error on every tap until the next morning, instead of the login page. */
export function signedHere(token: string, key: string): Record<string, unknown> | null {
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  const [head, body, sig] = parts;
  let header: { alg?: unknown } | null, claims: Record<string, unknown>;   // null: a part that says only "null" is valid JSON
  try {
    header = JSON.parse(Buffer.from(head, "base64url").toString("utf8"));
    claims = JSON.parse(Buffer.from(body, "base64url").toString("utf8"));
  } catch { return null; }
  if (header?.alg !== "HS256") return null;
  const expected = createHmac("sha256", key).update(`${head}.${body}`).digest();
  const given = Buffer.from(sig, "base64url");
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) return null;
  return claims && typeof claims === "object" && !Array.isArray(claims) ? claims : null;
}

/** Cloud mode with a shop PC (CLAUDE.md section 2, Who talks to what): staff log in through the cloud's signing function,
 *  so their logins are signed by the cloud (ES256, the project's key). The PC checks them with the cloud's public keys
 *  (its JWKS: public, fetched from the cloud and kept), for the live updates and its own pages; the cloud checks them again
 *  on every request the PC passes on. Same claims and limits as a login this PC signs.
 *  business: the business this PC serves (null before pairing: no cloud login is taken). Why: the cloud signs the logins
 *  of every business's staff (BUSINESS ISOLATION RULE). Example: a waiter of Adam Grill on Riva's Wi-Fi sent his own
 *  login to Riva's PC, and it read him its version and wrote his failed calls into its error log.
 *  When the keys are read: at start; every minute while it has none (the PC started before the internet, e.g. after a
 *  power cut); every hour after that; and when a login names a key it does not know (the cloud changed its keys), at
 *  most once a minute. Why: with no keys every cloud login is refused, so for up to an hour the tablets' screens stopped
 *  updating by themselves and the PC's own pages refused staff (owner, 2026-12-02). */
export function createCloudVerifier(cloudUrl: string, business: () => number | null, fetchJwks: () => Promise<{ keys: Record<string, unknown>[] }> =
  async () => (await fetch(`${cloudUrl.replace(/\/+$/, "")}/auth/v1/.well-known/jwks.json`, { signal: AbortSignal.timeout(10_000) })).json(),
  clockMs: () => number = () => performance.now()) {   // a counter, not the clock: set back, the clock would keep the keys unread for years
  let keys = new Map<string, KeyObject>();
  let lastTry = -Infinity, lastRead = -Infinity;
  async function refresh() {
    lastTry = clockMs();
    const jwks = await fetchJwks();
    const next = new Map<string, KeyObject>();
    for (const k of jwks.keys ?? []) {
      if (k.kty === "EC" && k.crv === "P-256" && typeof k.kid === "string") next.set(k.kid, createPublicKey({ key: { kty: "EC", crv: "P-256", x: String(k.x), y: String(k.y) }, format: "jwk" }));
    }
    if (next.size) { keys = next; lastRead = clockMs(); }
  }
  const tryNow = () => void refresh().catch(() => undefined);
  return {
    /** False while no key was ever read: no cloud login can be checked, which says nothing about the person. */
    ready: () => keys.size > 0,
    /** Reads the cloud's public keys again now. */
    refresh,
    /** Called every minute: reads them when it has none (once a minute) or when the last read is an hour old. */
    tick() { if (keys.size ? clockMs() - lastRead >= 3_600_000 : clockMs() - lastTry >= 60_000) tryNow(); },
    verify(token: string, nowSeconds: number): Claims | null {
      const parts = token.split(".");
      if (parts.length !== 3) return null;
      let header: { alg?: unknown; kid?: unknown } | null, claims: Record<string, unknown>;
      try {
        header = JSON.parse(Buffer.from(parts[0], "base64url").toString("utf8"));
        claims = JSON.parse(Buffer.from(parts[1], "base64url").toString("utf8"));
      } catch { return null; }
      const key = typeof header?.kid === "string" ? keys.get(header.kid) : undefined;
      if (header?.alg !== "ES256") return null;
      // a key not known yet: the cloud may have changed its keys; read them again, at most once a minute (a forged login
      // naming made-up keys must never flood the cloud). This login is refused; the app's next request finds the key.
      if (!key) { if (clockMs() - lastTry >= 60_000) tryNow(); return null; }
      const ok = cryptoVerify("sha256", Buffer.from(`${parts[0]}.${parts[1]}`), { key, dsaEncoding: "ieee-p1363" }, Buffer.from(parts[2], "base64url"));
      if (!ok) return null;
      const { iat, exp, id_business, id_staff, role, sub } = claims;
      if (typeof iat !== "number" || typeof exp !== "number" || exp <= nowSeconds || exp - iat > HOURS * 3600) return null;   // made by the cloud's clock: a PC a little behind takes it too
      if (!Number.isSafeInteger(id_business) || !Number.isSafeInteger(id_staff) || role !== "authenticated" || typeof sub !== "string") return null;
      if (id_business !== business()) return null;   // another business's login, signed by the same cloud
      return claims as Claims;
    },
  };
}
export type CloudVerifier = ReturnType<typeof createCloudVerifier>;
