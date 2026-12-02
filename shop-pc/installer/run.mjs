// shop-pc/installer/run.mjs — the launcher: the one thing the Windows service (WinSW) and the Linux service (systemd) start.
// It stays the same across updates (the installer puts it beside Node, outside every version folder) and runs the shop PC
// program of the version named in versions/current (CLAUDE.md section 2, Releases and updates):
//   - the program asks for the next version by writing versions/next and stopping with code 75 (updates.ts); the launcher
//     then starts that one, keeping the one before in versions/previous;
//   - a new version that stops within 2 minutes (a migration that failed, a crash at start) is set aside in bad.json and
//     the launcher goes back to the one before, so a failed update never stops the business (SCHEMA DEPLOYMENT RULE);
//   - once the new one has run 2 minutes, every older version but the one before is deleted (never before: a broken
//     download that already deleted the old version would leave the shop with no server);
//   - any other stop starts it again, after 1, 2, 4 … at most 30 seconds.
// Its settings come from config.env in the data folder (written once by the first-run setup, first-run.ts), so no password
// is ever on the service's command line.
import { spawn } from "node:child_process";
import { existsSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

export const SWAP = 75;            // the program's "start the next version" exit code
const TRIAL_MS = 2 * 60_000;       // a new version that runs this long works

/** KEY=VALUE lines (blank lines and # comments skipped), as first-run.ts writes them. */
export function readEnvFile(text) {
  const out = {};
  for (const line of text.split(/\r?\n/)) {
    const m = /^\s*([A-Z0-9_]+)=(.*)$/.exec(line);
    if (m && !line.trimStart().startsWith("#")) out[m[1]] = m[2];
  }
  return out;
}

/** The launcher's own state files in versions/: what to run, the one before, the one asked for next, the bad ones. */
export function launcherState(versionsDir) {
  const read = (n) => { try { return readFileSync(join(versionsDir, n), "utf8").trim() || null; } catch { return null; } };
  const write = (n, v) => { if (v === null) rmSync(join(versionsDir, n), { force: true }); else writeFileSync(join(versionsDir, n), v); };
  return {
    get current() { return read("current"); }, set current(v) { write("current", v); },
    get previous() { return read("previous"); }, set previous(v) { write("previous", v); },
    get next() { return read("next"); }, set next(v) { write("next", v); },
    markBad(v, at) {
      let bad = {};
      try { bad = JSON.parse(readFileSync(join(versionsDir, "bad.json"), "utf8")); } catch { /* none yet */ }
      bad[v] = at;
      writeFileSync(join(versionsDir, "bad.json"), JSON.stringify(bad));
    },
    /** Deletes every version folder but these two (and any half-unpacked one). */
    keepOnly(a, b) {
      for (const d of readdirSync(versionsDir, { withFileTypes: true })) {
        if (d.isDirectory() && d.name !== a && d.name !== b && /^\d+\.\d+\.\d+$/.test(d.name)) rmSync(join(versionsDir, d.name), { recursive: true, force: true });
      }
    },
  };
}

/** The launcher's loop. `start(version)` runs one version and resolves with its exit code (tests pass their own). */
export async function launch({ versionsDir, start, now = Date.now, wait = (ms) => new Promise((r) => setTimeout(r, ms)), log = console.log, rounds = Infinity }) {
  const s = launcherState(versionsDir);
  let trial = false, backoff = 1_000;
  for (let i = 0; i < rounds; i++) {
    const next = s.next;
    if (next && existsSync(join(versionsDir, next))) {
      s.previous = s.current; s.current = next; trial = true;
      log(`starting ${next} (the one before: ${s.previous ?? "none"})`);
    }
    s.next = null;
    const version = s.current;
    if (!version || !existsSync(join(versionsDir, version))) throw new Error(`no version to run in ${versionsDir}`);
    const began = now();
    let settled = false;
    // the new version proved itself: older ones go (the one before stays, to go back to)
    const proof = setTimeout(() => { if (trial && !settled) { trial = false; s.keepOnly(s.current, s.previous); log(`${version} works`); } }, TRIAL_MS);
    proof.unref?.();
    const code = await start(version);
    settled = true;
    clearTimeout(proof);
    const ran = now() - began;
    if (code === SWAP) { backoff = 1_000; continue; }
    if (trial && ran < TRIAL_MS && s.previous) {
      log(`${version} stopped after ${Math.round(ran / 1000)} s: going back to ${s.previous}`);
      s.markBad(version, now());
      s.current = s.previous; s.previous = null; trial = false;
      continue;
    }
    if (trial && ran >= TRIAL_MS) { trial = false; s.keepOnly(s.current, s.previous); }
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
  let child = null;
  const stop = (sig) => { if (child) child.kill(sig); else process.exit(0); };
  process.on("SIGTERM", () => stop("SIGTERM"));
  process.on("SIGINT", () => stop("SIGINT"));
  await launch({ versionsDir, start: (version) => new Promise((resolve) => {
    const dir = join(versionsDir, version);
    child = spawn(process.execPath, [join(dir, "shop-pc", "server", "src", "main.ts")], {
      cwd: dir, stdio: "inherit",
      env: { ...env, FASOLYA_VERSION: version, FASOLYA_APP_DIR: join(dir, "apps", "staff", "out"), FASOLYA_MIGRATIONS_DIR: join(dir, "sql", "migrations") },
    });
    child.on("exit", (code, signal) => { child = null; if (signal === "SIGTERM" || signal === "SIGINT") process.exit(0); resolve(code ?? 1); });
  }) });
}
