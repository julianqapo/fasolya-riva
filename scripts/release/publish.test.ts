// scripts/release/publish.test.ts — the release list the workflow publishes (publish.ts): a version added once and never
// twice, newest first; a withdrawal only of a published version, never of the last one; a signature the shop PC accepts
// (releases.ts), over the exact bytes uploaded.
import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync } from "node:crypto";
import { addRelease, signList, withdraw } from "./publish.ts";
import { chooseVersion, readSignedList } from "../../shop-pc/server/src/releases.ts";

const f = { "linux-x64": { name: "a.tar.gz", size: 1, sha256: "a".repeat(64) } };

test("a version is added once, newest first; withdrawn only when published and never the last", () => {
  let list = addRelease({ releases: [] }, { version: "1.0.0", date: "2026-12-01", files: f });
  list = addRelease(list, { version: "1.2.0", date: "2026-12-03", files: f });
  list = addRelease(list, { version: "1.1.0", date: "2026-12-02", files: f });
  assert.deepEqual(list.releases.map((r) => r.version), ["1.2.0", "1.1.0", "1.0.0"]);
  assert.throws(() => addRelease(list, { version: "1.1.0", date: "x", files: f }), /published already/);
  const w = withdraw(list, "1.2.0");
  assert.equal(chooseVersion(w, "1.2.0", "linux-x64")?.version, "1.1.0", "PCs on 1.2.0 go back to 1.1.0");
  assert.throws(() => withdraw(list, "9.9.9"), /never published/);
  assert.throws(() => withdraw(withdraw(withdraw(list, "1.2.0"), "1.1.0"), "1.0.0"), /no version would be left/);
});

test("the signature is over the exact bytes uploaded, and the shop PC accepts it", () => {
  const k = generateKeyPairSync("ed25519");
  const list = addRelease({ releases: [] }, { version: "1.0.0", date: "2026-12-01", files: f });
  const { bytes, signature } = signList(list, k.privateKey.export({ type: "pkcs8", format: "pem" }).toString());
  assert.equal(readSignedList(bytes, signature, k.publicKey.export({ type: "spki", format: "pem" }).toString()).releases[0].version, "1.0.0");
});
