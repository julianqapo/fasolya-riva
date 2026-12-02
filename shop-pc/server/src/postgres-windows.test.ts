// shop-pc/server/src/postgres-windows.test.ts — the Windows shop PC moves its PostgreSQL service to the program files the
// version names (postgres-windows.ts): switched when it starts, back to the old one when it does not (and not tried again
// for 20 hours), never across a big version, never when the files are not on this PC. The Windows service manager is a
// stand-in here (a test cannot run sc.exe on this computer); everything it is told is checked.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, rmSync, writeFileSync, existsSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { currentPostgres, swapPgCtl, usePostgres, postgresFailed, SERVICE, type Run } from "./postgres-windows.ts";

function pc(startsOn: (dir: string) => boolean = () => true) {
  const root = mkdtempSync(join(tmpdir(), "fasolya-pgwin-"));
  const installDir = join(root, "Program Files", "Fasolya"), dataDir = join(root, "ProgramData"), runtimeDir = join(installDir, "runtime");
  const pgsql = (dir: string, v: string) => { mkdirSync(join(dir, "bin"), { recursive: true }); writeFileSync(join(dir, "postgres-version.txt"), v); };
  pgsql(join(installDir, "pgsql"), "17.12-1");
  pgsql(join(runtimeDir, "postgres-17.13-1"), "17.13-1");
  pgsql(join(runtimeDir, "postgres-18.1-1"), "18.1-1");
  mkdirSync(join(dataDir, "pgdata"), { recursive: true });
  writeFileSync(join(dataDir, "pgdata", "PG_VERSION"), "17\n");
  // the service manager: its command line, and whether the program it points at starts
  const svc = { line: `"${join(installDir, "pgsql", "bin", "pg_ctl.exe")}" runservice -N "${SERVICE}" -D "${join(dataDir, "pgdata")}" -w`, running: true };
  const calls: string[] = [];
  const run: Run = (cmd, args, verbatim) => {
    calls.push([cmd, ...args].join(" "));
    if (cmd.endsWith("pg_ctl.exe")) { assert.equal(args[0], "stop"); svc.running = false; return ""; }
    if (cmd === "sc" && args[0] === "qc") return `SERVICE_NAME: ${SERVICE}\n        BINARY_PATH_NAME   : ${svc.line}\n`;
    if (cmd === "sc") {
      assert.ok(verbatim, "sc config gets one ready command line");
      const m = /^config (\S+) binPath= "(.*)"$/.exec(args[0]);
      assert.ok(m && m[1] === SERVICE, args[0]);
      svc.line = m[2].replace(/\\"/g, '"');
      return "[SC] ChangeServiceConfig SUCCESS";
    }
    if (cmd === "net") { svc.running = true; return ""; }
    throw new Error(`unexpected ${cmd}`);
  };
  const runsFrom = () => /"(.*)\\bin\\pg_ctl\.exe"|"(.*)\/bin\/pg_ctl\.exe"/.exec(svc.line)?.slice(1).find(Boolean) ?? "";
  const ready = async () => { if (!svc.running || !startsOn(runsFrom())) throw new Error("did not answer"); };
  return { root, installDir, dataDir, runtimeDir, svc, calls, run, ready, runsFrom };
}

test("a fix release (17.12 → 17.13): PostgreSQL stopped, the service pointed at the new files, started, remembered", async () => {
  const p = pc();
  try {
    const r = await usePostgres({ want: "17.13-1", installDir: p.installDir, dataDir: p.dataDir, runtimeDir: p.runtimeDir, run: p.run, ready: p.ready, log: () => undefined });
    assert.equal(r, "switched");
    assert.equal(p.runsFrom(), join(p.runtimeDir, "postgres-17.13-1"));
    assert.ok(p.svc.line.includes(`-D "${join(p.dataDir, "pgdata")}"`), "the same data folder");
    assert.match(p.calls[0], /pg_ctl\.exe stop -D .* -m fast/, "stopped through pg_ctl, not the service manager");
    assert.deepEqual(currentPostgres(p.dataDir, p.installDir), { version: "17.13-1", dir: join(p.runtimeDir, "postgres-17.13-1") });
    p.calls.length = 0;
    assert.equal(await usePostgres({ want: "17.13-1", installDir: p.installDir, dataDir: p.dataDir, runtimeDir: p.runtimeDir, run: p.run, ready: p.ready }), "same");
    assert.deepEqual(p.calls, [], "the next start touches nothing");
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("the new one does not start: the old one is put back and keeps running, the version skipped for 20 hours", async () => {
  const p = pc((dir) => !dir.includes("17.13"));
  let t = 1_000_000;
  const go = () => usePostgres({ want: "17.13-1", installDir: p.installDir, dataDir: p.dataDir, runtimeDir: p.runtimeDir, run: p.run, ready: p.ready, log: () => undefined, now: () => t });
  try {
    assert.equal(await go(), "failed");
    assert.equal(p.runsFrom(), join(p.installDir, "pgsql"), "back on the old files");
    assert.ok(p.svc.running, "and running");
    assert.equal(existsSync(join(p.dataDir, "postgres-current.json")), false, "nothing recorded as switched");
    assert.deepEqual(postgresFailed(p.dataDir), { version: "17.13-1", at: 1_000_000 }, "Settings can show it");
    p.calls.length = 0;
    t += 19 * 60 * 60_000;
    assert.equal(await go(), "skipped", "not tried again on every restart");
    assert.deepEqual(p.calls, []);
    t += 2 * 60 * 60_000;
    assert.equal(await go(), "failed", "tried again after 20 hours");
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("even the old one does not start: the program stops (the launcher then goes back to the version before)", async () => {
  const p = pc(() => false);
  try {
    await assert.rejects(usePostgres({ want: "17.13-1", installDir: p.installDir, dataDir: p.dataDir, runtimeDir: p.runtimeDir, run: p.run, ready: p.ready, log: () => undefined }));
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("never moved: a big version (17 → 18), files not on this PC, a version without one", async () => {
  const p = pc();
  try {
    for (const want of ["18.1-1", "17.14-1", undefined]) {
      assert.equal(await usePostgres({ want, installDir: p.installDir, dataDir: p.dataDir, runtimeDir: p.runtimeDir, run: p.run, ready: p.ready, log: () => undefined }),
        want ? "skipped" : "same", String(want));
    }
    assert.deepEqual(p.calls, [], "the service was never touched");
    assert.equal(p.runsFrom(), join(p.installDir, "pgsql"));
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("the command line: only pg_ctl's own path changes (any letter case); a service that runs another program is refused", () => {
  const from = join("C:", "Program Files", "Fasolya", "pgsql"), to = join("C:", "Program Files", "Fasolya", "runtime", "postgres-17.13-1");
  const tail = ` runservice -N "FasolyaPostgreSQL" -D "C:/ProgramData/Fasolya/pgdata" -w`;
  assert.equal(swapPgCtl(`"${join(from, "bin", "pg_ctl.exe").toUpperCase()}"${tail}`, from, to), `"${join(to, "bin", "pg_ctl.exe")}"${tail}`);
  assert.throws(() => swapPgCtl(`"${join(from, "bin", "pg_ctl.exe")}"${tail}`, join("C:", "other"), to), /does not run/);
});
