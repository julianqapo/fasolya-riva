// shop-pc/installer/first-run.ts — sets the shop PC up once, run by the installer with its own Node, as the system's
// administrator (CLAUDE.md section 2, Installation and pairing): Setup.exe on Windows (fasolya.nsi), the .deb's postinst on
// Linux. It may run again (a repair, or the installer run a second time): every step checks what is there first and keeps
// the database, its passwords and the business's data.
//   1. PostgreSQL: on Windows the bundled one, its data in the data folder, a Windows service on port 54320 that answers this
//      computer only; on Linux the system's own (the .deb depends on it). An administrator login with a password made here
//      (never typed by anyone, never shown).
//   2. The database "fasolya": every local migration (migrate.ts), the program's own login fasolya_server (setup.ts).
//   3. config.env in the data folder: the two database addresses, the cloud's address and publishable key (from the build:
//      install.env), readable by the program alone. Why a file: no password on a service's command line.
//   4. The first version's folder (versions/<version>) and versions/current: the launcher (run.mjs) runs it.
//   5. Windows only: the program as the Windows service "Fasolya" (WinSW), after PostgreSQL, restarted on failure; and a
//      firewall rule letting the shop's tablets reach the program (ports 80 and 443, and the Wi-Fi name, mDNS).
//      Port 3400 is the setup page on this computer only (port.ts); the firewall does not open it.
//      (Linux: the .deb's systemd unit and its postinst do these.)
// Why a program and not the installer's own script: the same steps on both systems, written once and tested.
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { chmodSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import pg from "pg";
import { migrate } from "../server/src/migrate.ts";
import { createServerLogin } from "../server/src/setup.ts";
import { compareVersions } from "../server/src/releases.ts";
import { readEnvFile } from "./run.mjs";

/** A password nobody types: 32 letters and digits (no quote or symbol a connection address would have to escape). */
export const secret = () => randomBytes(32).toString("base64").replace(/[^A-Za-z0-9]/g, "").slice(0, 32).padEnd(32, "x");

/** config.env as KEY=VALUE lines, readable by its owner only (on Windows the data folder's own rights hold it). */
export function writeConfig(file: string, values: Record<string, string>) {
  const text = "# the shop PC's settings, written by first-run.ts; the passwords here are this PC's own\n"
    + Object.entries(values).map(([k, v]) => `${k}=${v}`).join("\n") + "\n";
  writeFileSync(file, text, { mode: 0o600 });
  if (process.platform !== "win32") chmodSync(file, 0o600);
}

/** The database: made if missing (as a local database: app.origin 'local', clock in UTC), migrated, and the program's
 *  own login made or given a new password. The business's data is never touched. */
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

/** Waits until PostgreSQL answers (it starts as a service), at most 90 seconds. */
async function reachable(url: string) {
  for (let i = 0; i < 90; i++) {
    const c = new pg.Client({ connectionString: `${url}/postgres` });
    try { await c.connect(); await c.end(); return; } catch { await new Promise((r) => setTimeout(r, 1000)); }
  }
  throw new Error("PostgreSQL did not start: see the PostgreSQL log in the data folder");
}

const run = (cmd: string, args: string[], opts: { input?: string } = {}) =>
  execFileSync(cmd, args, { stdio: ["pipe", "inherit", "inherit"], input: opts.input });

/** Windows: the bundled PostgreSQL in the data folder, as its own service; returns the administrator's address. */
async function windowsPostgres(pgDir: string, dataDir: string, saved: Record<string, string>): Promise<string> {
  const pgData = join(dataDir, "pgdata");
  const port = "54320";
  let password = /^postgres:\/\/fasolya_admin:([A-Za-z0-9]+)@/.exec(saved.FASOLYA_ADMIN_DB_URL ?? "")?.[1] ?? null;
  if (!existsSync(join(pgData, "PG_VERSION"))) {
    password = secret();
    const pw = join(dataDir, "pw.tmp");
    writeFileSync(pw, password);
    try { run(join(pgDir, "bin", "initdb.exe"), ["-D", pgData, "-U", "fasolya_admin", "-A", "scram-sha-256", `--pwfile=${pw}`, "-E", "UTF8", "--locale=C"]); }
    finally { rmSync(pw, { force: true }); }
    // this computer only, on its own port (another PostgreSQL on 5432 stays untouched)
    writeFileSync(join(pgData, "postgresql.auto.conf"), `port = ${port}\nlisten_addresses = 'localhost'\n`, { flag: "a" });
    // the data folder answers SYSTEM and administrators only (fasolya.nsi); the PostgreSQL service runs as NetworkService
    run("icacls", [pgData, "/grant", "NT AUTHORITY\\NetworkService:(OI)(CI)F", "/T", "/Q"]);
  }
  if (!password) throw new Error("this PC's database exists but config.env lost its password: reinstall to start again");
  try { run(join(pgDir, "bin", "pg_ctl.exe"), ["register", "-N", "FasolyaPostgreSQL", "-D", pgData, "-S", "auto", "-U", "NT AUTHORITY\\NetworkService"]); }
  catch { /* registered already (a repair) */ }
  try { run("net", ["start", "FasolyaPostgreSQL"]); } catch { /* running already */ }
  const url = `postgres://fasolya_admin:${password}@127.0.0.1:${port}`;
  await reachable(url);
  return url;
}

/** Linux: the system's PostgreSQL (the .deb depends on it): an administrator login made through its own peer login. */
async function linuxPostgres(saved: Record<string, string>): Promise<string> {
  let password = /^postgres:\/\/fasolya_admin:([A-Za-z0-9]+)@/.exec(saved.FASOLYA_ADMIN_DB_URL ?? "")?.[1] ?? null;
  if (!password) {
    password = secret();
    // the password goes on psql's standard input, never on a command line other users can read
    run("runuser", ["-u", "postgres", "--", "psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", "postgres"], { input:
      `DO $$ BEGIN IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'fasolya_admin') THEN ALTER ROLE fasolya_admin SUPERUSER LOGIN PASSWORD '${password}';
       ELSE CREATE ROLE fasolya_admin SUPERUSER LOGIN PASSWORD '${password}'; END IF; END $$;\n` });
  }
  const url = `postgres://fasolya_admin:${password}@127.0.0.1:5432`;
  await reachable(url);
  return url;
}

/** Windows: the program as the service "Fasolya" (WinSW), started after PostgreSQL; and the firewall rule. */
function windowsService(installDir: string, dataDir: string) {
  const exe = join(installDir, "FasolyaService.exe");
  writeFileSync(join(installDir, "FasolyaService.xml"), `<service>
  <id>Fasolya</id>
  <name>Fasolya shop PC</name>
  <description>Fasolya's shop PC: the business's tablets, printers and its copy of the cloud.</description>
  <executable>%BASE%\\node\\node.exe</executable>
  <arguments>"%BASE%\\run.mjs"</arguments>
  <env name="FASOLYA_DATA_DIR" value="${dataDir}"/>
  <startmode>Automatic</startmode>
  <depend>FasolyaPostgreSQL</depend>
  <onfailure action="restart" delay="5 sec"/>
  <resetfailure>1 hour</resetfailure>
  <stoptimeout>40 sec</stoptimeout>
  <logpath>${join(dataDir, "logs")}</logpath>
  <log mode="roll-by-size"><sizeThreshold>10240</sizeThreshold><keepFiles>5</keepFiles></log>
</service>
`);
  try { run(exe, ["stop"]); } catch { /* not running */ }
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

/** The whole first run: node first-run.ts <windows|linux> <installDir> <dataDir> <version> */
export async function firstRun(system: "windows" | "linux", installDir: string, dataDir: string, version: string) {
  mkdirSync(join(dataDir, "versions"), { recursive: true });
  mkdirSync(join(dataDir, "logs"), { recursive: true });
  const configFile = join(dataDir, "config.env");
  const saved = existsSync(configFile) ? readEnvFile(readFileSync(configFile, "utf8")) as Record<string, string> : {};
  const build = readEnvFile(readFileSync(join(installDir, "install.env"), "utf8")) as Record<string, string>;
  const versionDir = join(dataDir, "versions", version);
  const adminServer = system === "windows" ? await windowsPostgres(join(installDir, "pgsql"), dataDir, saved) : await linuxPostgres(saved);
  const serverPassword = secret();
  await prepareDatabase(adminServer, "fasolya", join(versionDir, "sql", "migrations"), serverPassword);
  const port = adminServer.split(":").pop()!;
  writeConfig(configFile, {
    FASOLYA_DB_URL: `postgres://fasolya_server:${serverPassword}@127.0.0.1:${port}/fasolya`,
    FASOLYA_ADMIN_DB_URL: `${adminServer}/fasolya`,
    FASOLYA_CLOUD_URL: build.FASOLYA_CLOUD_URL ?? "",
    FASOLYA_CLOUD_KEY: build.FASOLYA_CLOUD_KEY ?? "",
    FASOLYA_PORT: "3400",
  });
  // the launcher runs this version from now on (an update later moves it on); installing a newer installer moves it on too,
  // keeping the one before to go back to; a repair with an older installer keeps the newer one already running
  const current = join(dataDir, "versions", "current");
  const running = existsSync(current) ? readFileSync(current, "utf8").trim() : null;
  if (!running || compareVersions(version, running) > 0) {
    if (running) writeFileSync(join(dataDir, "versions", "previous"), running);
    writeFileSync(current, version);
  }
  if (system === "windows") windowsService(installDir, dataDir);
}

if (process.argv[1]?.endsWith("first-run.ts")) {
  const [system, installDir, dataDir, version] = process.argv.slice(2);
  if ((system !== "windows" && system !== "linux") || !installDir || !dataDir || !/^\d+\.\d+\.\d+$/.test(version ?? "")) {
    console.error("usage: node first-run.ts <windows|linux> <installDir> <dataDir> <version>");
    process.exit(2);
  }
  firstRun(system, installDir, dataDir, version).then(() => console.log("Fasolya is set up."), (e) => { console.error(String((e as Error).message)); process.exit(1); });
}

