// shop-pc/installer/build.test.ts — the version sent to the shops holds exactly the packages our tests ran on (build.ts:
// installPackages), for each system, and a package that is not the one on the list stops the build. Real installs from npm's
// registry (a few seconds); skipped without internet.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { installPackages, type Platform } from "./build.ts";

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
