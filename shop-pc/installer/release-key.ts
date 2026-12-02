// shop-pc/installer/release-key.ts — makes Fasolya's release key, once, run by the owner of Fasolya on their own computer
// (CLAUDE.md section 2, Releases and updates: every release is signed, and the shop PC checks it):
//   - the public half goes into the repo (shop-pc/installer/release-key.pub): every installer puts it beside the launcher,
//     and every shop PC refuses a release list it did not sign;
//   - the private half is printed once, to paste into the GitHub repository's secret RELEASE_SIGNING_KEY (Settings →
//     Secrets and variables → Actions, in the "release" environment). It is never written to a file, the repo, Supabase or
//     any shop PC.
// Why the owner and not an agent: the private half can make every shop PC install anything. If it ever leaks, a new key needs
// a new install on every shop PC, since the old public half is the one they trust (CLAUDE.md section 2, Known risks).
// Usage: node shop-pc/installer/release-key.ts        (refuses to replace a key already made)
import { generateKeyPairSync } from "node:crypto";
import { existsSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const pubFile = fileURLToPath(new URL("./release-key.pub", import.meta.url));
if (existsSync(pubFile)) {
  console.error("A release key exists already (shop-pc/installer/release-key.pub). Replacing it means reinstalling every shop PC.");
  process.exit(1);
}
const { publicKey, privateKey } = generateKeyPairSync("ed25519");
writeFileSync(pubFile, publicKey.export({ type: "spki", format: "pem" }).toString());
console.log("The public half is in shop-pc/installer/release-key.pub: commit it.\n");
console.log("Paste ALL of the lines below into the GitHub secret RELEASE_SIGNING_KEY (environment \"release\"), then clear this window:\n");
console.log(privateKey.export({ type: "pkcs8", format: "pem" }).toString());
