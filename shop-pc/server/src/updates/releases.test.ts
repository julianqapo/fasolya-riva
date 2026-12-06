// shop-pc/server/src/updates/releases.test.ts — what a shop PC trusts about a new version (releases.ts): only a list signed with
// Fasolya's release key; the newest version not withdrawn, never an older one unless this one was withdrawn; a package
// unpacked only inside its own folder.
import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync, sign } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, rmSync, statSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { gzipSync } from "node:zlib";
import { chooseVersion, compareVersions, readSignedList, runtimeOf, sha256, sha256Aside, untarGz, type ReleaseList } from "./releases.ts";

const keys = generateKeyPairSync("ed25519");
const pub = keys.publicKey.export({ type: "spki", format: "pem" }).toString();
const file = (n: string) => ({ name: n, size: 10, sha256: sha256(Buffer.from(n)) });
const list: ReleaseList = { releases: [
  { version: "1.0.0", date: "2026-12-01", files: { "win32-x64": file("a"), "linux-x64": file("b") } },
  { version: "1.1.0", date: "2026-12-05", files: { "win32-x64": file("c"), "linux-x64": file("d") } },
  { version: "1.10.0", date: "2026-12-20", files: { "linux-x64": file("e") } },
] };
const bytes = Buffer.from(JSON.stringify(list));

test("versions compare by their numbers", () => {
  assert.ok(compareVersions("1.10.0", "1.9.0") > 0);
  assert.equal(compareVersions("2.0.0", "2.0.0"), 0);
  assert.throws(() => compareVersions("1.0", "1.0.0"));
  assert.throws(() => compareVersions("1.0.0-beta", "1.0.0"));
});

test("only a list signed with the release key is read", () => {
  assert.equal(readSignedList(bytes, sign(null, bytes, keys.privateKey), pub).releases.length, 3);
  const other = generateKeyPairSync("ed25519");
  assert.throws(() => readSignedList(bytes, sign(null, bytes, other.privateKey), pub), /not signed/, "another key");
  const changed = Buffer.from(JSON.stringify({ releases: [{ ...list.releases[0], version: "9.9.9" }] }));
  assert.throws(() => readSignedList(changed, sign(null, bytes, keys.privateKey), pub), /not signed/, "a list changed after signing");
  assert.throws(() => readSignedList(bytes, Buffer.alloc(64), pub), /not signed/, "no real signature");
  const bad = Buffer.from(JSON.stringify({ releases: [{ version: "1.0.0", date: "x", files: { "linux-x64": { name: "../x", size: 1, sha256: "a".repeat(64) } } }] }));
  assert.throws(() => readSignedList(bad, sign(null, bad, keys.privateKey), pub), /not one/, "a file name that is a path");
});

test("the newest not withdrawn, for this platform; never older, unless this one was withdrawn", () => {
  assert.equal(chooseVersion(list, "1.0.0", "linux-x64")?.version, "1.10.0");
  assert.equal(chooseVersion(list, "1.0.0", "win32-x64")?.version, "1.1.0", "1.10.0 has no Windows package");
  assert.equal(chooseVersion(list, "1.10.0", "linux-x64"), null, "the newest already: stay");
  assert.equal(chooseVersion(list, "2.0.0", "linux-x64"), null, "never an older one (a pushed old version with a known bug)");
  const withdrawn: ReleaseList = { releases: list.releases.map((r) => (r.version === "1.10.0" ? { ...r, withdrawn: true } : r)) };
  assert.equal(chooseVersion(withdrawn, "1.10.0", "linux-x64")?.version, "1.1.0", "this one withdrawn: back to the one before");
  assert.equal(chooseVersion(withdrawn, "1.0.0", "linux-x64")?.version, "1.1.0", "a withdrawn one is never installed");
});

/** One tar entry (ustar), for packages made by hand in these tests. */
function entry(name: string, body: string, type = "0") {
  const h = Buffer.alloc(512);
  h.write(name, 0, "utf8");
  h.write("0000644\0", 100); h.write("0000000\0", 108); h.write("0000000\0", 116);
  h.write(Buffer.byteLength(body).toString(8).padStart(11, "0") + "\0", 124);
  h.write("00000000000\0", 136); h.write("        ", 148); h.write(type, 156); h.write("ustar\0", 257); h.write("00", 263);
  let sum = 0; for (const b of h) sum += b;
  h.write(sum.toString(8).padStart(6, "0") + "\0 ", 148);
  const data = Buffer.alloc(Math.ceil(Buffer.byteLength(body) / 512) * 512); data.write(body);
  return Buffer.concat([h, data]);
}

test("a package unpacks only inside its folder, files and folders only", async () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-untar-"));
  try {
    // a real package as the build makes it (long paths need pax), unpacked whole
    const src = join(dir, "src"), deep = "node_modules/@napi-rs/" + "x".repeat(90) + "/lib";
    mkdirSync(join(src, deep), { recursive: true });
    writeFileSync(join(src, deep, "index.js"), "ok");
    writeFileSync(join(src, "run.sh"), "#!/bin/sh\n", { mode: 0o755 });
    execFileSync("tar", ["--format=pax", "-czf", join(dir, "p.tar.gz"), "-C", src, "."]);
    const out = join(dir, "out");
    assert.ok(await untarGz(readFileSync(join(dir, "p.tar.gz")), out) >= 2);
    assert.equal(readFileSync(join(out, deep, "index.js"), "utf8"), "ok", "a path over 100 characters");
    if (process.platform !== "win32") assert.ok(statSync(join(out, "run.sh")).mode & 0o100, "the execute bit kept");
    // made by hand: a path out of the folder, an absolute path, a link
    for (const [name, type] of [["../evil.txt", "0"], ["a/../../evil.txt", "0"], ["/tmp/evil.txt", "0"], ["link", "2"]]) {
      const pkg = gzipSync(Buffer.concat([entry(name, "x", type), Buffer.alloc(1024)]));
      await assert.rejects(untarGz(pkg, join(dir, "bad")), /outside|not a file/, `refused: ${name}`);
    }
    assert.equal(existsSync(join(dir, "evil.txt")), false, "nothing written outside");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("unpacking a big package never holds the program up: it goes on answering meanwhile", async () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-untar-"));
  try {
    const gz = gzipSync(Buffer.concat([...Array.from({ length: 1500 }, (_, i) => entry(`d${i % 40}/f${i}.js`, "x".repeat(20_000), "0")), Buffer.alloc(1024)]));
    let answered = 0;
    const others = setInterval(() => { answered++; }, 1);
    try { assert.equal(await untarGz(gz, join(dir, "out")), 1500); assert.equal(await sha256Aside(gz), sha256(gz)); }
    finally { clearInterval(others); }
    assert.ok(answered > 10, `the program worked ${answered} times while it unpacked`);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("the runtime pieces a list names are checked like its files: a known kind, a version, a plain file name", () => {
  const signed = (runtime: unknown) => {
    const b = Buffer.from(JSON.stringify({ releases: [{ ...list.releases[0], runtime }] }));
    return () => readSignedList(b, sign(null, b, keys.privateKey), pub);
  };
  const node = { version: "24.23.0", ...file("fasolya-node-24.23.0-linux-x64.tar.gz") };
  assert.equal(signed({ "linux-x64": { node }, "win32-x64": { postgres: { ...node, version: "17.12-2" } } })().releases[0].runtime?.["linux-x64"]?.node?.version, "24.23.0");
  assert.throws(signed({ "linux-x64": { python: node } }), /runtime that is not one/, "an unknown kind");
  assert.throws(signed({ "linux-x64": { node: { ...node, version: "../../x" } } }), /runtime that is not one/, "a version that is a path");
  assert.throws(signed({ "linux-x64": { node: { ...node, name: "../node.tar.gz" } } }), /not one/, "a file name that is a path");
});

test("a version folder's runtime.json: only known kinds with real versions are read", () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-rt-"));
  try {
    assert.deepEqual(runtimeOf(dir), {}, "an older version: none");
    writeFileSync(join(dir, "runtime.json"), JSON.stringify({ node: "24.23.0", postgres: "17.12-2", python: "3.12.0" }));
    assert.deepEqual(runtimeOf(dir), { node: "24.23.0", postgres: "17.12-2" });
    writeFileSync(join(dir, "runtime.json"), JSON.stringify({ node: "../../bin" }));
    assert.deepEqual(runtimeOf(dir), {});
  } finally { rmSync(dir, { recursive: true, force: true }); }
});
