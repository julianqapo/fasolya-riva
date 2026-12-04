// shop-pc/server/src/postgres-windows.ts — on a Windows shop PC, PostgreSQL's program files follow the release (CLAUDE.md
// section 2, Upgrading PostgreSQL itself): each version names in its runtime.json the PostgreSQL it runs on, and the
// updater fetched that one beside the others (runtime/postgres-<v>, updates.ts). When a version starts on a PC whose
// PostgreSQL service still runs another one, before anything touches the database, the program:
//   1. asks Windows what the service runs (run.mjs: postgresService); a service that cannot be read is left alone, running;
//   2. stops PostgreSQL through its own pg_ctl (not the service manager: the "Fasolya" service depends on it, and Windows
//      refuses to stop a service another running one depends on);
//   3. points the service "FasolyaPostgreSQL" at the new program files (the data folder stays where it is: a fix release,
//      e.g. 17.12 → 17.13, reads the same data);
//   4. starts it and waits until it answers.
// If any of it fails, it puts the old command line back, always starts the service again and keeps working on the old one;
// that version is not tried again for 20 hours (postgres-failed.json), and Settings shows UPDATE_POSTGRES_FAILED. Why always
// started again: the way back once stopped at a check of its own, and PostgreSQL stayed stopped, every tablet with it. Why
// keep working instead of stopping: a failed update must never stop the business (SCHEMA DEPLOYMENT RULE). A big upgrade (17 → 18) converts the data folder
// and is never done here: it is its own release (CLAUDE.md, Upgrading PostgreSQL itself).
// Example: PostgreSQL 17.13 fixes a security hole; release 1.4 names it; Riva taps Update now, her PC starts 1.4, which moves
// PostgreSQL to 17.13 in a few seconds before the tablets reconnect.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { PG_SERVICE, postgresService } from "../../installer/run.mjs";

const FAILED_FOR = 20 * 60 * 60_000;

/** Runs a command and returns what it printed; throws when it fails. `verbatim`: the arguments are one ready command line
 *  (sc.exe's binPath= needs its own quoting). */
export type Run = (cmd: string, args: string[], verbatim?: boolean) => string;

/** The version a folder of PostgreSQL's program files holds (postgres-version.txt, written by the build), or null. */
export function postgresVersionIn(dir: string): string | null {
  try { return readFileSync(join(dir, "postgres-version.txt"), "utf8").trim() || null; } catch { return null; }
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
  if (!o.want) return "same";
  const failed = postgresFailed(o.dataDir);
  if (failed?.version === o.want && now() - failed.at < FAILED_FOR) return "skipped";
  const setFailed = () => {
    try { writeFileSync(join(o.dataDir, "postgres-failed.json"), JSON.stringify({ version: o.want, at: now() })); } catch { /* a full disk: tried again at the next start */ }
  };
  let service = null;
  try { service = postgresService(o.run("sc", ["qc", PG_SERVICE])); } catch (e) { log((e as Error).message); }
  if (!service) {
    log(`Windows does not say what ${PG_SERVICE} runs: left as it is, not moved to ${o.want}`);
    setFailed();
    return "failed";
  }
  const { dir: from, line: before, rest } = service;
  const version = postgresVersionIn(from);
  if (version === o.want) return "same";
  const target = [join(o.runtimeDir, `postgres-${o.want}`), join(o.installDir, "pgsql")].find((d) => postgresVersionIn(d) === o.want);
  if (!target) { log(`${o.want} is not on this PC: staying on ${version}`); return "skipped"; }
  const pgData = join(o.dataDir, "pgdata");
  const dataMajor = existsSync(join(pgData, "PG_VERSION")) ? readFileSync(join(pgData, "PG_VERSION"), "utf8").trim() : null;
  if (dataMajor !== o.want.split(".")[0]) { log(`${o.want} cannot read data of PostgreSQL ${dataMajor}: a big upgrade is its own release`); return "skipped"; }

  const stop = (dir: string) => { try { o.run(join(dir, "bin", "pg_ctl.exe"), ["stop", "-D", pgData, "-m", "fast", "-w", "-t", "60"]); } catch { /* stopped already */ } };
  const point = (line: string) => o.run("sc", [`config ${PG_SERVICE} binPath= "${line.replace(/"/g, '\\"')}"`], true);
  log(`moving from ${version} to ${o.want}`);
  try {
    stop(from);
    point(`"${join(target, "bin", "pg_ctl.exe")}"${rest}`);
    o.run("net", ["start", PG_SERVICE]);
    await o.ready();
  } catch (e) {
    log(`${o.want} did not start (${(e as Error).message}): back to ${version}`);
    setFailed();
    stop(target);
    try { point(before); } catch (e2) { log(`the old command line was not put back: ${(e2 as Error).message}`); }
    // twice: one that was still stopping at the first start is started by the second
    for (let last = false; ; last = true) {
      try { o.run("net", ["start", PG_SERVICE]); } catch { /* running already, or ready() says it is not */ }
      try { await o.ready(); return "failed"; }
      catch (e2) { if (last) throw e2; }   // not even the old one starts: the launcher goes back too
    }
  }
  log(`now on ${o.want}`);
  return "switched";
}
