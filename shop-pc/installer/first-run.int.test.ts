// shop-pc/installer/first-run.int.test.ts — the first-run setup's database part (first-run.ts) on this computer's test
// PostgreSQL (the one sql_test/run.sh uses): a new database made as a local one, every local migration, the program's own
// login; run again (a repair), it keeps the business's data. And the whole Windows setup with a real PostgreSQL of its own (Windows'
// own commands stood in for: services, rights, firewall), stopped at every step in turn and run again. Runs when FASOLYA_TEST_ADMIN_URL is set (a superuser on this
// computer, e.g. postgres://postgres@127.0.0.1:54329); skipped otherwise.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createServer } from "node:net";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import pg from "pg";
import { firstRun, prepareDatabase, secret, writeConfig } from "./first-run.ts";
import { readEnvFile } from "./run.mjs";

const ADMIN = process.env.FASOLYA_TEST_ADMIN_URL;
const skip = !ADMIN || !/@(127\.0\.0\.1|localhost)[:/]/.test(ADMIN) ? "set FASOLYA_TEST_ADMIN_URL to a superuser on this computer" : false;
const DB = "fasolya_install_test";
const migrations = new URL("../../sql/migrations", import.meta.url).pathname;

test("secrets: 32 letters and digits, never twice the same", () => {
  const a = secret(), b = secret();
  assert.match(a, /^[A-Za-z0-9]{32}$/);
  assert.notEqual(a, b);
});

test("config.env: written for its owner only, read back whole by the launcher", () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-cfg-"));
  try {
    writeConfig(join(dir, "config.env"), { FASOLYA_DB_URL: "postgres://fasolya_server:abc@127.0.0.1:54320/fasolya", FASOLYA_PORT: "3400" });
    assert.deepEqual(readEnvFile(readFileSync(join(dir, "config.env"), "utf8")), { FASOLYA_DB_URL: "postgres://fasolya_server:abc@127.0.0.1:54320/fasolya", FASOLYA_PORT: "3400" });
    if (process.platform !== "win32") assert.equal(statSync(join(dir, "config.env")).mode & 0o777, 0o600, "nobody else reads the passwords");
    // a power cut while it was written again: the old one is whole, and the half beside it is never read nor in the way
    writeFileSync(join(dir, "config.env.new"), "FASOLYA_DB_URL=postg", { mode: 0o644 });
    assert.equal((readEnvFile(readFileSync(join(dir, "config.env"), "utf8")) as Record<string, string>).FASOLYA_PORT, "3400");
    writeConfig(join(dir, "config.env"), { FASOLYA_PORT: "3401" });
    assert.deepEqual(readEnvFile(readFileSync(join(dir, "config.env"), "utf8")), { FASOLYA_PORT: "3401" });
    assert.ok(!existsSync(join(dir, "config.env.new")), "swapped in, not copied over");
    if (process.platform !== "win32") assert.equal(statSync(join(dir, "config.env")).mode & 0o777, 0o600);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("the database: made as a local one, migrated, the program's login; a second run keeps the data", { skip }, async () => {
  const server = ADMIN!.replace(/\/[^/@]*$/, "").replace(/\/$/, "");
  const drop = async () => { const c = new pg.Client({ connectionString: `${server}/postgres` }); await c.connect();
    await c.query(`DROP DATABASE IF EXISTS ${DB} WITH (FORCE)`); await c.end(); };
  await drop();
  try {
    const pw = secret();
    const adminUrl = await prepareDatabase(server, DB, migrations, pw);
    const a = new pg.Client({ connectionString: adminUrl });
    await a.connect();
    try {
      assert.equal((await a.query("SELECT current_setting('app.origin') AS o")).rows[0].o, "local");
      const n = Number((await a.query("SELECT count(*) AS n FROM public.schema_migration")).rows[0].n);
      assert.ok(n > 150, "every migration recorded");
      assert.equal(Number((await a.query("SELECT count(*) AS n FROM public.schema_migration WHERE status = 'applied' AND runs_on = 'cloud'")).rows[0].n), 0,
        "no cloud migration ran here");
      await a.query("CREATE TABLE public.kept_by_repair (x int); INSERT INTO public.kept_by_repair VALUES (1)");   // the business's data, as far as this test cares
    } finally { await a.end(); }
    const s = new pg.Client({ connectionString: adminUrl.replace(/\/\/[^@]+@/, `//fasolya_server:${pw}@`) });
    await s.connect();
    assert.equal((await s.query("SELECT current_user AS u")).rows[0].u, "fasolya_server", "the program's own login works");
    await s.end();
    // a repair: the same steps again, a new password for the program, the data kept
    const pw2 = secret();
    await prepareDatabase(server, DB, migrations, pw2);
    const b = new pg.Client({ connectionString: adminUrl });
    await b.connect();
    assert.equal((await b.query("SELECT count(*) AS n FROM public.kept_by_repair")).rows[0].n, "1", "the data kept");
    await b.end();
    // (the old password's refusal is not tried here: this computer's test PostgreSQL trusts every local login)
  } finally { await drop(); }
});

// before: the password was saved last, so a setup stopped anywhere before the end could never be run again ("config.env lost its password")
test("Setup on Windows, stopped at every step in turn, finishes when it is run again; a repair keeps the passwords and the data", { skip }, async () => {
  const root = mkdtempSync(join(tmpdir(), "fsetup-")), install = join(root, "pf"), data = join(root, "pd"), bin = execFileSync("pg_config", ["--bindir"]).toString().trim();
  for (const d of [install, join(data, "versions", "1.0.0")]) mkdirSync(d, { recursive: true });
  writeFileSync(join(install, "install.env"), "FASOLYA_CLOUD_URL=http://cloud\nFASOLYA_CLOUD_KEY=k\n");
  const port = await new Promise<string>((r) => { const s = createServer(); s.listen(0, "127.0.0.1", () => { const p = (s.address() as { port: number }).port; s.close(() => r(String(p))); }); });
  const pg17 = (cmd: string, args: string[]) => execFileSync(join(bin, cmd), args, { stdio: "ignore", env: { ...process.env, LC_ALL: "C" } });
  let stopAt = "", running = false;
  const did: string[] = [];
  const start = () => { if (!running) { pg17("pg_ctl", ["-D", join(data, "pgdata"), "-o", `-k ${root}`, "-l", join(root, "log"), "-w", "start"]); running = true; } };
  // Windows' commands: PostgreSQL's own are the real ones; the service manager's start starts it
  const ME = "*S-1-5-21-1-2-3-1001", rights = new Map<string, Set<string>>();   // folder or file → who was let in
  const run = (cmd: string, args: string[]) => {
    if (cmd.endsWith("whoami.exe")) return `"shop-pc\\riva","${ME.slice(1)}"\r\n`;
    if (cmd === "icacls") {
      const who = args[2].split(":(")[0].replace(/:R$/, "");
      assert.match(who, /^\*S-1-/, "an id, never a name Windows translates");
      const on = rights.get(args[0]) ?? new Set();
      if (args[1] === "/grant") on.add(who); else if (args[1] === "/remove:g") on.delete(who); else on.add(`owner ${who}`);
      rights.set(args[0], on);
    }
    if (cmd.endsWith("initdb.exe")) {
      // as on Windows: it runs without the administrator's rights, so only what this person was given opens
      assert.deepEqual(readdirSync(args[1]), [], "made by Setup, empty, so it takes it");
      for (const path of [args[1], join(data, "pw.tmp")]) assert.ok(rights.get(path)?.has(ME), `initdb may open ${path}`);
      assert.ok(!rights.has(data), "never the folder that holds config.env");
    }
    const step = cmd === "icacls" ? (args.includes("*S-1-5-20:(OI)(CI)F") ? "icacls" : `icacls ${args[1]}`) : cmd.endsWith("initdb.exe") ? "initdb" : cmd.endsWith("FasolyaService.exe") ? `service ${args[0]}` : cmd === "net" ? "net start" : cmd.endsWith("pg_ctl.exe") ? args[0] : cmd;
    did.push(step);
    if (step === "initdb") pg17("initdb", args);   // the whole folder is there, then the power goes out
    if (step === stopAt) throw new Error(`stopped at ${step}`);
    if (step === "net start") start();
  };
  const setup = () => firstRun("windows", install, data, "1.0.0", { run, port, startSeconds: 2 });
  const config = () => readEnvFile(readFileSync(join(data, "config.env"), "utf8")) as Record<string, string>;
  const ask = async (url: string, sql: string) => { const c = new pg.Client({ connectionString: url }); await c.connect(); try { return (await c.query(sql)).rows[0]; } finally { await c.end(); } };
  try {
    const passwords = new Set<string>();
    // the migrations' folder is missing until the last of these: the database is made, then nothing more
    for (const [at, words] of [["icacls /grant", /stopped at icacls/], ["icacls /remove:g", /stopped at icacls/], ["initdb", /stopped at initdb/], ["icacls", /stopped at icacls/], ["net start", /PostgreSQL did not start/], ["", /ENOENT/]] as const) {
      stopAt = at;
      await assert.rejects(setup(), words, at || "the migrations");
      passwords.add(config().FASOLYA_ADMIN_DB_URL);
      assert.ok(!existsSync(join(data, "pw.tmp")), "no password left in a file of its own");
      assert.equal(existsSync(join(data, "pgdata")), !/initdb|icacls/.test(at), "pgdata is there only once it is whole");
    }
    symlinkSync(new URL("../../sql", import.meta.url).pathname, join(data, "versions", "1.0.0", "sql"));
    stopAt = "service start";
    await assert.rejects(setup(), /stopped at service start/);
    stopAt = "";
    await setup();
    const { FASOLYA_DB_URL: own, FASOLYA_ADMIN_DB_URL: admin } = config();
    assert.deepEqual([...passwords], [admin], "one password all along");
    assert.equal(did.filter((x) => x === "initdb").length, 4, "made again only while it was not whole");
    assert.deepEqual([...rights.get(join(data, "pgdata.new"))!].sort(), ["*S-1-5-20", "owner *S-1-5-32-544"], "only the database's service is left in, not the person who ran Setup");
    assert.equal((await ask(own, "SELECT current_user AS u")).u, "fasolya_server", "the program logs in with the saved address");
    await assert.rejects(ask(own.replace(/:[^:@/]+@/, ":wrong@"), "SELECT 1"), /password authentication failed/, "and only with its password");
    // a repair: same passwords, the data kept, so a setup cut off then never leaves the program outside its database
    await ask(admin, "CREATE TABLE public.kept_by_repair (x int)");
    await setup();
    assert.deepEqual([config().FASOLYA_DB_URL, config().FASOLYA_ADMIN_DB_URL], [own, admin]);
    assert.equal(Number((await ask(admin, "SELECT count(*) AS n FROM public.kept_by_repair")).n), 0, "still there");
    // the settings file gone while the database is there: said at once, and no made-up password is saved over it
    rmSync(join(data, "config.env"));
    await assert.rejects(setup(), /lost its password: contact support/);
    assert.ok(!existsSync(join(data, "config.env")));
  } finally {
    if (running) pg17("pg_ctl", ["-D", join(data, "pgdata"), "-m", "immediate", "-w", "stop"]);
    rmSync(root, { recursive: true, force: true });
  }
});
