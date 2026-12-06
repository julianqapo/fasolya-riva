// shop-pc/server/src/tablets/key.ts — THE LOCAL KEY (TOKEN SIGNING RULE, design notes): made once on this PC, kept in one file
// only this program reads, never sent anywhere. It signs the staff logins of this PC's own database (hybrid mode); the
// cloud never accepts those. This PC's secret for the cloud is worked out from it too (pairing.ts, SHOP PC SECRET RULE): a
// machine without this file is not this PC.
import { randomBytes } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";

/** Reads the key, or makes it the first time (32 random bytes). Owner-only file rights, so other users of the PC cannot
 *  read it. A key file that is too short stops the start: a short key could be guessed. */
export function loadLocalKey(file: string): string {
  try {
    const key = readFileSync(file, "utf8").trim();
    if (key.length < 40) throw new Error(`the local key in ${file} is too short`);
    return key;
  } catch (e) {
    if ((e as NodeJS.ErrnoException).code !== "ENOENT") throw e;
    mkdirSync(dirname(file), { recursive: true, mode: 0o700 });
    const key = randomBytes(32).toString("base64url");
    // forced to the disk: a power cut now must not leave an empty key, which would stop every later start
    writeFileSync(file, key + "\n", { mode: 0o600, flag: "wx", flush: true });
    return key;
  }
}
