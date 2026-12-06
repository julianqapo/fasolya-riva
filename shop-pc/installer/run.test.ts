// shop-pc/installer/run.test.ts — the launcher (run.mjs): it starts the version asked for next, goes back to the one before
// when a new one stops before it said it works (and sets it aside), however slow its start, also after the computer restarted;
// deletes older versions only when the one to go back to works; starts a stopped program again, but not when the launcher itself
// was told to stop (the computer shuts down); and a power cut during an update never leaves it with nothing to run. Each version runs on the Node.js its runtime.json names, and a runtime piece goes
// once no kept version names it; a folder fetched in the last minutes is never deleted (the updater may be writing it).
import { test } from "node:test";
import { spawn } from "node:child_process";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, readFileSync, rmSync, utimesSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { launch, launcherState, nodeFor, readEnvFile, runtimeRoot, SWAP } from "./run.mjs";
import { markWorks } from "../server/src/updates/updates.ts";

const anHourAgo = () => new Date(Date.now() - 60 * 60_000);

function folder(versions: string[], current: string) {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-run-"));
  for (const v of versions) { mkdirSync(join(dir, v)); utimesSync(join(dir, v), anHourAgo(), anHourAgo()); }
  writeFileSync(join(dir, "current"), current);
  return dir;
}

test("config.env: KEY=VALUE lines, comments skipped, values kept whole", () => {
  assert.deepEqual(readEnvFile("# the shop PC\nFASOLYA_DB_URL=postgres://a:b=c@h/d\n\nX=\n  lower=no\n"), { FASOLYA_DB_URL: "postgres://a:b=c@h/d", X: "" });
});

test("an update: the next version starts and the one before stays; older ones go, unless the one before never said it works", async () => {
  for (const proven of [true, false]) {
    const dir = folder(["1.0.0", "1.1.0", "1.2.0"], "1.1.0");
    try {
      if (proven) markWorks(dir, "1.1.0");
      writeFileSync(join(dir, "next"), "1.2.0");
      const ran: string[] = [];
      await launch({ versionsDir: dir, rounds: 1, log: () => undefined, wait: async () => undefined,
        start: async (v: string) => { ran.push(v); return SWAP; } });
      assert.deepEqual(ran, ["1.2.0"]);
      assert.equal(readFileSync(join(dir, "current"), "utf8"), "1.2.0");
      assert.equal(readFileSync(join(dir, "previous"), "utf8"), "1.1.0");
      assert.equal(existsSync(join(dir, "1.0.0")), !proven, "the oldest goes only when the one to go back to works");
      assert.ok(existsSync(join(dir, "1.1.0")) && existsSync(join(dir, "1.2.0")), "the new one and the one before it stay");
      assert.equal(existsSync(join(dir, "next")), false);
    } finally { rmSync(dir, { recursive: true, force: true }); }
  }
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

test("a slow start is not a working one: it stops after 3 minutes, before it said it works, and the one before runs again", async () => {
  const dir = folder(["1.0.0", "1.1.0", "1.2.0"], "1.1.0");
  try {
    writeFileSync(join(dir, "next"), "1.2.0");
    let t = 0;
    const ran: string[] = [];
    await launch({ versionsDir: dir, rounds: 2, log: () => undefined, wait: async () => undefined, now: () => t,
      start: async (v: string) => { ran.push(v); t += 3 * 60_000; return ran.length === 1 ? 1 : SWAP; } });
    assert.deepEqual(ran, ["1.2.0", "1.1.0"], "it went back");
    assert.ok(JSON.parse(readFileSync(join(dir, "bad.json"), "utf8"))["1.2.0"] > 0, "set aside");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("the computer restarts while a new version is still tried: it fails then, and the one before runs again", async () => {
  const dir = folder(["1.0.0", "1.1.0"], "1.0.0");
  try {
    markWorks(dir, "1.0.0");
    writeFileSync(join(dir, "next"), "1.1.0");
    // the power goes: this launcher never sees the program stop
    void launch({ versionsDir: dir, log: () => undefined, start: () => new Promise<number>(() => undefined) });
    assert.equal(readFileSync(join(dir, "current"), "utf8"), "1.1.0");
    const ran: string[] = [];
    await launch({ versionsDir: dir, rounds: 2, log: () => undefined, wait: async () => undefined,
      start: async (v: string) => { ran.push(v); return 1; } });
    assert.deepEqual(ran, ["1.1.0", "1.0.0"], "the new launcher still knew it was new");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("a version that said it works and stops weeks later is started again, never left for the one before", async () => {
  const dir = folder(["1.0.0", "1.1.0"], "1.0.0");
  try {
    writeFileSync(join(dir, "next"), "1.1.0");
    const ran: string[] = [];
    await launch({ versionsDir: dir, rounds: 3, log: () => undefined, wait: async () => undefined,
      start: async (v: string) => { ran.push(v); markWorks(dir, v); return 1; } });
    assert.deepEqual(ran, ["1.1.0", "1.1.0", "1.1.0"]);
    assert.equal(existsSync(join(dir, "bad.json")), false);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

// the shop PC was given to another business (lifecycle.ts: onOtherBusiness): the program asks to start once more, with no new version
test("the program asks for a new start and no new version waits: the same one, at once, and never called bad", async () => {
  const dir = folder(["1.0.0", "1.1.0"], "1.1.0");
  try {
    writeFileSync(join(dir, "previous"), "1.0.0");   // updated a minute ago: 1.1.0 has not said it works yet
    const ran: string[] = [], waits: number[] = [];
    await launch({ versionsDir: dir, rounds: 2, log: () => undefined, now: () => 0, wait: async (ms: number) => { waits.push(ms); },
      start: async (v: string) => { ran.push(v); return SWAP; } });
    assert.deepEqual([ran, waits], [["1.1.0", "1.1.0"], []]);
    assert.equal(existsSync(join(dir, "bad.json")), false);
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

test("a power cut damaged the note of what to run: the last version that worked runs, else the one before, else the newest here", async () => {
  // what a power cut leaves: nothing, half a number, zeros, or no file at all
  for (const damaged of ["", "1.", "\0\0\0\0\0", "9.9.9", null]) {
    for (const [works, previous, runs] of [["1.9.0", "1.8.0", "1.9.0"], [null, "1.9.0", "1.9.0"], ["\0\0\0", "", "1.10.0"]] as const) {
      const dir = folder(["1.8.0", "1.9.0", "1.10.0"], "");
      try {
        mkdirSync(join(dir, "1.11.0.part"));   // a download in progress is never run
        if (damaged === null) rmSync(join(dir, "current")); else writeFileSync(join(dir, "current"), damaged);
        if (works !== null) writeFileSync(join(dir, "works"), works);
        writeFileSync(join(dir, "previous"), previous);
        const ran: string[] = [];
        await launch({ versionsDir: dir, rounds: 1, log: () => undefined, wait: async () => undefined, start: async (v: string) => { ran.push(v); return SWAP; } });
        assert.deepEqual(ran, [runs], JSON.stringify({ damaged, works, previous }));
        assert.equal(readFileSync(join(dir, "current"), "utf8"), runs, "the note is right again");
      } finally { rmSync(dir, { recursive: true, force: true }); }
    }
  }
});

test("the power goes in the middle of a switch: the new version runs, and can still go back", async () => {
  // 1.1.0 was already named as current, its request not yet removed
  const dir = folder(["1.0.0", "1.1.0"], "1.1.0");
  try {
    writeFileSync(join(dir, "previous"), "1.0.0"); writeFileSync(join(dir, "next"), "1.1.0"); markWorks(dir, "1.0.0");
    const ran: string[] = [];
    await launch({ versionsDir: dir, rounds: 2, log: () => undefined, wait: async () => undefined, start: async (v: string) => { ran.push(v); return 1; } });
    assert.deepEqual(ran, ["1.1.0", "1.0.0"]);
    assert.ok(existsSync(join(dir, "1.0.0")));
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("a new version that cannot even begin (its files were damaged): back to the one before", async () => {
  const dir = folder(["1.0.0", "1.1.0"], "1.0.0");
  try {
    writeFileSync(join(dir, "next"), "1.1.0");
    const ran: string[] = [];
    await launch({ versionsDir: dir, rounds: 2, log: () => undefined, wait: async () => undefined,
      start: async (v: string) => { ran.push(v); if (v === "1.1.0") throw new Error("spawn EACCES"); return SWAP; } });
    assert.deepEqual(ran, ["1.1.0", "1.0.0"]);
    assert.ok(JSON.parse(readFileSync(join(dir, "bad.json"), "utf8"))["1.1.0"] > 0, "set aside");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("a note that cannot be written (the disk is full): the old one stays whole and its version runs", async () => {
  const dir = folder(["1.0.0", "1.1.0"], "1.0.0");
  try {
    writeFileSync(join(dir, "next"), "1.1.0");
    mkdirSync(join(dir, "current.new"));   // a note is written beside the old one first: here that write fails
    const ran: string[] = [];
    await launch({ versionsDir: dir, rounds: 1, log: () => undefined, wait: async () => undefined, start: async (v: string) => { ran.push(v); return SWAP; } });
    assert.deepEqual(ran, ["1.0.0"]);
    assert.equal(readFileSync(join(dir, "current"), "utf8"), "1.0.0");
    assert.equal(existsSync(join(dir, "next")), false, "asked for again by a person, not in a loop");
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

/** The real launcher as the service starts it, running 1.1.0 (an update from 1.0.0 that has not said it works yet): a small
 *  program that writes a line to `starts` each time it starts. Returns once it started. */
async function realLauncher(dir: string, program: string) {
  const versions = join(dir, "versions"), starts = join(dir, "starts");
  for (const v of ["1.0.0", "1.1.0"]) {
    mkdirSync(join(versions, v, "shop-pc", "server", "src"), { recursive: true });
    writeFileSync(join(versions, v, "shop-pc", "server", "src", "main.ts"), program);
  }
  writeFileSync(join(versions, "current"), "1.1.0");
  writeFileSync(join(versions, "previous"), "1.0.0");
  writeFileSync(join(dir, "config.env"), `STARTS=${starts}\n`);
  const launcher = spawn(process.execPath, [join(import.meta.dirname, "run.mjs")], { env: { ...process.env, FASOLYA_DATA_DIR: dir }, stdio: "ignore" });
  const ended = new Promise<number | null>((r) => launcher.on("exit", (code) => r(code)));
  const started = () => existsSync(starts) ? readFileSync(starts, "utf8").trim().split("\n") : [];
  const until = async (n: number) => { for (let i = 0; i < 100 && started().length < n; i++) await new Promise((r) => setTimeout(r, 100)); };
  await until(1);
  return { launcher, ended, started, until, versions };
}
const STARTED = `import { appendFileSync } from "node:fs"; appendFileSync(process.env.STARTS!, process.env.FASOLYA_VERSION + "\\n");\n`;

test("the computer shuts down: the program finishes and the launcher ends with it, never starting it again or calling the new version bad",
  { skip: process.platform === "win32" && "Windows stops a service another way (run.mjs)", timeout: 20_000 }, async (t) => {
    const dir = mkdtempSync(join(tmpdir(), "fasolya-run-"));
    // as main.ts: the stop signal, the last ticket, then a clean end
    const { launcher, ended, started, versions } = await realLauncher(dir, STARTED + `
      process.on("SIGTERM", () => setTimeout(() => { appendFileSync(process.env.STARTS!, "finished\\n"); process.exit(0); }, 300));
      setInterval(() => undefined, 1000);`);
    t.after(() => { launcher.kill("SIGKILL"); rmSync(dir, { recursive: true, force: true }); });
    assert.deepEqual(started(), ["1.1.0"]);
    launcher.kill("SIGTERM");
    const code = await Promise.race([ended, new Promise((r) => setTimeout(() => r("still running"), 4_000))]);
    launcher.kill("SIGTERM");   // the old launcher would leave its second program behind
    assert.equal(code, 0, "the launcher ended");
    assert.deepEqual(started(), ["1.1.0", "finished"], "the program finished its work and was not started again");
    assert.equal(existsSync(join(versions, "bad.json")), false, "the new version is not set aside");
    assert.equal(readFileSync(join(versions, "current"), "utf8"), "1.1.0", "it runs again at the next start");
    assert.equal(readFileSync(join(versions, "previous"), "utf8"), "1.0.0", "and can still go back if it does not work then");
  });

test("a program that ends by itself is still started again by the real launcher", { timeout: 20_000 }, async (t) => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-run-"));
  const { launcher, started, until, versions } = await realLauncher(dir, STARTED + `setTimeout(() => process.exit(1), 100);`);
  t.after(() => { launcher.kill("SIGKILL"); rmSync(dir, { recursive: true, force: true }); });
  await until(3);
  assert.deepEqual(started().slice(0, 3), ["1.1.0", "1.0.0", "1.0.0"], "a new version that crashes goes back, and the old one is started again");
  assert.ok(existsSync(join(versions, "bad.json")));
});

test("the real launcher goes back when the new version's own Node.js is damaged", { timeout: 20_000, skip: process.platform === "win32" && "a file that cannot run is made otherwise there" }, async (t) => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-run-")), node = join(dir, "runtime", "node-24.30.0");
  mkdirSync(node, { recursive: true }); writeFileSync(join(node, "node"), "", { mode: 0o600 });   // half unpacked: it cannot run
  mkdirSync(join(dir, "versions", "1.1.0"), { recursive: true });
  writeFileSync(join(dir, "versions", "1.1.0", "runtime.json"), JSON.stringify({ node: "24.30.0" }));
  const { launcher, started, versions } = await realLauncher(dir, STARTED + "setInterval(() => undefined, 1000);");
  t.after(() => { launcher.kill("SIGTERM"); rmSync(dir, { recursive: true, force: true }); });
  assert.deepEqual(started(), ["1.0.0"]);
  assert.equal(readFileSync(join(versions, "current"), "utf8"), "1.0.0");
});

test("each version runs on the Node.js it names, when this PC has it; else the launcher's own", () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-run-"));
  try {
    const rt = join(dir, "runtime"), v = join(dir, "1.2.0");
    mkdirSync(v); mkdirSync(join(rt, "node-24.30.0"), { recursive: true });
    assert.equal(nodeFor(v, rt, "/own/node", "linux"), "/own/node", "no runtime.json: the launcher's own");
    writeFileSync(join(v, "runtime.json"), JSON.stringify({ node: "24.30.0" }));
    assert.equal(nodeFor(v, rt, "/own/node", "linux"), "/own/node", "named but not on this PC yet");
    writeFileSync(join(rt, "node-24.30.0", "node"), "");
    assert.equal(nodeFor(v, rt, "/own/node", "linux"), join(rt, "node-24.30.0", "node"));
    writeFileSync(join(rt, "node-24.30.0", "node.exe"), "");
    assert.equal(nodeFor(v, rt, "/own/node", "win32"), join(rt, "node-24.30.0", "node.exe"));
    writeFileSync(join(v, "runtime.json"), JSON.stringify({ node: "../../bin/sh" }));
    assert.equal(nodeFor(v, rt, "/own/node", "linux"), "/own/node", "a name that is not a version is ignored");
    assert.equal(runtimeRoot("C:/Program Files/Fasolya", "C:/ProgramData/Fasolya", "win32"), join("C:/Program Files/Fasolya", "runtime"));
    assert.equal(runtimeRoot("/usr/lib/fasolya", "/var/lib/fasolya", "linux"), join("/var/lib/fasolya", "runtime"));
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("cleaning up: a runtime piece goes once no kept version names it; anything fetched in the last minutes stays", () => {
  const root = mkdtempSync(join(tmpdir(), "fasolya-run-"));
  try {
    const versions = join(root, "versions"), rt = join(root, "runtime");
    const make = (path: string, old = true) => { mkdirSync(path, { recursive: true }); if (old) utimesSync(path, anHourAgo(), anHourAgo()); };
    for (const [v, node] of [["1.0.0", "24.20.0"], ["1.1.0", "24.23.0"], ["1.2.0", "24.30.0"]]) {
      make(join(versions, v)); writeFileSync(join(versions, v, "runtime.json"), JSON.stringify({ node })); utimesSync(join(versions, v), anHourAgo(), anHourAgo());
    }
    make(join(versions, "1.3.0"), false);                                    // the updater's download, a minute ago
    for (const n of ["node-24.20.0", "node-24.23.0", "node-24.30.0", "postgres-17.12-2"]) make(join(rt, n));
    make(join(rt, "node-24.31.0"), false);                                   // fetched a minute ago for 1.3.0
    make(join(rt, "postgres-17.11-1"));                                      // what the Windows service runs now
    launcherState(versions, rt, () => "").keepOnly("1.2.0", "1.1.0");
    for (const n of ["postgres-17.11-1", "postgres-17.12-2"]) assert.ok(existsSync(join(rt, n)), "Windows does not say which one runs: none goes");
    launcherState(versions, rt, () => `        BINARY_PATH_NAME   : "${join(rt, "postgres-17.11-1", "bin", "pg_ctl.exe")}" runservice -w`).keepOnly("1.2.0", "1.1.0");
    assert.ok(existsSync(join(rt, "postgres-17.11-1")), "the PostgreSQL running now stays, though no version names it");
    assert.equal(existsSync(join(versions, "1.0.0")), false, "the oldest version goes");
    assert.ok(existsSync(join(versions, "1.3.0")), "a fresh download stays");
    assert.equal(existsSync(join(rt, "node-24.20.0")), false, "its Node.js goes with it");
    assert.equal(existsSync(join(rt, "postgres-17.12-2")), false, "a PostgreSQL nobody names goes");
    for (const n of ["node-24.23.0", "node-24.30.0", "node-24.31.0"]) assert.ok(existsSync(join(rt, n)), `${n} stays`);
  } finally { rmSync(root, { recursive: true, force: true }); }
});
