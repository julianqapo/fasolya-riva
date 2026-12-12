// shared/services/supabase/soft-passkey.int.ts — a passkey made in software, for the passkey tests only (passkey.int.test.ts):
// it does what the phone's Face ID or fingerprint does (makes a key that never leaves it, signs Supabase's challenge), so a
// test can register and sign in against the real Supabase project with no phone. The one stand-in allowed for a device a
// test cannot reach (NO DUMMY DATA RULE, CLAUDE.md section 0); everything it talks to is real. W3C WebAuthn Level 2,
// "none" attestation, ES256 (P-256), the format every phone uses.
import { createHash, generateKeyPairSync, randomBytes, sign, type KeyObject } from "node:crypto";

const b64 = (b: Uint8Array) => Buffer.from(b).toString("base64url");
const sha256 = (b: Uint8Array | string) => createHash("sha256").update(b).digest();

/** The smallest CBOR writer the attestation needs: whole numbers, text, bytes and maps. */
function cbor(v: number | string | Uint8Array | Map<number | string, unknown>): Buffer {
  const head = (major: number, n: number) => n < 24 ? Buffer.from([(major << 5) | n])
    : n < 256 ? Buffer.from([(major << 5) | 24, n]) : Buffer.from([(major << 5) | 25, n >> 8, n & 255]);
  if (typeof v === "number") return v >= 0 ? head(0, v) : head(1, -1 - v);
  if (typeof v === "string") { const b = Buffer.from(v, "utf8"); return Buffer.concat([head(3, b.length), b]); }
  if (v instanceof Uint8Array) return Buffer.concat([head(2, v.length), v]);
  return Buffer.concat([head(5, v.size), ...[...v].flatMap(([k, x]) => [cbor(k), cbor(x as never)])]);
}

type CreateOptions = { challenge: string; rp: { id?: string }; user: { id: string } };
type GetOptions = { challenge: string; rpId?: string };

/** One phone's passkey for one account: made by create(), used by get(). */
export class SoftPasskey {
  readonly credentialId = randomBytes(32);
  private readonly key: KeyObject;
  private readonly publicKey: { x: string; y: string };
  private userHandle = "";
  private count = 0;
  readonly origin: string;
  constructor(origin: string) {
    this.origin = origin;
    const pair = generateKeyPairSync("ec", { namedCurve: "P-256" });
    this.key = pair.privateKey;
    const jwk = pair.publicKey.export({ format: "jwk" }) as { x: string; y: string };
    this.publicKey = { x: jwk.x, y: jwk.y };
  }

  private clientData(type: "webauthn.create" | "webauthn.get", challenge: string) {
    return Buffer.from(JSON.stringify({ type, challenge, origin: this.origin, crossOrigin: false }));
  }

  /** What navigator.credentials.create() answers, as JSON (RegistrationResponseJSON). */
  create(options: CreateOptions) {
    const rpId = options.rp.id ?? new URL(this.origin).hostname;
    this.userHandle = options.user.id;
    const cose = cbor(new Map<number, unknown>([[1, 2], [3, -7], [-1, 1],
      [-2, Buffer.from(this.publicKey.x, "base64url")], [-3, Buffer.from(this.publicKey.y, "base64url")]]));
    const len = Buffer.from([this.credentialId.length >> 8, this.credentialId.length & 255]);
    // flags: user present, user verified (Face ID), attested credential data
    const authData = Buffer.concat([sha256(rpId), Buffer.from([0x45]), Buffer.alloc(4), Buffer.alloc(16), len, this.credentialId, cose]);
    const attestationObject = cbor(new Map<string, unknown>([["fmt", "none"], ["attStmt", new Map()], ["authData", authData]]));
    return { id: b64(this.credentialId), rawId: b64(this.credentialId), type: "public-key" as const, authenticatorAttachment: "platform" as const,
      clientExtensionResults: {},
      response: { clientDataJSON: b64(this.clientData("webauthn.create", options.challenge)), attestationObject: b64(attestationObject),
        transports: ["internal" as const] } };
  }

  /** What navigator.credentials.get() answers, as JSON (AuthenticationResponseJSON). `tamper` breaks the signature. */
  get(options: GetOptions, tamper = false) {
    const rpId = options.rpId ?? new URL(this.origin).hostname;
    this.count += 1;
    const counter = Buffer.alloc(4); counter.writeUInt32BE(this.count);
    const authData = Buffer.concat([sha256(rpId), Buffer.from([0x05]), counter]);
    const clientDataJSON = this.clientData("webauthn.get", options.challenge);
    const signature = sign("sha256", Buffer.concat([authData, sha256(clientDataJSON)]), this.key);
    if (tamper) signature[signature.length - 1] ^= 1;
    return { id: b64(this.credentialId), rawId: b64(this.credentialId), type: "public-key" as const, authenticatorAttachment: "platform" as const,
      clientExtensionResults: {},
      response: { authenticatorData: b64(authData), clientDataJSON: b64(clientDataJSON), signature: b64(signature), userHandle: this.userHandle } };
  }
}
