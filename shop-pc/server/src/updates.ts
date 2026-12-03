// shop-pc/server/src/updates.ts — the shop PC keeps itself up to date (CLAUDE.md section 2, Releases and updates):
//   - every hour (and a minute after it starts) it reads releases.json and its signature from Supabase Storage (the
//     'releases' bucket, public to read; only the release workflow writes it) and checks them with the release key it
//     got at install (releases.ts);
//   - a newer version is downloaded in the background, its size and SHA-256 checked against the signed list, and unpacked
//     next to the running one (versions/<version>); nothing changes for the shop yet;
//   - it is installed at 4 am in the business's own time zone (a PC that was off then waits for the next 4 am), or at
//     once when the owner taps Update now: the program finishes what it is printing, stops, and the launcher (run.mjs)
//     starts the new version, which runs its new migrations first. A version that does not start is set aside for a day
//     and the launcher goes back to the one before;
//   - a version marked withdrawn in the signed list sends every PC on it back to the newest one before it, at once;
//   - the runtime a version names in its runtime.json (Node.js; PostgreSQL's program files on Windows) is fetched with it
//     when this PC does not have that one yet, checked the same way, and the version counts as ready only then;
//   - on Linux, PostgreSQL is the system's own: every day at 4:30 the program asks the system's root helper to install
//     PostgreSQL's waiting fixes (shop-pc/installer/deb: fasolya-postgres-fixes), so apt never restarts it at dinner time.
// Why 4 am: a few seconds offline then harm nobody; the same seconds at 9 pm on a Friday stop the kitchen's tickets.
import { existsSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { chooseVersion, compareVersions, readSignedList, runtimeOf, sha256, untarGz, type Platform, type Release, type ReleaseFile } from "./releases.ts";

export type UpdateStatus = {
  /** the version running now */
  version: string;
  /** a newer one (or, after a withdrawal, the one to go back to), and whether it is downloaded and ready */
  available: { version: string; ready: boolean; back: boolean } | null;
  /** when it will be installed (the next 4 am here), null when nothing waits */
  installAt: string | null;
  /** the last thing that went wrong, as a code (CLOUD_UNREACHABLE, UPDATE_BAD_SIGNATURE, UPDATE_BAD_PACKAGE,
   *  UPDATE_POSTGRES_FAILED: Linux's 4 am PostgreSQL fixes failed, …) */
  problem: string | null;
};

const HOUR = 60 * 60_000;
/** A version that would not start is skipped this long: the next 4 am tries it again (SCHEMA DEPLOYMENT RULE). */
const BAD_FOR = 20 * HOUR;

/** Tells the launcher (run.mjs) that this version works: until its number is in versions/works, a stop sends the PC back to
 *  the version before. Why the program says it: the launcher once took 2 minutes of running for working. Example: a slow
 *  database kept 1.9 waiting 2.5 minutes, then its migration failed; 1.9 was started again all morning while 1.8 lay on
 *  the disk. Written whole, forced to the disk, then renamed: the power going out never leaves half a number. */
export function markWorks(versionsDir: string, version: string) {
  writeFileSync(join(versionsDir, "works.new"), version, { flush: true });
  renameSync(join(versionsDir, "works.new"), join(versionsDir, "works"));
}

/** The hour (0-23) at `when` in a time zone; the computer's own when the zone is unknown. */
export function hourIn(when: Date, zone: string | null): number {
  try { return Number(new Intl.DateTimeFormat("en-GB", { hour: "2-digit", hourCycle: "h23", timeZone: zone ?? undefined }).format(when)); }
  catch { return when.getHours(); }
}

/** The next 4:00 in a time zone after `now`, found minute by minute over a day (time zones move by whole quarter hours). */
export function nextFourAm(now: Date, zone: string | null): Date {
  const t = new Date(Math.ceil(now.getTime() / 60_000) * 60_000);
  for (let i = 0; i < 26 * 60; i++, t.setTime(t.getTime() + 60_000)) {
    const parts = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: zone ?? undefined }).formatToParts(t);
    if (parts.find((p) => p.type === "hour")?.value === "04" && parts.find((p) => p.type === "minute")?.value === "00") return new Date(t);
  }
  return new Date(now.getTime() + 24 * HOUR);
}

export function startUpdates(opts: {
  /** where the versions live (versions/<version>) and the launcher's files (current, next, bad.json) */
  dataDir: string; version: string; platform: Platform;
  /** the 'releases' bucket's public address */
  releasesUrl: string;
  /** where the runtime pieces live (releases.ts: runtimeRoot) */
  runtimeDir: string;
  /** Linux: asks the root helper for PostgreSQL's waiting fixes (called at 4 am each day), and its last answer */
  postgresFixes?: { request?(): void; last(): { at: number; ok: boolean } | null };
  /** the release key's public half, from the install (never from a version folder) */
  publicKey: string;
  /** the business's time zone (zone.ts; null before pairing: the computer's own) */
  zone: () => Promise<string | null>;
  /** stops the program after what is printing now, so the launcher starts the next version */
  restart: () => void;
  fetch?: typeof fetch; now?: () => Date; log?: (m: string) => void; checkEveryMs?: number;
}) {
  const say = opts.log ?? ((m: string) => console.log(`updates: ${m}`));
  const now = opts.now ?? (() => new Date());
  const doFetch = opts.fetch ?? fetch;
  const versions = join(opts.dataDir, "versions");
  const base = opts.releasesUrl.replace(/\/+$/, "");
  let target: Release | null = null, ready = false, problem: string | null = null, installAt: Date | null = null, busy = false, stopped = false;
  let goingBack = false;   // the running version was withdrawn: its install time is now, at any hour

  /** Linux: the last 4 am PostgreSQL fixes failed (within two days, so one bad night does not stay forever). */
  const postgresProblem = () => {
    const last = opts.postgresFixes?.last();
    return last && !last.ok && now().getTime() - last.at < 48 * HOUR ? "UPDATE_POSTGRES_FAILED" : null;
  };

  const badFile = join(versions, "bad.json");
  const bad = (): Record<string, number> => { try { return JSON.parse(readFileSync(badFile, "utf8")) as Record<string, number>; } catch { return {}; } };

  async function get(path: string): Promise<Buffer> {
    let r: Response;
    try { r = await doFetch(`${base}/${path}`, { signal: AbortSignal.timeout(10 * 60_000), cache: "no-store" }); }
    catch { throw Object.assign(new Error("the releases cannot be reached"), { code: "CLOUD_UNREACHABLE" }); }
    if (!r.ok) throw Object.assign(new Error(`${path}: ${r.status}`), { code: r.status === 404 ? "UPDATE_NOT_FOUND" : "CLOUD_UNREACHABLE" });
    return Buffer.from(await r.arrayBuffer());
  }

  /** One look: the signed list, the version to run, and its package downloaded and unpacked if it is not yet. */
  async function check() {
    if (busy || stopped) return;
    busy = true;
    try {
      const [list, sig] = await Promise.all([get("releases.json"), get("releases.json.sig")]);
      let parsed;
      try { parsed = readSignedList(list, sig, opts.publicKey); }
      catch (e) { throw Object.assign(e as Error, { code: "UPDATE_BAD_SIGNATURE" }); }
      const skip = bad();
      const choice = chooseVersion({ releases: parsed.releases.filter((r) => !(skip[r.version] && now().getTime() - skip[r.version] < BAD_FOR)) },
        opts.version, opts.platform);
      // the same version as the hour before stays ready, with its install time: only a new choice, or a piece found
      // missing, makes it not ready. Why: a check running over 4:00 once set ready to false and the install time to the
      // next day, so a downloaded security fix waited another day
      const same = !!choice && choice.version === target?.version;
      target = choice;
      if (!same) { ready = false; installAt = null; }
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
      ready = true;
      problem = null;
      const back = parsed.releases.find((r) => r.version === opts.version)?.withdrawn === true;
      // going back from a withdrawn version happens at once; a new version waits for 4 am (kept when already set)
      const wasSet = !!installAt;
      if (back) installAt = now();
      else if (!installAt || goingBack) installAt = nextFourAm(now(), await opts.zone().catch(() => null));
      goingBack = back;
      if (!wasSet || back) say(`${choice.version} is ready; it installs ${back ? "now (this version was withdrawn)" : `at ${installAt!.toISOString()}`}`);
    } catch (e) {
      problem = (e as { code?: string }).code ?? "UNKNOWN";
      say(`waiting: ${(e as Error).message}`);
    } finally { busy = false; }
  }

  /** One listed file, checked against the signed list, unpacked beside `dir` and then renamed to it: a crash halfway never
   *  leaves half a version (or half a Node.js) under its name. */
  async function fetchInto(file: ReleaseFile, dir: string) {
    const gz = await get(file.name);
    if (gz.length !== file.size || sha256(gz) !== file.sha256) throw Object.assign(new Error(`${file.name} is not the one the list names`), { code: "UPDATE_BAD_PACKAGE" });
    const part = `${dir}.part`;
    rmSync(part, { recursive: true, force: true });
    mkdirSync(part, { recursive: true });
    try { untarGz(gz, part); }
    catch (e) { rmSync(part, { recursive: true, force: true }); throw Object.assign(e as Error, { code: "UPDATE_BAD_PACKAGE" }); }
    rmSync(dir, { recursive: true, force: true });
    renameSync(part, dir);
  }

  /** Hands the downloaded version to the launcher and stops this program (after its printing). */
  function install() {
    if (!target || !ready || stopped) return false;
    writeFileSync(join(versions, "next"), target.version);
    stopped = true;
    say(`installing ${target.version}`);
    opts.restart();
    return true;
  }

  const first = setTimeout(() => void check(), 60_000);
  const hourly = setInterval(() => void check(), opts.checkEveryMs ?? HOUR);
  // Linux: PostgreSQL's waiting fixes, asked for at 4:30 in the business's time zone each day. Why 4:30 and not 4:00: a
  // new version installs at 4:00 and must not find its database restarting while it runs its migrations
  let fixesAt: Date | null = null;
  const halfPastFour = async (from: Date) => new Date(nextFourAm(from, await opts.zone().catch(() => null)).getTime() + 30 * 60_000);
  const fixes = async () => {
    if (!opts.postgresFixes?.request || stopped) return;
    if (!fixesAt) { fixesAt = await halfPastFour(new Date(now().getTime() - 30 * 60_000)); return; }
    if (now() < fixesAt) return;
    say("asking for PostgreSQL's waiting fixes");
    try { opts.postgresFixes.request(); } catch (e) { say(`cannot ask for PostgreSQL's fixes: ${(e as Error).message}`); }
    fixesAt = await halfPastFour(now());
  };
  /** Is it time? Within the 4 am hour it installs; a PC that slept or was off through 4 am waits for the next one,
   *  never installing at 9 am in the middle of service. Going back from a withdrawn version is at any hour. */
  async function due() {
    if (!installAt || now() < installAt || stopped) return;
    if (goingBack) { install(); return; }
    const zone = await opts.zone().catch(() => null);
    if (hourIn(now(), zone) === 4) install();
    else { installAt = nextFourAm(now(), zone); say(`4 am was missed; ${target?.version} installs at ${installAt.toISOString()}`); }
  }
  // every minute: is it time?
  const clock = setInterval(() => { void due(); void fixes(); }, 60_000);
  for (const t of [first, hourly, clock]) t.unref();

  return {
    check,
    status: (): UpdateStatus => ({ version: opts.version, problem: problem ?? postgresProblem(), installAt: ready && installAt ? installAt.toISOString() : null,
      available: target ? { version: target.version, ready, back: compareVersions(target.version, opts.version) < 0 } : null }),
    /** Update now (the owner): installs the ready version at once; refused when none is ready. */
    async updateNow(): Promise<boolean> {
      if (!ready) await check();
      return install();
    },
    /** the minute clock's work, for the tests */
    tick: async () => { await due(); return fixes(); },
    stop() { stopped = true; clearTimeout(first); clearInterval(hourly); clearInterval(clock); },
  };
}
export type Updates = ReturnType<typeof startUpdates>;
