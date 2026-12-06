// shop-pc/server/src/database/postgres-windows.test.ts — the Windows shop PC moves its PostgreSQL service to the program files the
// version names (postgres-windows.ts): switched when it starts, back to the old one when any step fails (always running at
// the end, and not tried again for 20 hours), never across a big version, never when the files are not on this PC. The Windows service manager is a
// stand-in here (a test cannot run sc.exe on this computer); everything it is told is checked.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { usePostgres, postgresFailed, type Run } from "./postgres-windows.ts";
import { PG_SERVICE as SERVICE, postgresService } from "../../../installer/run.mjs";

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
  // the commands that fail, by their start ("sc qc", "net start"), each as often as it says
  const fails: Record<string, number> = {};
  const run: Run = (cmd, args, verbatim) => {
    calls.push([cmd, ...args].join(" "));
    const step = `${cmd.endsWith("pg_ctl.exe") ? "pg_ctl" : cmd} ${args[0].split(" ")[0]}`;
    if (fails[step]) { fails[step]--; throw new Error(`${step} failed`); }
    if (cmd.endsWith("pg_ctl.exe")) { assert.equal(args[0], "stop"); svc.running = false; return ""; }
    if (cmd === "sc" && args[0] === "qc") return `SERVICE_NAME: ${SERVICE}\n        BINARY_PATH_NAME   : ${svc.line}\n`;
    if (cmd === "sc") {
      assert.ok(verbatim, "sc config gets one ready command line");
      const m = /^config (\S+) binPath= "(.*)"$/.exec(args[0]);
      assert.ok(m && m[1] === SERVICE, args[0]);
      svc.line = m[2].replace(/\\"/g, '"');
      return "[SC] ChangeServiceConfig SUCCESS";
    }
    if (cmd === "net") { if (svc.running) throw new Error("already started"); svc.running = true; return ""; }
    throw new Error(`unexpected ${cmd}`);
  };
  const runsFrom = () => /"(.*)\\bin\\pg_ctl\.exe"|"(.*)\/bin\/pg_ctl\.exe"/.exec(svc.line)?.slice(1).find(Boolean) ?? "";
  const ready = async () => { if (!svc.running || !startsOn(runsFrom())) throw new Error("did not answer"); };
  const go = (want: string | undefined = "17.13-1", now?: () => number) => usePostgres({ want, installDir, dataDir, runtimeDir, run, ready, log: () => undefined, now });
  return { root, installDir, dataDir, runtimeDir, svc, calls, fails, run, ready, runsFrom, go };
}

test("a fix release (17.12 → 17.13): PostgreSQL stopped, the service pointed at the new files, started", async () => {
  const p = pc();
  try {
    const r = await usePostgres({ want: "17.13-1", installDir: p.installDir, dataDir: p.dataDir, runtimeDir: p.runtimeDir, run: p.run, ready: p.ready, log: () => undefined });
    assert.equal(r, "switched");
    assert.equal(p.runsFrom(), join(p.runtimeDir, "postgres-17.13-1"));
    assert.ok(p.svc.line.includes(`-D "${join(p.dataDir, "pgdata")}"`), "the same data folder");
    assert.match(p.calls[0], /^sc qc/, "Windows is asked before anything is stopped");
    assert.match(p.calls[1], /pg_ctl\.exe stop -D .* -m fast/, "stopped through pg_ctl, which waits for it");
    p.calls.length = 0;
    assert.equal(await usePostgres({ want: "17.13-1", installDir: p.installDir, dataDir: p.dataDir, runtimeDir: p.runtimeDir, run: p.run, ready: p.ready }), "same");
    assert.deepEqual(p.calls, [`sc qc ${SERVICE}`], "the next start only asks");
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
    assert.ok(p.calls.every((c) => c.startsWith("sc qc")), "the service was only asked, never touched");
    assert.equal(p.runsFrom(), join(p.installDir, "pgsql"));
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("installed again over kept data: the old note names a folder that is gone, the service is believed", async () => {
  const p = pc();
  try {
    writeFileSync(join(p.dataDir, "postgres-current.json"), JSON.stringify({ version: "17.11-1", dir: join(p.runtimeDir, "postgres-17.11-1") }));
    assert.equal(await p.go(), "switched");
    assert.equal(p.runsFrom(), join(p.runtimeDir, "postgres-17.13-1"));
    assert.ok(p.svc.running, "running at the end");
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("a failure at any step: PostgreSQL runs at the end, and Settings hears it", async () => {
  // each step failing once; then both ways at once: the command line or the start refused on the way back too
  for (const fails of [{ "sc qc": 1 }, { "sc config": 1 }, { "net start": 1 }, { "sc config": 2 }, { "net start": 2 }] as Record<string, number>[]) {
    const p = pc(), name = JSON.stringify(fails);
    try {
      Object.assign(p.fails, fails);
      assert.equal(await p.go(), "failed", name);
      assert.ok(p.svc.running, `${name}: running at the end`);
      assert.equal(p.runsFrom(), join(p.installDir, "pgsql"), `${name}: on the files it had`);
      assert.equal(postgresFailed(p.dataDir)?.version, "17.13-1", name);
      if (fails["sc qc"]) assert.equal(p.calls.length, 1, "a service that cannot be read is never stopped");
    } finally { rmSync(p.root, { recursive: true, force: true }); }
  }
  // PostgreSQL would not stop: still on the old files, so the start says "already started"
  const p = pc();
  try {
    p.fails["pg_ctl stop"] = 2;
    assert.equal(await p.go(), "failed");
    assert.ok(p.svc.running);
    assert.equal(p.runsFrom(), join(p.installDir, "pgsql"));
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("a service that runs another program is left alone", async () => {
  const p = pc();
  try {
    p.svc.line = '"C:\\Other\\thing.exe" -x';
    assert.equal(await p.go(), "failed");
    assert.deepEqual(p.calls, [`sc qc ${SERVICE}`]);
    assert.ok(p.svc.running);
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("what Windows says the service runs: in any language, any letter case, with or without quotes", () => {
  const dir = "C:\\Program Files\\Fasolya\\pgsql", rest = ` runservice -N "FasolyaPostgreSQL" -D "C:/ProgramData/Fasolya/pgdata" -w`;
  const says = (label: string, line: string) => `[SC] QueryServiceConfig SUCCESS\r\n\r\nSERVICE_NAME: FasolyaPostgreSQL\r\n        ${label} : ${line}\r\n        DISPLAY_NAME       : FasolyaPostgreSQL\r\n`;
  for (const label of ["BINARY_PATH_NAME  ", "NOM_CHEMIN_BINAIRE", "اسم المسار"]) {
    const line = `"${dir}\\bin\\pg_ctl.exe"${rest}`;
    assert.deepEqual(postgresService(says(label, line)), { dir, line, rest }, label);
  }
  assert.equal(postgresService(says("X", `"${dir.toUpperCase()}\\BIN\\PG_CTL.EXE"${rest}`))?.dir, dir.toUpperCase());
  assert.deepEqual(postgresService(says("X", `C:\\pg\\bin\\pg_ctl.exe runservice`)), { dir: "C:\\pg", line: "C:\\pg\\bin\\pg_ctl.exe runservice", rest: " runservice" });
  for (const nothing of ["", null, undefined, "[SC] OpenService FAILED 1060:", says("X", `"C:\\Other\\thing.exe"`)]) assert.equal(postgresService(nothing), null, String(nothing));
});
