// shop-pc/server/src/computer/clock.ts — LOCAL CLOCK RULE (design notes; built 2026-12-02): on a shop PC every bill, payment and
// expense gets its time from this PC, so its clock must be right, and somebody must be told when it is not.
//   1. Automatic time is on. Windows: set at each start (autoTime), also for a clock years off, which Windows does not correct
//      on its own. Linux: the package does it (shop-pc/installer/deb/postinst).
//   2. The clock is compared with the cloud's at start and every 10 minutes; every minute until the first answer and while it
//      is wrong. More than 5 minutes apart is wrong: the owner sees a line in the app (the setup page too), and the
//      developer's log gets SYNC_CLOCK_DRIFT, once a day while it lasts. It never blocks work.
//   3. Without internet the last answer is used, counted on with the PC's own uninterrupted counter, so a clock set right (or
//      wrong) meanwhile is seen. A PC that never had an answer since its start cannot know.
//   4. When the clock jumps, the PC looks at its cloud logins at once (onChange). Why: their end was judged with the wrong
//      time. Example: a PC that started in 2020 thought a login run out yesterday was good for six more years.
//   5. Staff logins go by loginNow(), never by the clock alone: the cloud's time while the clock is wrong; without an answer
//      yet, never earlier than the last right time (kept in a small file every minute, counted on). Why: a login carries the
//      time it was made, and every check compares it. Example: the PC woke up in 2020 and no tablet could log in, although a
//      wrong clock must never block work. The PC's own logins to the cloud too (pairing.ts): their end is the cloud's time. Example:
//      a clock 2 days behind renewed a 24-hour login after 60 hours, and for 36 hours no app order came and nothing was synced.
//      A password change is dated with it too (db.ts gives it to the database, fn_login_time). Example: the clock a day ahead,
//      Omar's new password was refused until the next day; a day behind, the phone with his old password kept working.
//      Only the cloud's secure answer counts for them (point 6).
//      Dated while the clock was fast with no internet, the change counts as now once the right time is known (0227); a login
//      signed while it was fast is refused once the login changes within the hour before its time (0228).
//   6. An answer read without the certificate (a clock years off refuses it) is for the warning only, never for a login, never
//      kept in the file, and not even asked for once the cloud answered securely since the start (owner, 2026-12-22, the
//      security review). Why: anyone on the shop's Wi-Fi can answer in the cloud's place there. Example: he shows the PC an old
//      certificate, then says it is 13 hours later; every tablet was logged out, and again after every login.
//      The cost: a PC started years ahead logs everyone in on that date, and once more when its clock is right (as without
//      internet); one started in the past goes by the last right time.
//   7. Time-sensitive background jobs on a hybrid PC (hourly.ts: run_daily_jobs, make_monthly_snapshots, cleanup_sync_queue,
//      cleanup_request_keys, fn_mark_closed_bills_printed) run only while trusted() is true: the cloud answered securely at
//      least once since start, and the PC's OS clock is within 5 minutes of that real time (counted on with steady(), so an
//      internet outage after verification still counts as trusted unless the OS clock drifts). Why: booting ahead of real time
//      (before w32tm /resync finishes, offline, or on Linux) otherwise freezes wrong or future locked monthly snapshots (and
//      syncs them to the cloud), stamps daily_job_run.last_day in the future, or deletes 30-day sync history prematurely.
//      When trusted() transitions from false to true, onTrusted() wakes hourly.ts right away so missed work catches up.
// Example: the power went out at night and Riva's PC woke up on 1 January 2020; she sold all day, and "today" showed 0.
import { readFileSync, renameSync, writeFileSync } from "node:fs";
import { runCommand, type RunAsync } from "./awake.ts";

export const WRONG_MS = 5 * 60_000;
const W32 = "HKLM\\SYSTEM\\CurrentControlSet\\Services\\W32Time";

/** Windows: "Set time automatically" on, its service started with the PC, and any size of error corrected (its own limit is
 *  15 hours). In order; the last one makes the service read the settings. */
export const AUTO_TIME: [string, string[]][] = [
  ["reg.exe", ["add", `${W32}\\Parameters`, "/v", "Type", "/t", "REG_SZ", "/d", "NTP", "/f"]],
  ...["MaxPosPhaseCorrection", "MaxNegPhaseCorrection"].map((x): [string, string[]] =>
    ["reg.exe", ["add", `${W32}\\Config`, "/v", x, "/t", "REG_DWORD", "/d", "0xffffffff", "/f"]]),
  ["sc.exe", ["config", "w32time", "start=", "auto"]],
  ["sc.exe", ["start", "w32time"]],              // refused when it runs already
  ["w32tm.exe", ["/config", "/update"]],
];

export async function autoTime(run: RunAsync = runCommand, platform: string = process.platform) {
  if (platform !== "win32") return;
  for (const [cmd, args] of AUTO_TIME) await run(cmd, args).catch(() => undefined);   // clock.check says when it did not help
}

/** The cloud's time from the Date line of any answer; null when it cannot be reached. A clock years off refuses the cloud's
 *  certificate by its dates; only then, and only when asked for (`plain`), is the same address asked without it. That answer is
 *  not `secure`: anyone on the Wi-Fi could have written it, so it is used for the warning and nothing else (point 6). */
async function cloudTime(url: string, doFetch: typeof fetch, plain: boolean): Promise<{ time: number; secure: boolean } | null> {
  const ask = async (u: string) => {
    const r = await doFetch(u, { method: "HEAD", redirect: "manual", signal: AbortSignal.timeout(8_000) });
    const t = Date.parse(r.headers.get("date") ?? "");
    return Number.isNaN(t) ? null : t;
  };
  const said = (time: number | null, secure: boolean) => (time === null ? null : { time, secure });
  try { return said(await ask(url), true); } catch (e) {
    const code = (e as { cause?: { code?: string } }).cause?.code;
    if (!plain || (code !== "CERT_NOT_YET_VALID" && code !== "CERT_HAS_EXPIRED")) return null;
    return said(await ask(url.replace(/^https:/, "http:")).catch(() => null), false);
  }
}

export function startClock(opts: { cloudUrl: string;
  /** the developer's log (errorlog.ts); false while the PC has no business to log it for: asked again the next minute */
  warn: (here: Date, cloud: Date) => Promise<boolean>;
  /** the PC's clock jumped */
  onChange?: () => void;
  /** the PC's OS clock was just verified within 5 minutes of the cloud's secure clock (wakes hourly.ts) */
  onTrusted?: () => void;
  /** where the last right time is kept, so a restart knows it */
  file?: string;
  /** asks Windows to correct the clock now */
  correct?: () => Promise<unknown>;
  fetch?: typeof fetch; now?: () => number; steady?: () => number; log?: (m: string) => void }) {
  const now = opts.now ?? Date.now, steady = opts.steady ?? (() => performance.now());
  const say = opts.log ?? ((m: string) => console.log(`clock: ${m}`));
  type Said = { cloud: number; at: number } | null;   // the cloud's time, and our steady counter then
  let known: Said = null;   // its last secure answer
  let hint: Said = null;    // without a secure one since the start: what the plain address said, for the warning only (point 6)
  let askedAt = -Infinity, warnedAt = -Infinity, offset = now() - steady(), busy = false, wasTrusted = false;
  const counted = (s: Said) => (s ? s.cloud + (steady() - s.at) : null);
  /** What the time really is, as far as this PC knows for sure: logins go by it. */
  const real = () => counted(known);
  /** The same for the warning, where the plain answer will do. */
  const shown = () => real() ?? counted(hint);
  const off = (r: number | null) => r !== null && Math.abs(now() - r) > WRONG_MS;
  const wrong = () => off(shown());
  /** True only once the cloud securely confirmed real time since start AND the OS clock is within 5 minutes of it (point 7). */
  const trusted = () => { const r = real(); return r !== null && !off(r); };
  // the latest time known to have passed: the file's, or the clock's at this start; counted on from there
  let kept = 0;
  try { kept = Number(readFileSync(opts.file ?? "", "utf8")) || 0; } catch { /* none yet */ }
  const floor = { time: Math.max(kept, now()), at: steady() };
  /** The time for staff logins (point 5 above). A wrong clock without any secure answer from the cloud yet can only be held back from
   *  going backwards; one that jumped ahead is believed until the cloud answers, and then everyone whose login was made more
   *  than an hour ahead logs in once more (jwt.ts: verifyJwt), so a password changed meanwhile logs them out. */
  const loginNow = () => (real() === null ? Math.max(now(), floor.time + steady() - floor.at) : off(real()) ? real()! : now());
  /** Only a time the cloud confirmed is kept: a clock that jumped to 2030 must not be remembered. */
  const keep = () => {
    if (!opts.file || real() === null) return;
    try { writeFileSync(`${opts.file}.new`, String(Math.floor(loginNow())), { flush: true }); renameSync(`${opts.file}.new`, opts.file); } catch { /* a full disk: the next minute */ }
  };

  async function check() {
    if (busy) return;
    busy = true;
    try {
      const jumped = Math.abs(now() - steady() - offset) > WRONG_MS;
      offset = now() - steady();
      if (jumped) { say("the clock was changed"); opts.onChange?.(); }
      if (!known || wrong() || steady() - askedAt >= 10 * 60_000) {
        askedAt = steady();
        const t = await cloudTime(opts.cloudUrl, opts.fetch ?? fetch, !known);
        if (t?.secure) { known = { cloud: t.time, at: steady() }; hint = null; } else if (t) hint = { cloud: t.time, at: steady() };
      }
      keep();
      const ok = trusted();
      if (ok && !wasTrusted) { wasTrusted = true; opts.onTrusted?.(); }
      else if (!ok) wasTrusted = false;
      if (!wrong()) { warnedAt = -Infinity; return; }
      await opts.correct?.().catch(() => undefined);
      if (steady() - warnedAt >= 24 * 3_600_000) {
        const here = new Date(now()), cloud = new Date(shown()!);
        if (await opts.warn(here, cloud).catch((e) => { say(`not logged: ${(e as Error).message}`); return false; })) {
          warnedAt = steady();
          say(`wrong: ${here.toISOString()} here, ${cloud.toISOString()} on the cloud`);
        }
      }
    } finally { busy = false; }
  }
  void check();
  const timer = setInterval(() => void check(), 60_000);
  timer.unref();
  return { wrong, trusted, loginNow, check, stop: () => clearInterval(timer) };
}
