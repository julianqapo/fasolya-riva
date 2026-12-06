// shop-pc/server/src/updates/updates.ts — the shop PC keeps itself up to date (CLAUDE.md section 2, Releases and updates):
//   - every hour (and a minute after it starts) it reads releases.json and its signature from Supabase Storage (the
//     'releases' bucket, public to read; only the release workflow writes it) and checks them with the release key it
//     got at install (releases.ts);
//   - a newer version is downloaded in the background, its size and SHA-256 checked against the signed list, and unpacked
//     next to the running one (versions/<version>); nothing changes for the shop yet;
//   - nothing installs by itself, at any hour (owner, 2026-12-03): a version that is ready is told to the owner on every
//     screen of the shop PC's address (apps/staff/app/update-notice.tsx), and installed when the owner taps Update now: the
//     program finishes what it is printing, stops, and the launcher (run.mjs) starts the new version, which runs its new
//     migrations first. A version that does not start is set aside for a day and the launcher goes back to the one before;
//   - a version marked withdrawn in the signed list is the same: the newest one before it is downloaded, the owner is told that
//     this one has a problem, and goes back with the same tap;
//   - the runtime a version names in its runtime.json (Node.js; PostgreSQL's program files on Windows) is fetched with it
//     when this PC does not have that one yet, checked the same way, and the version counts as ready only then;
//   - on Linux, PostgreSQL is the system's own: once a new version works, 2 minutes after the owner's tap, the program asks the
//     system's root helper for PostgreSQL's waiting fixes (shop-pc/installer/deb: fasolya-postgres-fixes; main.ts). Why then: it
//     restarts the database for a few seconds, so it belongs to the moment the owner chose.
// Why a person: only they know when the shop is quiet. (Replaced 2026-12-03: at 4 am by itself, and PostgreSQL's fixes at 4:30.
// A bar that closes at 5 am was updated in the middle of its night.)
import { existsSync, readFileSync, readdirSync, renameSync, writeFileSync } from "node:fs";
import { mkdir, rm, statfs } from "node:fs/promises";
import { join } from "node:path";
import { Readable } from "node:stream";
import { chooseVersion, compareVersions, readSignedList, renameWhenFree, runtimeOf, sha256Aside, untarGz, type Platform, type Release, type ReleaseFile } from "./releases.ts";

export type UpdateStatus = {
  /** the version running now */
  version: string;
  /** a newer one (or, after a withdrawal, the one to go back to), and whether it is downloaded and ready */
  available: { version: string; ready: boolean; back: boolean } | null;
  /** the last thing that went wrong, as a code (CLOUD_UNREACHABLE, UPDATE_BAD_SIGNATURE, UPDATE_BAD_PACKAGE, UPDATE_NOT_FOUND,
   *  UPDATE_DISK_FULL, UPDATE_NOT_SAVED: the files could not be saved, e.g. an antivirus holds them, UPDATE_POSTGRES_FAILED:
   *  PostgreSQL's fixes failed) */
  problem: string | null;
};

const HOUR = 60 * 60_000;
/** A download is given up when nothing arrives for this long. */
const QUIET_MS = 60_000;
/** The list is a few KB a release; far more is not the list. */
const LIST_MAX = 10 * 1024 * 1024;
/** The free space a download needs (bytes): a version, its Node.js and PostgreSQL, unpacked, with room to spare. */
const ROOM = 500 * 1024 * 1024;
/** Why files could not be saved, as the owner's code. Why its own: a full disk was called a damaged package, so the owner waited
 *  for Fasolya while deleting old videos would have solved it. */
const notSaved = (e: unknown) => (["ENOSPC", "EDQUOT"].includes((e as NodeJS.ErrnoException).code ?? "") ? "UPDATE_DISK_FULL" : "UPDATE_NOT_SAVED");
/** True for a failure of the disk or its files (the system names its call), never of what the package holds. */
const ofDisk = (e: unknown) => !!(e as NodeJS.ErrnoException).syscall;
/** A version that would not start is skipped this long, then offered again (SCHEMA DEPLOYMENT RULE). */
const BAD_FOR = 20 * HOUR;

/** Tells the launcher (run.mjs) that this version works: until its number is in versions/works, a stop sends the PC back to
 *  the version before. Why the program says it: the launcher once took 2 minutes of running for working. Example: a slow
 *  database kept 1.9 waiting 2.5 minutes, then its migration failed; 1.9 was started again all morning while 1.8 lay on
 *  the disk. Written whole, forced to the disk, then renamed: the power going out never leaves half a number.
 *  Answers whether another version worked here before, so this one was just installed over it. */
export function markWorks(versionsDir: string, version: string): boolean {
  let before = "";
  try { before = readFileSync(join(versionsDir, "works"), "utf8").trim(); } catch { /* a new install */ }
  writeFileSync(join(versionsDir, "works.new"), version, { flush: true });
  renameSync(join(versionsDir, "works.new"), join(versionsDir, "works"));
  return before !== "" && before !== version;
}

export function startUpdates(opts: {
  /** where the versions live (versions/<version>) and the launcher's files (current, next, bad.json) */
  dataDir: string; version: string; platform: Platform;
  /** the 'releases' bucket's public address */
  releasesUrl: string;
  /** where the runtime pieces live (releases.ts: runtimeRoot) */
  runtimeDir: string;
  /** what PostgreSQL's last fixes answered (Linux: the root helper; Windows: the switch, postgres-windows.ts) */
  postgresFixes?: { last(): { at: number; ok: boolean } | null };
  /** the release key's public half, from the install (never from a version folder) */
  publicKey: string;
  /** stops the program after what is printing now, so the launcher starts the next version */
  restart: () => void;
  fetch?: typeof fetch; now?: () => Date; log?: (m: string) => void; checkEveryMs?: number;
  /** tests: the free space (bytes) where a folder is, and the wait between two tries of a rename */
  free?: (folder: string) => Promise<number>; wait?: (ms: number) => Promise<unknown>;
}) {
  const say = opts.log ?? ((m: string) => console.log(`updates: ${m}`));
  const now = opts.now ?? (() => new Date());
  const doFetch = opts.fetch ?? fetch;
  const versions = join(opts.dataDir, "versions");
  const free = opts.free ?? (async (folder: string) => { const d = await statfs(folder); return d.bavail * d.bsize; });
  const base = opts.releasesUrl.replace(/\/+$/, "");
  let target: Release | null = null, ready = false, problem: string | null = null, busy = false, stopped = false;

  /** PostgreSQL's last fixes failed (within two days, so it does not stay forever). */
  const postgresProblem = () => {
    const last = opts.postgresFixes?.last();
    return last && !last.ok && now().getTime() - last.at < 48 * HOUR ? "UPDATE_POSTGRES_FAILED" : null;
  };

  const badFile = join(versions, "bad.json");
  const bad = (): Record<string, number> => { try { return JSON.parse(readFileSync(badFile, "utf8")) as Record<string, number>; } catch { return {}; } };

  /** One file, at most `max` bytes. Given up only when nothing arrives for a minute, however long the whole takes. Why: with 10
   *  minutes in all, a shop whose internet needed 15 was cut off every hour and never got a new version. */
  async function get(path: string, max: number): Promise<Buffer> {
    const cut = new AbortController();
    const wait = () => setTimeout(() => cut.abort(), QUIET_MS);
    let quiet = wait();
    try {
      const r = await doFetch(`${base}/${path}`, { signal: cut.signal, cache: "no-store" });
      if (!r.ok) throw Object.assign(new Error(`answer ${r.status}`), r.status === 404 ? { code: "UPDATE_NOT_FOUND" } : {});
      const parts: Buffer[] = [];
      let size = 0;
      for await (const part of Readable.fromWeb(r.body as never) as AsyncIterable<Buffer>) {
        clearTimeout(quiet);
        quiet = wait();
        parts.push(part);
        // longer than the signed list says: not the listed file, and it might never end
        if ((size += part.length) > max) throw Object.assign(new Error("longer than it should be"), { code: "UPDATE_BAD_PACKAGE" });
      }
      return Buffer.concat(parts);
    } catch (e) {
      // anything not named above is the internet: no connection, or cut off halfway
      const { code, message } = e as Error & { code?: unknown };
      throw Object.assign(new Error(`${path}: ${message}`), { code: String(code).startsWith("UPDATE_") ? code : "CLOUD_UNREACHABLE" });
    } finally { clearTimeout(quiet); cut.abort(); }
  }

  /** One look: the signed list, the version to run, and its package downloaded and unpacked if it is not yet. */
  async function check() {
    if (busy || stopped) return;
    busy = true;
    try {
      const [list, sig] = await Promise.all([get("releases.json", LIST_MAX), get("releases.json.sig", LIST_MAX)]);
      let parsed;
      try { parsed = readSignedList(list, sig, opts.publicKey); }
      catch (e) { throw Object.assign(e as Error, { code: "UPDATE_BAD_SIGNATURE" }); }
      const skip = bad();
      const choice = chooseVersion({ releases: parsed.releases.filter((r) => !(skip[r.version] && now().getTime() - skip[r.version] < BAD_FOR)) },
        opts.version, opts.platform);
      // the same version as the hour before stays ready: only a new choice, or a piece found missing, makes it not ready.
      // Why: the owner taps Update now while the hourly check runs, and it must not answer "nothing is ready"
      if (!choice || choice.version !== target?.version) ready = false;
      target = choice;
      if (!choice) { problem = null; return; }
      const dir = join(versions, choice.version);
      if (!existsSync(join(dir, "shop-pc", "server", "src", "main.ts"))) {
        ready = false;
        say(`downloading ${choice.version}`);
        await fetchInto(choice.files[opts.platform]!, dir);
      }
      // its runtime: each piece its runtime.json names, fetched once (later versions on the same one find it here)
      for (const [kind, v] of Object.entries(runtimeOf(dir))) {
        const piece = join(opts.runtimeDir, `${kind}-${v}`);
        if (existsSync(piece)) continue;
        const file = choice.runtime?.[opts.platform]?.[kind as "node" | "postgres"];
        ready = false;
        if (!file || file.version !== v) throw Object.assign(new Error(`the list has no ${kind} ${v} for ${choice.version}`), { code: "UPDATE_BAD_PACKAGE" });
        say(`downloading ${kind} ${v}`);
        await fetchInto(file, piece);
      }
      if (!ready) say(`${choice.version} is ready; it waits for the owner's Update now`);
      ready = true;
      problem = null;
      await forgetOlder(choice.version);
    } catch (e) {
      problem = ofDisk(e) ? notSaved(e) : (e as { code?: string }).code ?? "UNKNOWN";
      say(`waiting: ${(e as Error).message}`);
    } finally { busy = false; }
  }

  /** Downloaded versions nobody installed and a newer one replaced. Why: nothing installs by itself, so a shop that does not tap
   *  for a year would keep every release of that year. Never the running one, the launcher's, or one it may go back to. */
  async function forgetOlder(chosen: string) {
    const named = ["current", "previous", "next", "works"].map((n) => { try { return readFileSync(join(versions, n), "utf8").trim(); } catch { return ""; } });
    const keep = new Set([chosen, opts.version, ...named]);
    for (const d of readdirSync(versions)) {
      const v = /^(\d+\.\d+\.\d+)(\.part)?$/.exec(d)?.[1];
      if (v && !keep.has(v)) await rm(join(versions, d), { recursive: true, force: true }).catch((e) => say(`${d} not deleted: ${(e as Error).message}`));
    }
  }

  /** One listed file, checked against the signed list, unpacked beside `dir` and then renamed to it: a crash halfway never
   *  leaves half a version (or half a Node.js) under its name. The room is looked at first, so a full disk does not download
   *  the same file again every hour; what could not be saved is taken away, so it never fills the disk further. */
  async function fetchInto(file: ReleaseFile, dir: string) {
    const part = `${dir}.part`;
    await rm(part, { recursive: true, force: true });
    if (await free(opts.dataDir) < ROOM) throw Object.assign(new Error("the disk is full"), { code: "UPDATE_DISK_FULL" });
    const gz = await get(file.name, file.size);
    if (gz.length !== file.size || await sha256Aside(gz) !== file.sha256) throw Object.assign(new Error(`${file.name} is not the one the list names`), { code: "UPDATE_BAD_PACKAGE" });
    try {
      await mkdir(part, { recursive: true });
      await untarGz(gz, part);
      await rm(dir, { recursive: true, force: true });
      await renameWhenFree(part, dir, opts.wait);
    } catch (e) {
      await rm(part, { recursive: true, force: true }).catch(() => undefined);   // held still: the next hour takes it away
      throw ofDisk(e) ? e : Object.assign(e as Error, { code: "UPDATE_BAD_PACKAGE" });
    }
  }

  const first = setTimeout(() => void check(), 60_000);
  const hourly = setInterval(() => void check(), opts.checkEveryMs ?? HOUR);
  for (const t of [first, hourly]) t.unref();

  return {
    check,
    status: (): UpdateStatus => ({ version: opts.version, problem: problem ?? postgresProblem(),
      available: target ? { version: target.version, ready, back: compareVersions(target.version, opts.version) < 0 } : null }),
    /** Update now (the owner; on a PC that does not work yet, whoever sits at it): hands the downloaded version to the launcher and stops this program, after its printing. Refused
     *  when none is ready, or when a full disk cannot even note which one (`problem` says so): it never downloads first. Why: that takes minutes, and the PC would then stop by itself at a moment
     *  nobody chose. */
    updateNow(): boolean {
      if (!target || !ready || stopped) return false;
      try { writeFileSync(join(versions, "next"), target.version); }
      catch (e) { problem = notSaved(e); say(`not installed: ${(e as Error).message}`); return false; }
      stopped = true;
      say(`installing ${target.version}`);
      opts.restart();
      return true;
    },
    stop() { stopped = true; clearTimeout(first); clearInterval(hourly); },
  };
}
export type Updates = ReturnType<typeof startUpdates>;
