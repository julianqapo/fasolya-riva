// shop-pc/server/src/jwt.ts — signs and checks the staff logins of this PC (HS256 with the local key: key.ts). The claims
// come from the signing function's own code (claimsFor in cloud/functions/staff-login/login.ts), so a login carries the
// same claims on both servers (STAFF TOKEN RULE); only the key differs (the cloud signs ES256 with its imported key). The database still refuses a login issued before a password change (fn_staff_token_stale).
import { createHmac, timingSafeEqual } from "node:crypto";

export type Claims = { sub: string; role: string; id_business: number; id_staff: number; iat: number; exp: number };

const HOURS = 12;

/** Signs the claims HS256 with this PC's local key; only this PC checks them (verifyJwt below). */
export async function signJwt(claims: object, key: string): Promise<string> {
  const part = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const head = part({ alg: "HS256", typ: "JWT" }), body = part(claims);
  return `${head}.${body}.${createHmac("sha256", key).update(`${head}.${body}`).digest("base64url")}`;
}

/** The login's claims when the signature is ours, the algorithm is HS256, and it is inside its 12 hours; else null.
 *  Why each check: "alg":"none" or another algorithm would let anyone write their own claims; a token from the future or
 *  one lasting longer than a shift is not one this PC signs (STAFF TOKEN RULE). */
export function verifyJwt(token: string, key: string, nowSeconds: number): Claims | null {
  const parts = token.split(".");
  if (parts.length !== 3) return null;
  const [head, body, sig] = parts;
  let header: { alg?: unknown }, claims: Record<string, unknown>;
  try {
    header = JSON.parse(Buffer.from(head, "base64url").toString("utf8"));
    claims = JSON.parse(Buffer.from(body, "base64url").toString("utf8"));
  } catch { return null; }
  if (header.alg !== "HS256") return null;
  const expected = createHmac("sha256", key).update(`${head}.${body}`).digest();
  const given = Buffer.from(sig, "base64url");
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) return null;
  const { iat, exp, id_business, id_staff, role, sub } = claims;
  if (typeof iat !== "number" || typeof exp !== "number" || exp <= nowSeconds || iat > nowSeconds + 60 || exp - iat > HOURS * 3600) return null;
  if (!Number.isSafeInteger(id_business) || !Number.isSafeInteger(id_staff) || role !== "authenticated" || typeof sub !== "string") return null;
  return claims as Claims;
}
