// shop-pc/installer/run.test.ts — the launcher (run.mjs): it starts the version asked for next, goes back to the one before
// when a new one stops at once (and sets it aside), deletes older versions only once the new one works, and starts a
// stopped program again.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { launch, readEnvFile, SWAP } from "./run.mjs";

function folder(versions: string[], current: string) {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-run-"));
  for (const v of versions) mkdirSync(join(dir, v));
  writeFileSync(join(dir, "current"), current);
  return dir;
}

test("config.env: KEY=VALUE lines, comments skipped, values kept whole", () => {
  assert.deepEqual(readEnvFile("# the shop PC\nFASOLYA_DB_URL=postgres://a:b=c@h/d\n\nX=\n  lower=no\n"), { FASOLYA_DB_URL: "postgres://a:b=c@h/d", X: "" });
});

test("an update: the next version starts; once it works, the older ones go, the one before stays", async () => {
  const dir = folder(["1.0.0", "1.1.0", "1.2.0"], "1.1.0");
  try {
    writeFileSync(join(dir, "next"), "1.2.0");
    let t = 0;
    const ran: string[] = [];
    await launch({ versionsDir: dir, rounds: 2, log: () => undefined, wait: async () => undefined, now: () => t,
      start: async (v: string) => { ran.push(v); t += ran.length === 1 ? 3 * 60_000 : 10; return ran.length === 1 ? 0 : SWAP; } });
    assert.deepEqual(ran, ["1.2.0", "1.2.0"]);
    assert.equal(readFileSync(join(dir, "current"), "utf8"), "1.2.0");
    assert.equal(readFileSync(join(dir, "previous"), "utf8"), "1.1.0");
    assert.equal(existsSync(join(dir, "1.0.0")), false, "the oldest deleted once the new one ran 2 minutes");
    assert.ok(existsSync(join(dir, "1.1.0")), "the one before kept, to go back to");
    assert.equal(existsSync(join(dir, "next")), false);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("a new version that stops at once (a failed migration): back to the one before, set aside, nothing deleted", async () => {
  const dir = folder(["1.0.0", "1.1.0"], "1.0.0");
  try {
    writeFileSync(join(dir, "next"), "1.1.0");
    let t = 0;
    const ran: string[] = [];
    await launch({ versionsDir: dir, rounds: 2, log: () => undefined, wait: async () => undefined, now: () => t,
      start: async (v: string) => { ran.push(v); t += 5_000; return ran.length === 1 ? 1 : SWAP; } });
    assert.deepEqual(ran, ["1.1.0", "1.0.0"], "it went back");
    assert.equal(readFileSync(join(dir, "current"), "utf8"), "1.0.0");
    assert.ok(JSON.parse(readFileSync(join(dir, "bad.json"), "utf8"))["1.1.0"] > 0, "1.1.0 set aside (the updater skips it for a day)");
    assert.ok(existsSync(join(dir, "1.1.0")) && existsSync(join(dir, "1.0.0")), "nothing deleted");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("a program that stops on a normal day starts again, waiting a little longer each time", async () => {
  const dir = folder(["1.0.0"], "1.0.0");
  try {
    const waits: number[] = [];
    await launch({ versionsDir: dir, rounds: 4, log: () => undefined, now: () => 0, wait: async (ms: number) => { waits.push(ms); },
      start: async () => 1 });
    assert.deepEqual(waits, [1000, 2000, 4000, 8000]);
    assert.equal(readFileSync(join(dir, "current"), "utf8"), "1.0.0", "never goes back without an update to go back from");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});
