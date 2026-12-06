// shop-pc/installer/first-run.ts — sets the shop PC up once, run by the installer with its own Node, as the system's
// administrator (CLAUDE.md section 2, Installation and pairing): Setup.exe on Windows (fasolya.nsi), the .deb's postinst on
// Linux. It may run again (a repair, or the installer run a second time): every step checks what is there first and keeps
// the database, its passwords and the business's data.
//   1. config.env in the data folder: the two database addresses with their passwords (made here, never typed by anyone, never
//      shown), the cloud's address and publishable key (from the build: install.env), readable by the program alone. First, so a
//      setup that stops anywhere after it goes on when it is run again. Why a file: no password on a service's command line.
//   2. PostgreSQL: on Windows the bundled one, its data in the data folder, a Windows service on port 54320 that answers this
//      computer only; on Linux the system's own (the .deb depends on it). Both with an administrator login.
//   3. The database "fasolya": every local migration (migrate.ts), the program's own login fasolya_server (setup.ts).
//   4. The first version's folder (versions/<version>) and versions/current: the launcher (run.mjs) runs it.
//   5. Windows only: the program as the Windows service "Fasolya" (WinSW), restarted on failure; and a
//      firewall rule letting the shop's tablets reach the program (ports 80 and 443, and the Wi-Fi name, mDNS).
//      Port 3400 is the setup page on this computer only (port.ts); the firewall does not open it.
//      (Linux: the .deb's systemd unit and its postinst do these.)
// Why a program and not the installer's own script: the same steps on both systems, written once and tested.
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import pg from "pg";
import { migrate } from "../server/src/database/migrate.ts";
import { createServerLogin } from "../server/src/start/setup.ts";
import { compareVersions, renameWhenFree } from "../server/src/updates/releases.ts";
import { launcherState, readEnvFile } from "./run.mjs";

/** A password nobody types: 32 letters and digits (no quote or symbol a connection address would have to escape). */
export const secret = () => randomBytes(32).toString("base64").replace(/[^A-Za-z0-9]/g, "").slice(0, 32).padEnd(32, "x");

/** config.env as KEY=VALUE lines, readable by its owner only (on Windows the data folder's own rights hold it). Written beside the
 *  old one, forced to the disk, then swapped in. Why: it holds the only copy of the passwords. Example: the power goes out while
 *  Setup repairs a working PC; half a file, and nobody can open the shop's database again. */
export function writeConfig(file: string, values: Record<string, string>) {
  const text = "# the shop PC's settings, written by first-run.ts; the passwords here are this PC's own\n"
    + Object.entries(values).map(([k, v]) => `${k}=${v}`).join("\n") + "\n";
  rmSync(`${file}.new`, { force: true });   // a left one may have other rights
  writeFileSync(`${file}.new`, text, { mode: 0o600, flush: true });
  renameSync(`${file}.new`, file);
}

/** The password inside a saved database address, or null. */
const passwordIn = (url: string | undefined, login: string) => new RegExp(`^postgres://${login}:([A-Za-z0-9]+)@`).exec(url ?? "")?.[1] ?? null;

/** The database: made if missing (as a local database: app.origin 'local', clock in UTC), migrated, and the program's
 *  own login made or given this password. The business's data is never touched. */
export async function prepareDatabase(adminServerUrl: string, dbName: string, migrationsDir: string, serverPassword: string): Promise<string> {
  const c = new pg.Client({ connectionString: `${adminServerUrl}/postgres` });
  await c.connect();
  try {
    const exists = (await c.query("SELECT 1 FROM pg_catalog.pg_database WHERE datname = $1", [dbName])).rowCount;
    if (!exists) await c.query(`CREATE DATABASE ${pg.escapeIdentifier(dbName)} ENCODING 'UTF8' TEMPLATE template0`);
    await c.query(`ALTER DATABASE ${pg.escapeIdentifier(dbName)} SET app.origin = 'local'`);
    await c.query(`ALTER DATABASE ${pg.escapeIdentifier(dbName)} SET timezone = 'UTC'`);
  } finally { await c.end(); }
  const adminUrl = `${adminServerUrl}/${dbName}`;
  await migrate(adminUrl, migrationsDir);
  await createServerLogin(adminUrl, serverPassword);
  return adminUrl;
}

/** Waits until PostgreSQL answers (it starts as a service). */
async function reachable(url: string, seconds: number) {
  for (let i = 0; i < seconds; i++) {
    const c = new pg.Client({ connectionString: `${url}/postgres` });
    try { await c.connect(); await c.end(); return; } catch { await new Promise((r) => setTimeout(r, 1000)); }
  }
  throw new Error("PostgreSQL did not start: run Setup again; if it fails again, see the PostgreSQL log in the data folder");
}

/** `read`: its answer comes back as text; otherwise what it prints goes to Setup's own log. */
type Run = (cmd: string, args: string[], opts?: { input?: string; cwd?: string; read?: boolean }) => unknown;
const command: Run = (cmd, args, opts = {}) => execFileSync(cmd, args, { stdio: ["pipe", opts.read ? "pipe" : "inherit", "inherit"], input: opts.input, cwd: opts.cwd, encoding: "utf8" });

/** Who runs Setup, as Windows' own id (S-1-5-…): names are translated, ids never. Windows' own whoami, not one another program put first. */
function windowsUser(run: Run): string {
  const id = /"(S-1-[0-9-]+)"/.exec(String(run(join(process.env.SystemRoot ?? "C:\\Windows", "System32", "whoami.exe"), ["/user", "/fo", "csv", "/nh"], { read: true })))?.[1];
  if (!id) throw new Error("Windows did not say who runs Setup");
  return `*${id}`;
}

/** Windows: the bundled PostgreSQL in the data folder, as its own service. A new one is made whole in pgdata.new and only then named
 *  pgdata. Why: a setup stopped halfway left a pgdata that looked finished. Example: stopped before its port was written, it
 *  started on PostgreSQL's usual port, and Setup never found it. */
async function windowsPostgres(pgDir: string, dataDir: string, password: string, port: string, run: Run) {
  const pgData = join(dataDir, "pgdata"), making = `${pgData}.new`;
  if (!existsSync(pgData)) {
    const pw = join(dataDir, "pw.tmp");
    rmSync(making, { recursive: true, force: true });
    // initdb gives up its administrator's rights before it starts, and the data folder answers only SYSTEM and administrators
    // (fasolya.nsi): the person running Setup gets this one folder while it is filled, and the password's file; never the data
    // folder itself, whose config.env holds every password. Why: without it initdb was refused its own folder ("Permission
    // denied"), and Setup failed on every Windows PC. From the program's folder: where Setup stands is closed to it too
    const me = windowsUser(run);
    mkdirSync(making);
    try {
      writeFileSync(pw, password);
      run("icacls", [pw, "/grant", `${me}:R`, "/Q"]);
      run("icacls", [making, "/grant", `${me}:(OI)(CI)F`, "/Q"]);
      run(join(pgDir, "bin", "initdb.exe"), ["-D", making, "-U", "fasolya_admin", "-A", "scram-sha-256", `--pwfile=${pw}`, "-E", "UTF8", "--locale=C"], { cwd: pgDir });
    } finally { rmSync(pw, { force: true }); }
    // this computer only, on its own port (another PostgreSQL on 5432 stays untouched); on the disk before the folder gets its name, as initdb's own files
    writeFileSync(join(making, "postgresql.auto.conf"), `port = ${port}\nlisten_addresses = 'localhost'\n`, { flag: "a", flush: true });
    // the data folder answers SYSTEM and administrators only (fasolya.nsi); the PostgreSQL service runs as NetworkService
    // (*S-1-5-20: its name is another one on a German or French Windows)
    run("icacls", [making, "/grant", "*S-1-5-20:(OI)(CI)F", "/T", "/Q"]);
    // and the person's own right goes again, also as the owner of the files: no program they open later reads the shop's database
    run("icacls", [making, "/setowner", "*S-1-5-32-544", "/T", "/Q"]);
    run("icacls", [making, "/remove:g", me, "/T", "/Q"]);
    await renameWhenFree(making, pgData);   // an antivirus may hold the new files for a moment
  }
  try { run(join(pgDir, "bin", "pg_ctl.exe"), ["register", "-N", "FasolyaPostgreSQL", "-D", pgData, "-S", "auto", "-U", "NT AUTHORITY\\NetworkService"]); }
  catch { /* registered already (a repair) */ }
  try { run("net", ["start", "FasolyaPostgreSQL"]); } catch { /* running already */ }
}

/** Linux: this program, started as root, goes on as `user`; the function it answers runs one step as root again. Why: the data folder
 *  belongs to the program's user, and root writing there would follow a link to a system file. Not started as root (the tests):
 *  nothing changes. */
export function goOnAs(user: string): <T>(step: () => T) => T {
  if (process.getuid?.() !== 0) return (step) => step();
  process.initgroups!(user, user);
  process.setegid!(user);
  process.seteuid!(user);
  return (step) => { process.seteuid!(0); try { return step(); } finally { process.seteuid!(user); } };
}

/** Linux: the system's PostgreSQL (the .deb depends on it): an administrator login with this password, made through its own peer login. */
function linuxPostgres(password: string, run: Run) {
  // the password goes on psql's standard input, never on a command line other users can read
  run("runuser", ["-u", "postgres", "--", "psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", "postgres"], { input:
    `DO $$ BEGIN IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'fasolya_admin') THEN ALTER ROLE fasolya_admin SUPERUSER LOGIN PASSWORD '${password}';
     ELSE CREATE ROLE fasolya_admin SUPERUSER LOGIN PASSWORD '${password}'; END IF; END $$;\n` });
}

/** Windows: the program as the service "Fasolya" (WinSW); and the firewall rule. It waits for PostgreSQL by itself and starts
 *  it when it stopped (database-watch.ts), so Windows is not told that one depends on the other. Why: Windows then never starts the
 *  program at all when PostgreSQL fails at the first try, e.g. slow after a power cut. */
function windowsService(installDir: string, dataDir: string, run: Run) {
  const exe = join(installDir, "FasolyaService.exe");
  writeFileSync(join(installDir, "FasolyaService.xml"), `<service>
  <id>Fasolya</id>
  <name>Fasolya shop PC</name>
  <description>Fasolya's shop PC: the business's tablets, printers and its copy of the cloud.</description>
  <executable>%BASE%\\node\\node.exe</executable>
  <arguments>"%BASE%\\run.mjs"</arguments>
  <env name="FASOLYA_DATA_DIR" value="${dataDir}"/>
  <startmode>Automatic</startmode>
  <onfailure action="restart" delay="5 sec"/>
  <resetfailure>1 hour</resetfailure>
  <stoptimeout>40 sec</stoptimeout>
  <logpath>${join(dataDir, "logs")}</logpath>
  <log mode="roll-by-size"><sizeThreshold>10240</sizeThreshold><keepFiles>5</keepFiles></log>
</service>
`);
  try { run(exe, ["stopwait"]); } catch { /* not running */ }
  try { run(exe, ["install"]); } catch { /* installed already (a repair) */ }
  run(exe, ["start"]);
  // the tablets reach the program on the shop's network: ports 80 and 443, and the announced name's mDNS, not one
  // program file, since each version may run on its own Node.js (runtime\node-<v>, CLAUDE.md: Upgrading PostgreSQL itself);
  // any network kind, since a shop's Wi-Fi is often marked "public". Both rules are named Fasolya, so one delete removes both.
  // 3400 is not here: the setup page answers only on this computer (port.ts). Deleting the old rule first drops a 3400
  // allowance left by an earlier install.
  try { run("netsh", ["advfirewall", "firewall", "delete", "rule", "name=Fasolya"]); } catch { /* none yet */ }
  run("netsh", ["advfirewall", "firewall", "add", "rule", "name=Fasolya", "dir=in", "action=allow", "protocol=TCP", "localport=80,443",
    "enable=yes", "profile=any"]);
  run("netsh", ["advfirewall", "firewall", "add", "rule", "name=Fasolya", "dir=in", "action=allow", "protocol=UDP", "localport=5353",
    "enable=yes", "profile=any"]);
}

/** The whole first run: node first-run.ts <windows|linux> <installDir> <dataDir> <version>. `on`: the system's commands, PostgreSQL's
 *  port and how long its start may take (the tests run Setup's own steps on their own PostgreSQL). */
export async function firstRun(system: "windows" | "linux", installDir: string, dataDir: string, version: string,
  on: { run?: Run; port?: string; startSeconds?: number } = {}) {
  const run = on.run ?? command, port = on.port ?? (system === "windows" ? "54320" : "5432");
  const asRoot = system === "linux" ? goOnAs("fasolya") : null;
  mkdirSync(join(dataDir, "versions"), { recursive: true });
  mkdirSync(join(dataDir, "logs"), { recursive: true });
  const configFile = join(dataDir, "config.env");
  const saved = existsSync(configFile) ? readEnvFile(readFileSync(configFile, "utf8")) as Record<string, string> : {};
  const build = readEnvFile(readFileSync(join(installDir, "install.env"), "utf8")) as Record<string, string>;
  const versionDir = join(dataDir, "versions", version);
  // the passwords this PC has are kept; new ones are saved before anything is made with them. Why: they were saved last. Example: on
  // Adam's slow PC the first start took two minutes and Setup stopped; run again as it said, it found a database nobody had the
  // password of, every time
  let admin = passwordIn(saved.FASOLYA_ADMIN_DB_URL, "fasolya_admin");
  if (!admin && system === "windows" && existsSync(join(dataDir, "pgdata"))) {
    throw new Error("this PC's database exists but config.env lost its password: contact support@fasolya.com");
  }
  admin ??= secret();
  const serverPassword = passwordIn(saved.FASOLYA_DB_URL, "fasolya_server") ?? secret();
  const adminServer = `postgres://fasolya_admin:${admin}@127.0.0.1:${port}`;
  writeConfig(configFile, {
    FASOLYA_DB_URL: `postgres://fasolya_server:${serverPassword}@127.0.0.1:${port}/fasolya`,
    FASOLYA_ADMIN_DB_URL: `${adminServer}/fasolya`,
    FASOLYA_CLOUD_URL: build.FASOLYA_CLOUD_URL ?? "",
    FASOLYA_CLOUD_KEY: build.FASOLYA_CLOUD_KEY ?? "",
    FASOLYA_PORT: "3400",
  });
  if (system === "windows") await windowsPostgres(join(installDir, "pgsql"), dataDir, admin, port, run);
  else asRoot!(() => linuxPostgres(admin, run));
  await reachable(adminServer, on.startSeconds ?? 90);
  await prepareDatabase(adminServer, "fasolya", join(versionDir, "sql", "migrations"), serverPassword);
  // the launcher runs this version from now on (an update later moves it on); installing a newer installer moves it on too,
  // keeping the one before to go back to; a repair with an older installer keeps the newer one already running
  const notes = launcherState(join(dataDir, "versions"));
  const running = notes.current;
  if (!running || compareVersions(version, running) > 0) {
    if (running) notes.previous = running;
    notes.current = version;
  }
  if (system === "windows") windowsService(installDir, dataDir, run);
}

if (process.argv[1]?.endsWith("first-run.ts")) {
  const [system, installDir, dataDir, version] = process.argv.slice(2);
  if ((system !== "windows" && system !== "linux") || !installDir || !dataDir || !/^\d+\.\d+\.\d+$/.test(version ?? "")) {
    console.error("usage: node first-run.ts <windows|linux> <installDir> <dataDir> <version>");
    process.exit(2);
  }
  firstRun(system, installDir, dataDir, version).then(() => console.log("Fasolya is set up."), (e) => { console.error(String((e as Error).message)); process.exit(1); });
}

