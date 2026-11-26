// cloud/functions/staff-login/login.ts — the parts of the signing function that need no server: reading what the
// person typed, finding the device's address, building and signing the 12-hour login (TOKEN SIGNING RULE, STAFF TOKEN
// RULE, LOGIN TRY LIMIT RULE in sql/RULES.md and the design notes). Plain TypeScript with Web Crypto only, so the
// same code runs in the Edge Function and in the tests.

export type LoginInput = { slug: string; username: string; password: string };

/** What the person typed, checked for shape only (the database checks everything else). Sizes are capped so a
 *  huge request costs nothing: a password over 72 bytes is refused, as bcrypt ignores the rest (STAFF PASSWORD RULE). */
export function readInput(body: unknown): LoginInput | null {
  if (!body || typeof body !== "object") return null;
  const b = body as Record<string, unknown>;
  const slug = typeof b.slug === "string" ? b.slug.trim().toLowerCase() : "";
  const username = typeof b.username === "string" ? b.username.trim().toLowerCase() : "";
  const password = typeof b.password === "string" ? b.password : "";
  if (!slug || slug.length > 40 || !username || username.length > 64 || !password) return null;
  if (new TextEncoder().encode(password).length > 72) return null;
  return { slug, username, password };
}

/** The device's address as the hosting proxy saw it, never a header the browser chose (LOGIN TRY LIMIT RULE point 6):
 *  Cloudflare's own header first; then the address the nearest proxy added last to X-Forwarded-For (a browser can only
 *  put addresses in front of it). Null when there is none: the login is refused rather than counted wrongly. */
export function clientAddress(headers: { get(name: string): string | null }): string | null {
  const cf = headers.get("cf-connecting-ip")?.trim();
  if (cf) return cf;
  const forwarded = headers.get("x-forwarded-for")?.split(",").map((s) => s.trim()).filter(Boolean) ?? [];
  return forwarded.length ? forwarded[forwarded.length - 1] : null;
}

const HOURS = 12;   // one shift at most (STAFF TOKEN RULE)

/** The login's claims: read from the database's answer, never from the request; role authenticated; issued now and
 *  valid 12 hours; no email and no amr, so it can never pass the owner's email-login checks (OWNER REAUTH RULE). */
export function claimsFor(idBusiness: number, idStaff: number, nowSeconds: number, sub: string) {
  return { sub, role: "authenticated", aud: "authenticated", id_business: idBusiness, id_staff: idStaff,
    iat: nowSeconds, exp: nowSeconds + HOURS * 3600 };
}

const b64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

/** Signs the claims with the project's key (HS256), the way Supabase checks its own logins. */
export async function signJwt(claims: object, secret: string): Promise<string> {
  const enc = new TextEncoder();
  const head = b64url(enc.encode(JSON.stringify({ alg: "HS256", typ: "JWT" })));
  const body = b64url(enc.encode(JSON.stringify(claims)));
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(`${head}.${body}`)));
  return `${head}.${body}.${b64url(sig)}`;
}

/** Which pages may read the answer: the staff app's own addresses, and this computer while developing. */
export function allowedOrigin(origin: string | null): string | null {
  if (!origin) return null;
  return /^https:\/\/([a-z0-9-]+\.)*fasolya\.com$/.test(origin) || /^http:\/\/localhost:\d+$/.test(origin) ? origin : null;
}
