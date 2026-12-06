// shop-pc/server/src/database/database-watch.int.test.ts — a database that stopped is started again (database-watch.ts): a real
// PostgreSQL of its own, ended the way an antivirus ends it; Windows' service manager is a stand-in that starts it or refuses,
// as the real one does. And the guards: the program watches from the start, Windows ties neither service to the other, the
// Linux package carries its own setting. The real PostgreSQL runs when FASOLYA_TEST_ADMIN_URL is set (its programs are here).
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createServer } from "node:net";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { openClient } from "./db.ts";
import { watchDatabase } from "./database-watch.ts";

const skip = process.env.FASOLYA_TEST_ADMIN_URL ? false : "set FASOLYA_TEST_ADMIN_URL to a superuser on this computer";
const read = (f: string) => readFileSync(join(import.meta.dirname, "..", "..", "..", "..", f), "utf8");
const until = async (what: string, ok: () => boolean | Promise<boolean>) => {
  for (let i = 0; i < 300; i++) { if (await ok()) return; await new Promise((r) => setTimeout(r, 50)); }
  assert.fail(`never: ${what}`);
};

test("PostgreSQL ended by force: started again, every time, and the developer hears each one once it answers", { skip }, async () => {
  const root = mkdtempSync(join(tmpdir(), "fdbw-")), data = join(root, "d"), bin = execFileSync("pg_config", ["--bindir"]).toString().trim();
  const port = await new Promise<number>((r) => { const s = createServer(); s.listen(0, "127.0.0.1", () => { const p = (s.address() as { port: number }).port; s.close(() => r(p)); }); });
  const pgDo = (cmd: string, args: string[]) => execFileSync(join(bin, cmd), args, { stdio: "ignore", env: { ...process.env, LC_ALL: "C" } });
  const start = () => pgDo("pg_ctl", ["-D", data, "-o", `-p ${port} -k ${root} -c listen_addresses=127.0.0.1`, "-l", join(root, "log"), "-w", "start"]);
  const answers = async () => { const c = openClient(`postgres://postgres@127.0.0.1:${port}/postgres`, () => undefined); try { await c.connect(); } finally { await c.end().catch(() => undefined); } };
  const up = () => answers().then(() => true, () => false);
  const end = () => process.kill(Number(readFileSync(join(data, "postmaster.pid"), "utf8").split("\n")[0]), "SIGKILL");
  const heard: Date[] = [];
  let asked = 0, refusals = 0, business = false;
  const watch = watchDatabase({ answers, everyMs: 50, log: () => undefined,
    start: async () => { asked++; if (refusals > 0) { refusals--; throw new Error("1053: did not start in time"); } start(); },
    warn: async (at) => { if (!business) return false; assert.ok(await up(), "told only once it answers"); heard.push(at); return true; } });
  try {
    pgDo("initdb", ["-D", data, "-U", "postgres", "-A", "trust"]);
    start();
    await until("the first start", up);
    await new Promise((r) => setTimeout(r, 300));
    const before = asked;
    await new Promise((r) => setTimeout(r, 300));
    assert.equal(asked, before, "a database that answers is left alone");
    heard.length = 0; business = false;

    // ended on a PC that has no business yet: started again, told once there is one
    refusals = 2;   // Windows refuses at first
    const at = Date.now();
    end();
    await until("started again", up);
    assert.equal(refusals, 0, "asked until Windows took it");
    await new Promise((r) => setTimeout(r, 200));
    assert.equal(heard.length, 0);
    business = true;
    await until("the developer hears it", () => heard.some((d) => d.getTime() >= at));

    heard.length = 0;
    end();
    await until("started again a second time", up);
    await until("heard again", () => heard.length > 0);
    await new Promise((r) => setTimeout(r, 300));
    assert.equal(heard.length, 1, "once each time");

    // the program itself stops (Setup runs, the PC shuts down): the database is not started under it
    watch.stop();
    const then = asked;
    end();
    await new Promise((r) => setTimeout(r, 400));
    assert.equal(asked, then);
  } finally {
    watch.stop();
    try { pgDo("pg_ctl", ["-D", data, "-m", "immediate", "-w", "stop"]); } catch { /* ended already */ }
    rmSync(root, { recursive: true, force: true });
  }
});

test("Windows refuses because it is only slow: nothing is told, nobody started it", async () => {
  let looks = 0, told = 0, asked = 0;
  const watch = watchDatabase({ everyMs: 5, log: () => undefined, answers: async () => { if (looks++ < 3) throw new Error("starting up"); },
    start: async () => { asked++; throw new Error("1056: already running"); }, warn: async () => { told++; return true; } });
  await until("it answers", () => looks > 6);
  watch.stop();
  assert.deepEqual([asked, told], [3, 0]);
});

test("GUARD: an installed Windows PC watches before it waits for the database; Linux's systemd starts it again", () => {
  const main = read("shop-pc/server/src/main.ts");
  const watch = main.indexOf("? watchDatabase("), wait = main.indexOf("await answers(config.adminDbUrl, 180)");
  assert.ok(main.indexOf("await usePostgres(") < watch && watch < wait && watch > 0, "after a switch of PostgreSQL, which stops it on purpose; before the first wait");
  assert.match(main, /databaseWatch\?\.stop\(\);/);
  assert.doesNotMatch(read("shop-pc/installer/first-run.ts"), /<depend>/, "Windows must start the program also when PostgreSQL did not start");
  const conf = read("shop-pc/installer/deb/fasolya-postgres-restart.conf");
  assert.match(conf, /^\[Service\]\nRestart=always\nRestartSec=5$/m);
  assert.match(read("shop-pc/installer/build.ts"), /"postgresql@\.service\.d", "fasolya\.conf"/, "systemd reads only files in this folder");
});
