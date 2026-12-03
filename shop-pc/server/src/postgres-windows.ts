// shop-pc/server/src/postgres-windows.ts — on a Windows shop PC, PostgreSQL's program files follow the release (CLAUDE.md
// section 2, Upgrading PostgreSQL itself): each version names in its runtime.json the PostgreSQL it runs on, and the
// updater fetched that one beside the others (runtime/postgres-<v>, updates.ts). When a version starts on a PC whose
// PostgreSQL service still runs another one, before anything touches the database, the program:
//   1. stops PostgreSQL through its own pg_ctl (not the service manager: the "Fasolya" service depends on it, and Windows
//      refuses to stop a service another running one depends on);
//   2. points the service "FasolyaPostgreSQL" at the new program files (the data folder stays where it is: a fix release,
//      e.g. 17.12 → 17.13, reads the same data);
//   3. starts it and waits until it answers.
// If the new one does not start, it puts the old one back and keeps working on it; that version is not tried again for
// 20 hours (postgres-failed.json), and Settings shows UPDATE_POSTGRES_FAILED. Why keep working instead of stopping: a
// failed update must never stop the business (SCHEMA DEPLOYMENT RULE). A big upgrade (17 → 18) converts the data folder
// and is never done here: it is its own release (CLAUDE.md, Upgrading PostgreSQL itself).
// Example: PostgreSQL 17.13 fixes a security hole; release 1.4 names it; Riva taps Update now, her PC starts 1.4, which moves
// PostgreSQL to 17.13 in a few seconds before the tablets reconnect.
import { existsSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";

export const SERVICE = "FasolyaPostgreSQL";
const FAILED_FOR = 20 * 60 * 60_000;

/** Runs a command and returns what it printed; throws when it fails. `verbatim`: the arguments are one ready command line
 *  (sc.exe's binPath= needs its own quoting). */
export type Run = (cmd: string, args: string[], verbatim?: boolean) => string;

/** The version a folder of PostgreSQL's program files holds (postgres-version.txt, written by the build), or null. */
export function postgresVersionIn(dir: string): string | null {
  try { return readFileSync(join(dir, "postgres-version.txt"), "utf8").trim() || null; } catch { return null; }
}

/** The program files the service runs now: postgres-current.json, written at each switch; before the first switch, the
 *  installer's own (Program Files\Fasolya\pgsql). */
export function currentPostgres(dataDir: string, installDir: string): { version: string | null; dir: string } {
  try {
    const c = JSON.parse(readFileSync(join(dataDir, "postgres-current.json"), "utf8")) as { version?: string; dir?: string };
    if (c.dir) return { version: c.version ?? postgresVersionIn(c.dir), dir: c.dir };
  } catch { /* never switched */ }
  const dir = join(installDir, "pgsql");
  return { version: postgresVersionIn(dir), dir };
}

/** The service's command line with another folder's pg_ctl.exe; refused when the old one is not in it. */
export function swapPgCtl(commandLine: string, fromDir: string, toDir: string): string {
  const from = join(fromDir, "bin", "pg_ctl.exe"), to = join(toDir, "bin", "pg_ctl.exe");
  const at = commandLine.toLowerCase().indexOf(from.toLowerCase());
  if (at < 0) throw new Error(`the service does not run ${from}`);
  return commandLine.slice(0, at) + to + commandLine.slice(at + from.length);
}

/** A version that failed here recently (skipped for 20 hours), for Settings and for the next start. */
export function postgresFailed(dataDir: string): { version: string; at: number } | null {
  try { return JSON.parse(readFileSync(join(dataDir, "postgres-failed.json"), "utf8")) as { version: string; at: number }; } catch { return null; }
}

export async function usePostgres(o: {
  /** the PostgreSQL this version names (runtime.json), none for a version without one */
  want: string | undefined;
  installDir: string; dataDir: string; runtimeDir: string;
  run: Run;
  /** waits until PostgreSQL answers, or throws */
  ready: () => Promise<void>;
  log?: (m: string) => void; now?: () => number;
}): Promise<"same" | "switched" | "skipped" | "failed"> {
  const log = o.log ?? ((m: string) => console.log(`postgres: ${m}`));
  const now = o.now ?? Date.now;
  const cur = currentPostgres(o.dataDir, o.installDir);
  if (!o.want || cur.version === o.want) return "same";
  const failed = postgresFailed(o.dataDir);
  if (failed?.version === o.want && now() - failed.at < FAILED_FOR) return "skipped";
  const target = [join(o.runtimeDir, `postgres-${o.want}`), join(o.installDir, "pgsql")].find((d) => postgresVersionIn(d) === o.want);
  if (!target) { log(`${o.want} is not on this PC: staying on ${cur.version}`); return "skipped"; }
  const pgData = join(o.dataDir, "pgdata");
  const dataMajor = existsSync(join(pgData, "PG_VERSION")) ? readFileSync(join(pgData, "PG_VERSION"), "utf8").trim() : null;
  if (dataMajor !== o.want.split(".")[0]) { log(`${o.want} cannot read data of PostgreSQL ${dataMajor}: a big upgrade is its own release`); return "skipped"; }

  const swap = async (from: string, to: string) => {
    try { o.run(join(from, "bin", "pg_ctl.exe"), ["stop", "-D", pgData, "-m", "fast", "-w", "-t", "60"]); } catch { /* stopped already */ }
    const qc = o.run("sc", ["qc", SERVICE]);
    const line = /BINARY_PATH_NAME\s*:\s*(.+)/.exec(qc)?.[1]?.trim();
    if (!line) throw new Error(`the service ${SERVICE} was not found`);
    const next = swapPgCtl(line, from, to);
    o.run("sc", [`config ${SERVICE} binPath= "${next.replace(/"/g, '\\"')}"`], true);
    o.run("net", ["start", SERVICE]);
    await o.ready();
  };
  log(`moving from ${cur.version} to ${o.want}`);
  try {
    await swap(cur.dir, target);
  } catch (e) {
    log(`${o.want} did not start (${(e as Error).message}): back to ${cur.version}`);
    writeFileSync(join(o.dataDir, "postgres-failed.json"), JSON.stringify({ version: o.want, at: now() }));
    await swap(target, cur.dir);   // throws only when even the old one does not start: the launcher then goes back too
    return "failed";
  }
  const note = join(o.dataDir, "postgres-current.json");
  writeFileSync(`${note}.new`, JSON.stringify({ version: o.want, dir: target }), { flush: true });   // whole, as the launcher's notes (run.mjs)
  renameSync(`${note}.new`, note);
  log(`now on ${o.want}`);
  return "switched";
}
