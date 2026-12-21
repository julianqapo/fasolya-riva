// shop-pc/installer/build.test.ts — the version sent to the shops holds exactly the packages our tests ran on (build.ts:
// installPackages), for each system, and a package that is not the one on the list stops the build. Real installs from npm's
// registry (a few seconds); skipped without internet.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync } from "node:fs";
import { isAbsolute, join } from "node:path";
import { tmpdir } from "node:os";
import { installPackages, makensisArgs, neededPackages, type Platform } from "./build.ts";

const online = await fetch("https://registry.npmjs.org/ws", { method: "HEAD", signal: AbortSignal.timeout(5_000) }).then((r) => r.ok, () => false);
const skip = online ? false : "npm's registry cannot be reached";
const lock = () => JSON.parse(readFileSync(new URL("../../package-lock.json", import.meta.url), "utf8")) as { lockfileVersion: number; packages: Record<string, { version: string; integrity: string }> };
const inFolder = (run: (dir: string) => void) => { const dir = mkdtempSync(join(tmpdir(), "fasolya-pkg-")); try { run(dir); } finally { rmSync(dir, { recursive: true, force: true }); } };

test("each system gets the tested versions, its own ticket-drawing files, and nothing of the apps", { skip }, () => {
  const tested = lock().packages, version = (dir: string, name: string) => (JSON.parse(readFileSync(join(dir, "node_modules", name, "package.json"), "utf8")) as { version: string }).version;
  for (const [platform, canvas] of [["win32-x64", "canvas-win32-x64-msvc"], ["linux-x64", "canvas-linux-x64-gnu"], ["linux-arm64", "canvas-linux-arm64-gnu"]] as [Platform, string][]) inFolder((dir) => {
    installPackages(platform, "1.0.0", dir);
    for (const name of Object.keys((JSON.parse(readFileSync(join(dir, "package.json"), "utf8")) as { dependencies: object }).dependencies)) {
      assert.equal(version(dir, name), tested[`node_modules/${name}`].version, `${platform}: ${name}`);
    }
    assert.deepEqual(readdirSync(join(dir, "node_modules", "@napi-rs")).sort(), ["canvas", canvas]);
    for (const x of ["next", "typescript", "@types", ".bin"]) assert.ok(!existsSync(join(dir, "node_modules", x)), x);
    assert.ok(!existsSync(join(dir, "package-lock.json")));
  });
});

test("a package whose content is not the listed one, or one the list does not have: the build stops", { skip }, () => {
  const changed = lock();
  changed.packages["node_modules/pg"].integrity = `sha512-${Buffer.alloc(64, 1).toString("base64")}`;
  inFolder((dir) => assert.throws(() => installPackages("linux-x64", "1.0.0", dir, changed)));
  const missing = lock();
  delete missing.packages["node_modules/pg"];
  inFolder((dir) => assert.throws(() => installPackages("linux-x64", "1.0.0", dir, missing)));
});

// before, the build gave npm the repo's whole list and left it to npm to drop what the program does not need; npm 10 dropped
// nothing, so the shop PC's version carried Next.js and React, and this test passed on one computer only
test("the list given to npm holds only what the program needs, found as Node.js finds it, whatever npm's version (no internet needed)", () => {
  const packages = {
    "node_modules/a": { version: "1.0.0", dependencies: { b: "^1" }, optionalDependencies: { gone: "^1" }, peerDependencies: { p: "^1", q: "^1" },
      peerDependenciesMeta: { q: { optional: true } } },
    "node_modules/b": { version: "1.0.0", dependencies: { c: "^2" } },
    "node_modules/b/node_modules/c": { version: "2.0.0" },   // b's own copy, found before the one at the top
    "node_modules/c": { version: "1.0.0" },
    "node_modules/p": { version: "1.0.0" },
    "node_modules/q": { version: "1.0.0" },   // an optional peer nobody asks for itself
    "node_modules/next": { version: "16.0.0", dependencies: { c: "^1" } },   // an app's package, not the program's
    "node_modules/@fasolya/ui": { version: "1.0.0", link: true },
  };
  assert.deepEqual(Object.keys(neededPackages({ a: "^1" }, packages)).sort(),
    ["node_modules/a", "node_modules/b", "node_modules/b/node_modules/c", "node_modules/p"]);
  assert.ok(!neededPackages({ a: "^1" }, packages)["node_modules/c"], "the top c is only the app's");
  assert.throws(() => neededPackages({ missing: "^1" }, packages), /not in package-lock.json/, "a package the list does not have stops the build");
  // the repo's real list: the program's packages are there, the apps' are not
  const real = neededPackages((JSON.parse(readFileSync(new URL("../server/package.json", import.meta.url), "utf8")) as { dependencies: Record<string, string> }).dependencies, lock().packages);
  for (const x of ["node_modules/pg", "node_modules/ws", "node_modules/@napi-rs/canvas"]) assert.ok(real[x], x);
  for (const x of ["node_modules/next", "node_modules/react", "node_modules/typescript"]) assert.ok(!real[x], x);
});

// makensis reads a relative path from fasolya.nsi's own folder, so the release's dist/shop-pc found no file to pack: the
// staging folder and Setup.exe are always given as full paths.
test("makensis gets the staging folder and Setup.exe as full paths", () => {
  const args = makensisArgs("1.0.0", "dist/shop-pc/.work/win", "dist/shop-pc/Fasolya-Setup-1.0.0.exe");
  for (const name of ["STAGE", "OUT"]) {
    const arg = args.find((a) => a.startsWith(`-D${name}=`));
    assert.ok(arg && isAbsolute(arg.slice(name.length + 3)), `${name} is a full path: ${arg}`);
  }
  assert.ok(args.includes(`-DSTAGE=${join(process.cwd(), "dist/shop-pc/.work/win")}`));
});
