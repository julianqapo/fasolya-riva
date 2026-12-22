// scripts/release/publish.test.ts — the release list the workflow publishes (publish.ts): a version added once and never
// twice, newest first; a withdrawal only of a published version, never of the last one; a signature the shop PC accepts
// (releases.ts), over the exact bytes uploaded.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { generateKeyPairSync } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { addRelease, samePiece, signList, withdraw } from "./publish.ts";
import { chooseVersion, readSignedList } from "../../shop-pc/server/src/updates/releases.ts";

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

test("the runtime a version was built on goes into the signed list with it; older versions keep having none", () => {
  const k = generateKeyPairSync("ed25519");
  const node = { version: "24.23.0", name: "fasolya-node-24.23.0-linux-x64.tar.gz", size: 1, sha256: "b".repeat(64) };
  let list = addRelease({ releases: [] }, { version: "1.0.0", date: "2026-12-01", files: f });
  list = addRelease(list, { version: "1.1.0", date: "2026-12-02", files: f, runtime: { "linux-x64": { node } } });
  const { bytes, signature } = signList(list, k.privateKey.export({ type: "pkcs8", format: "pem" }).toString());
  const read = readSignedList(bytes, signature, k.publicKey.export({ type: "spki", format: "pem" }).toString());
  assert.deepEqual(read.releases.find((r) => r.version === "1.1.0")?.runtime, { "linux-x64": { node } });
  assert.equal("runtime" in read.releases.find((r) => r.version === "1.0.0")!, false);
});

test("the installers a shop downloads are listed with their version; the shop PCs still accept the list", () => {
  const k = generateKeyPairSync("ed25519");
  const setup = { name: "Fasolya-Setup-1.0.0.exe", size: 70_000_000, sha256: "c".repeat(64) };
  const list = addRelease({ releases: [] }, { version: "1.0.0", date: "2026-12-01", files: f, installers: { "win32-x64": setup } });
  const { bytes, signature } = signList(list, k.privateKey.export({ type: "pkcs8", format: "pem" }).toString());
  const read = readSignedList(bytes, signature, k.publicKey.export({ type: "spki", format: "pem" }).toString());
  assert.deepEqual(read.releases[0].installers, { "win32-x64": setup });
  assert.equal(chooseVersion(read, "0.9.0", "linux-x64")?.version, "1.0.0");
});

test("a runtime piece packed again on another day is the same piece; one with other files inside is not", () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-publish-test-"));
  try {
    const pack = (name: string, files: Record<string, string>, day: string) => {
      mkdirSync(join(dir, name));
      for (const [f, text] of Object.entries(files)) { writeFileSync(join(dir, name, f), text); utimesSync(join(dir, name, f), new Date(day), new Date(day)); }
      execFileSync("tar", ["-czf", join(dir, `${name}.tar.gz`), "-C", join(dir, name), "."]);
      return readFileSync(join(dir, `${name}.tar.gz`));
    };
    const first = pack("first", { "node.exe": "24.23.0" }, "2026-12-20"), again = pack("again", { "node.exe": "24.23.0" }, "2026-12-21");
    assert.notDeepEqual(first, again, "the packages' own bytes differ: what stopped release 1.0.1");
    assert.equal(samePiece(first, again), true);
    assert.equal(samePiece(first, pack("changed", { "node.exe": "24.23.1" }, "2026-12-20")), false);
    assert.equal(samePiece(first, pack("more", { "node.exe": "24.23.0", "extra.dll": "x" }, "2026-12-20")), false);
    assert.throws(() => samePiece(first, Buffer.from("not a package")), "a damaged one is refused, never taken for the same");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});
