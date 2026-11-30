// scripts/make-signing-key.mjs — makes the key the cloud's signing function (cloud/functions/staff-login) signs logins
// with: an ES256 private key as JWK, with a new kid. Supabase never hands out a private key it made, so the owner makes
// this one and imports it into the project's JWT Signing Keys, then sets it as the function's secret
// FASOLYA_JWT_PRIVATE_KEY (cloud/functions/README.md). Run on the owner's own computer:
//   node scripts/make-signing-key.mjs dev        (or: prod)
// It writes the key to a file in the home folder that only this user may read, and prints only its kid: the key can
// sign a login for any business, so it never goes on screen, into the repo or into a chat.
import { generateKeyPairSync, randomUUID } from "node:crypto";
import { writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const name = process.argv[2];
if (!/^[a-z]+$/.test(name ?? "")) { console.error("say which project the key is for: node scripts/make-signing-key.mjs dev"); process.exit(1); }
const { privateKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
const jwk = { ...privateKey.export({ format: "jwk" }), kid: randomUUID() };   // kty, crv, x, y, d: what Supabase imports
const file = join(homedir(), `fasolya-${name}-signing-key.json`);
writeFileSync(file, JSON.stringify(jwk, null, 2), { mode: 0o600, flag: "wx" });   // never over an older key
console.log(`saved to ${file} (kid ${jwk.kid})`);
