// shop-pc/installer/run.mjs — the launcher: the one thing the Windows service (WinSW) and the Linux service (systemd) start.
// It stays the same across updates (the installer puts it beside Node, outside every version folder) and runs the shop PC
// program of the version named in versions/current (CLAUDE.md section 2, Releases and updates):
//   - the program asks for the next version by writing versions/next and stopping with code 75 (updates.ts); the launcher
//     then starts that one, keeping the one before in versions/previous; code 75 with no versions/next starts the same one at once;
//   - the program says itself that it works: fully started and 2 minutes on, it writes its version in versions/works
//     (updates.ts: markWorks). A new version that stops before that (a migration that failed, a crash at start), however slow
//     its start, also after the computer restarted, is set aside in bad.json and the launcher goes back to the one before, so
//     a failed update never stops the business (SCHEMA DEPLOYMENT RULE);
//   - when the next version starts, every older one but the one before it is deleted, and only if that one said it works (a
//     broken download that already deleted the old version would leave the shop with no server);
//   - a power cut during an update never leaves it with nothing to run: each note here is written beside the old one, forced
//     to the disk and then swapped in; a note that still cannot be read names nothing, and the last version that worked
//     runs, else the one before, else the newest on the disk. Why: `current` was written over the old one; the power going
//     out at that moment left it empty, and in the morning every tablet said "server offline" with two good versions here;
//   - any other stop starts it again, after 1, 2, 4 … at most 30 seconds;
//   - told to stop itself (the computer shuts down, the service is stopped), it lets the program finish its tickets and ends
//     with it: never starting it again, never calling a new version bad. Why: the program ends by itself with code 0 then,
//     which looked like any other stop; it was started again and cut off by force 40 seconds later, so a ticket could print
//     twice, and a good new version was set aside if the computer was shut down minutes after the update;
//   - each version runs on the Node.js its runtime.json names (runtime/node-<v>, fetched by the updater), else on the
//     launcher's own (the installer's). Why: a security fix to Node.js then reaches the program, which faces the shop's
//     network, with a normal update; the launcher itself only starts programs and keeps the installer's Node.js.
//     With the older versions go the runtime pieces no version folder names any more.
// Its settings come from config.env in the data folder (written once by the first-run setup, first-run.ts), so no password
// is ever on the service's command line.
import { spawn, spawnSync } from "node:child_process";
import { existsSync, readFileSync, readdirSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

export const SWAP = 75;            // the program's "start the next version" exit code
const FRESH_MS = 10 * 60_000;      // a folder younger than this may be the updater's download in progress: never deleted
const VERSION = /^\d+\.\d+\.\d+$/;
const RUNTIME_VERSION = /^\d{1,4}(\.\d{1,4}){1,2}(-\d{1,3})?$/;   // as releases.ts

/** Where the runtime pieces live (as releases.ts: runtimeRoot): beside the program files on Windows, else the data folder. */
export const runtimeRoot = (installDir, dataDir, system = process.platform) =>
  system === "win32" ? join(installDir, "runtime") : join(dataDir, "runtime");

/** The runtime pieces a version folder names in its runtime.json, as folder names ("node-24.23.0"). */
function piecesOf(versionDir) {
  try {
    const r = JSON.parse(readFileSync(join(versionDir, "runtime.json"), "utf8"));
    return Object.entries(r).filter(([k, v]) => (k === "node" || k === "postgres") && RUNTIME_VERSION.test(String(v))).map(([k, v]) => `${k}-${v}`);
  } catch { return []; }
}

/** The Node.js a version runs on: the one its runtime.json names when this PC has it, else the launcher's own. */
export function nodeFor(versionDir, runtimeDir, fallback = process.execPath, system = process.platform) {
  const node = piecesOf(versionDir).find((p) => p.startsWith("node-"));
  const exe = node ? join(runtimeDir, node, system === "win32" ? "node.exe" : "node") : null;
  return exe && existsSync(exe) ? exe : fallback;
}

/** Windows' service of the shop PC's PostgreSQL (first-run.ts registers it). */
export const PG_SERVICE = "FasolyaPostgreSQL";
/** What `sc qc` says the service runs: the folder of PostgreSQL's program files, the whole command line, and what stands after
 *  pg_ctl.exe in it; null when it does not say. The line is known by pg_ctl.exe, not by its label, which Windows may translate.
 *  Why asked of Windows and never kept in a note: a note can be out of date. Example: Riva installs Fasolya again over her
 *  kept data; the note named a folder that is gone, while the service ran from the new one.
 *  @param {string | null | undefined} qc */
export function postgresService(qc) {
  const m = /^[^:\r\n]*:[ \t]*(("?)(\S.*?)[\\/]+bin[\\/]+pg_ctl\.exe\2)([^\r\n]*)/im.exec(qc ?? "");
  return m ? { dir: m[3], line: (m[1] + m[4]).trim(), rest: m[4].trimEnd() } : null;
}
const askWindows = () => process.platform === "win32" ? spawnSync("sc", ["qc", PG_SERVICE], { encoding: "utf8", timeout: 30_000 }).stdout : "";

const fresh = (path, now) => { try { return now - statSync(path).mtimeMs < FRESH_MS; } catch { return false; } };

/** KEY=VALUE lines (blank lines and # comments skipped), as first-run.ts writes them. */
export function readEnvFile(text) {
  const out = {};
  for (const line of text.split(/\r?\n/)) {
    const m = /^\s*([A-Z0-9_]+)=(.*)$/.exec(line);
    if (m && !line.trimStart().startsWith("#")) out[m[1]] = m[2];
  }
  return out;
}

/** The launcher's own state files in versions/: what to run, the one before, the one asked for next, the last one that said it
 *  works (written by the program), the bad ones.
 *  @param {string} versionsDir @param {string | null} [runtimeDir] @param {() => string | null} [serviceSays] */
export function launcherState(versionsDir, runtimeDir = null, serviceSays = askWindows) {
  // a note that is not a version number (cut off by a power cut) names nothing
  const read = (n) => { try { const v = readFileSync(join(versionsDir, n), "utf8").trim(); return VERSION.test(v) ? v : null; } catch { return null; } };
  const write = (n, v) => {
    const f = join(versionsDir, n);
    if (v === null) { rmSync(f, { force: true }); return; }
    writeFileSync(`${f}.new`, v, { flush: true });
    renameSync(`${f}.new`, f);
  };
  const here = (v) => !!v && existsSync(join(versionsDir, v));
  return {
    get current() { return read("current"); }, set current(v) { write("current", v); },
    get previous() { return read("previous"); }, set previous(v) { write("previous", v); },
    get next() { return read("next"); }, set next(v) { write("next", v); },
    get works() { return read("works"); },
    here,
    /** What to run when `current` cannot be read or its folder is gone. */
    fallback() {
      return [read("works"), read("previous")].find(here)
        ?? readdirSync(versionsDir).filter((d) => VERSION.test(d)).sort((a, b) => b.localeCompare(a, "en", { numeric: true }))[0] ?? null;
    },
    markBad(v, at) {
      let bad = {};
      try { bad = JSON.parse(readFileSync(join(versionsDir, "bad.json"), "utf8")); } catch { /* none yet */ }
      bad[v] = at;
      write("bad.json", JSON.stringify(bad));
    },
    /** Deletes every version folder but these two (and any the updater fetched in the last minutes), then every runtime
     *  piece no remaining version folder names (a file in use, on Windows, simply stays until next time). */
    keepOnly(a, b, now = Date.now()) {
      for (const d of readdirSync(versionsDir, { withFileTypes: true })) {
        const path = join(versionsDir, d.name);
        if (d.isDirectory() && d.name !== a && d.name !== b && VERSION.test(d.name) && !fresh(path, now)) rmSync(path, { recursive: true, force: true });
      }
      if (!runtimeDir || !existsSync(runtimeDir)) return;
      const named = new Set(readdirSync(versionsDir, { withFileTypes: true }).filter((d) => d.isDirectory()).flatMap((d) => piecesOf(join(versionsDir, d.name))));
      // the PostgreSQL the Windows service runs now stays, named or not (a switch that failed keeps the older one running);
      // when Windows does not say which, none is deleted
      const inUse = postgresService(serviceSays())?.dir.split(/[\\/]/).pop();
      for (const d of readdirSync(runtimeDir, { withFileTypes: true })) {
        const path = join(runtimeDir, d.name);
        if (d.isDirectory() && !named.has(d.name) && (inUse ? /^(node|postgres)-/ : /^node-/).test(d.name) && d.name.toLowerCase() !== inUse?.toLowerCase() && !fresh(path, now)) {
          try { rmSync(path, { recursive: true, force: true }); } catch { /* in use: next time */ }
        }
      }
    },
  };
}

/** The launcher's loop. `start(version)` runs one version and resolves with its exit code (tests pass their own). */
export async function launch({ versionsDir, runtimeDir = null, start, now = Date.now, wait = (ms) => new Promise((r) => setTimeout(r, ms)), log = console.log, rounds = Infinity }) {
  const s = launcherState(versionsDir, runtimeDir);
  let backoff = 1_000;
  for (let i = 0; i < rounds; i++) {
    if (!s.here(s.current)) {
      const found = s.fallback();
      if (!found) throw new Error(`no version to run in ${versionsDir}`);
      log(`the note of what to run cannot be read: running ${found}`);
      s.current = found;
    }
    const next = s.next;
    // the same one: the power went after it was named and before its request was removed. Taken again, it would become its
    // own "one before", with nothing to go back to
    if (next !== s.current && s.here(next)) {
      // a folder that cannot be deleted now (a file in use on Windows) waits for the next update
      if (s.works === s.current) try { s.keepOnly(next, s.current); } catch (e) { log(`older versions not deleted: ${e.message}`); }
      try {
        s.previous = s.current; s.current = next;
        log(`starting ${next} (the one before: ${s.previous ?? "none"})`);
      } catch (e) { log(`${next} not started, its note cannot be written: ${e.message}`); }
    }
    s.next = null;
    const version = s.current;
    const began = now();
    // a damaged Node.js cannot even begin: the same as a program that stopped at once
    const code = await start(version).catch((e) => { log(`${version} cannot start: ${e.message}`); return 1; });
    const ran = now() - began;
    if (code === SWAP) { backoff = 1_000; continue; }
    if (s.previous && s.works !== version) {
      log(`${version} stopped after ${Math.round(ran / 1000)} s, before it worked: going back to ${s.previous}`);
      s.markBad(version, now());
      s.current = s.previous; s.previous = null;
      continue;
    }
    log(`${version} stopped (${code}); starting it again in ${backoff / 1000} s`);
    await wait(backoff);
    backoff = ran > 60_000 ? 1_000 : Math.min(backoff * 2, 30_000);
  }
}

// started by the service: node run.mjs (FASOLYA_DATA_DIR names the data folder)
if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const root = dirname(fileURLToPath(import.meta.url));
  const dataDir = process.env.FASOLYA_DATA_DIR;
  if (!dataDir) { console.error("FASOLYA_DATA_DIR is not set"); process.exit(2); }
  const env = { ...process.env, ...readEnvFile(readFileSync(join(dataDir, "config.env"), "utf8")), FASOLYA_DATA_DIR: dataDir, FASOLYA_INSTALL_DIR: root };
  const versionsDir = join(dataDir, "versions");
  const runtimeDir = runtimeRoot(root, dataDir);
  let child = null, stopping = false;
  // Windows: the stop (Ctrl+C from WinSW) reaches the program too, since it shares the launcher's console, and kill() there
  // ends it by force, in the middle of a ticket; so the launcher only waits for it (WinSW ends both after 40 seconds).
  const stop = (sig) => {
    stopping = true;
    if (!child) process.exit(0);
    if (process.platform !== "win32") child.kill(sig);
  };
  process.on("SIGTERM", () => stop("SIGTERM"));
  process.on("SIGINT", () => stop("SIGINT"));
  await launch({ versionsDir, runtimeDir, start: (version) => new Promise((resolve, reject) => {
    const dir = join(versionsDir, version);
    const node = nodeFor(dir, runtimeDir);
    if (node !== process.execPath) console.log(`${version} runs on ${node}`);
    child = spawn(node, [join(dir, "shop-pc", "server", "src", "main.ts")], {
      cwd: dir, stdio: "inherit",
      env: { ...env, FASOLYA_VERSION: version, FASOLYA_APP_DIR: join(dir, "apps", "staff", "out"), FASOLYA_MIGRATIONS_DIR: join(dir, "sql", "migrations") },
    });
    child.on("error", (e) => { child = null; reject(e); });
    child.on("exit", (code, signal) => { child = null; if (stopping || signal === "SIGTERM" || signal === "SIGINT") process.exit(0); resolve(code ?? 1); });
  }) });
}
