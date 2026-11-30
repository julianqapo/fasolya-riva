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

export type ServerInput = { slug: string; idLocalServer: string };
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

/** A shop PC asking for its cloud logins (kind "server", TOKEN SIGNING RULE b): the business's link name and the PC's own
 *  id. Shape only; check_local_server decides. */
export function readServerInput(body: unknown): ServerInput | null {
  if (!body || typeof body !== "object") return null;
  const b = body as Record<string, unknown>;
  if (b.kind !== "server") return null;
  const slug = typeof b.slug === "string" ? b.slug.trim().toLowerCase() : "";
  const id = typeof b.id_local_server === "string" ? b.id_local_server.trim().toLowerCase() : "";
  return slug && slug.length <= 40 && UUID.test(id) ? { slug, idLocalServer: id } : null;
}

const SERVER_HOURS = 24;   // the PC asks again every day; a PC switched off gets no new one (ONE ACTIVE SERVER RULE)

/** A shop PC's login: its business (from the database), its own id, and its kind: 'server' for reading and answering the
 *  cloud (device token), 'sync' for sending its changes (sync token, SYNC CREDENTIAL RULE). No id_staff, no email: it is
 *  no person, and every staff or owner check refuses it. */
export function serverClaimsFor(idBusiness: number, idLocalServer: string, kind: "server" | "sync", nowSeconds: number, sub: string) {
  return { sub, role: "authenticated", aud: "authenticated", id_business: idBusiness, login_kind: kind, id_local_server: idLocalServer,
    iat: nowSeconds, exp: nowSeconds + SERVER_HOURS * 3600 };
}

const b64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

/** The key logins are signed with: the private half of an ES256 key the owner made and imported into the project's JWT
 *  Signing Keys, and its kid (the name the cloud finds its public half by). */
export type SigningKey = { kid: string; key: CryptoKey };

/** Reads the secret FASOLYA_JWT_PRIVATE_KEY: an ES256 private key as JWK, with its kid. Null when it is missing or is not
 *  one (the old plain legacy secret included), so the function signs nothing instead of a login the cloud refuses. */
export async function readSigningKey(raw: string | undefined): Promise<SigningKey | null> {
  try {
    const jwk = JSON.parse(raw ?? "");
    if (jwk?.kty !== "EC" || jwk.crv !== "P-256" || typeof jwk.d !== "string" || typeof jwk.kid !== "string" || !jwk.kid) return null;
    const key = await crypto.subtle.importKey("jwk", { kty: "EC", crv: "P-256", x: jwk.x, y: jwk.y, d: jwk.d },
      { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
    return { kid: jwk.kid, key };
  } catch {
    return null;
  }
}

/** Signs the claims ES256 with the imported key; its kid in the header tells Supabase which public key checks it. */
export async function signJwt(claims: object, k: SigningKey): Promise<string> {
  const enc = new TextEncoder();
  const head = b64url(enc.encode(JSON.stringify({ alg: "ES256", kid: k.kid, typ: "JWT" })));
  const body = b64url(enc.encode(JSON.stringify(claims)));
  // Web Crypto gives the signature as r||s, exactly the form a JWT carries
  const sig = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, k.key, enc.encode(`${head}.${body}`)));
  return `${head}.${body}.${b64url(sig)}`;
}

/** Which pages may read the answer: the staff app's own addresses, and this computer while developing. */
export function allowedOrigin(origin: string | null): string | null {
  if (!origin) return null;
  return /^https:\/\/([a-z0-9-]+\.)*fasolya\.com$/.test(origin) || /^http:\/\/localhost:\d+$/.test(origin) ? origin : null;
}
