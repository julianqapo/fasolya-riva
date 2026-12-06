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
//      Dated while the clock was fast with no internet, the change counts as now once the right time is known (0227); a login
//      signed while it was fast is refused once the login changes within the hour before its time (0228).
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
 *  certificate by its dates; only then is the same address asked without it. Why that is safe: the time read is used for a
 *  warning, never to set the clock. */
async function cloudTime(url: string, doFetch: typeof fetch): Promise<number | null> {
  const ask = async (u: string) => {
    const r = await doFetch(u, { method: "HEAD", redirect: "manual", signal: AbortSignal.timeout(8_000) });
    const t = Date.parse(r.headers.get("date") ?? "");
    return Number.isNaN(t) ? null : t;
  };
  try { return await ask(url); } catch (e) {
    const code = (e as { cause?: { code?: string } }).cause?.code;
    if (code !== "CERT_NOT_YET_VALID" && code !== "CERT_HAS_EXPIRED") return null;
    return ask(url.replace(/^https:/, "http:")).catch(() => null);
  }
}

export function startClock(opts: { cloudUrl: string;
  /** the developer's log (errorlog.ts); false while the PC has no business to log it for: asked again the next minute */
  warn: (here: Date, cloud: Date) => Promise<boolean>;
  /** the PC's clock jumped */
  onChange?: () => void;
  /** where the last right time is kept, so a restart knows it */
  file?: string;
  /** asks Windows to correct the clock now */
  correct?: () => Promise<unknown>;
  fetch?: typeof fetch; now?: () => number; steady?: () => number; log?: (m: string) => void }) {
  const now = opts.now ?? Date.now, steady = opts.steady ?? (() => performance.now());
  const say = opts.log ?? ((m: string) => console.log(`clock: ${m}`));
  let known: { cloud: number; at: number } | null = null;   // the cloud's time, and our steady counter then
  let askedAt = -Infinity, warnedAt = -Infinity, offset = now() - steady(), busy = false;
  /** What the time really is, as far as this PC knows. */
  const real = () => (known ? known.cloud + (steady() - known.at) : null);
  const wrong = () => { const r = real(); return r !== null && Math.abs(now() - r) > WRONG_MS; };
  // the latest time known to have passed: the file's, or the clock's at this start; counted on from there
  let kept = 0;
  try { kept = Number(readFileSync(opts.file ?? "", "utf8")) || 0; } catch { /* none yet */ }
  const floor = { time: Math.max(kept, now()), at: steady() };
  /** The time for staff logins (point 5 above). A wrong clock without any answer from the cloud yet can only be held back from
   *  going backwards; one that jumped ahead is believed until the cloud answers, and then everyone whose login was made more
   *  than an hour ahead logs in once more (jwt.ts: verifyJwt), so a password changed meanwhile logs them out. */
  const loginNow = () => (real() === null ? Math.max(now(), floor.time + steady() - floor.at) : wrong() ? real()! : now());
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
        const t = await cloudTime(opts.cloudUrl, opts.fetch ?? fetch);
        if (t !== null) known = { cloud: t, at: steady() };
      }
      keep();
      if (!wrong()) { warnedAt = -Infinity; return; }
      await opts.correct?.().catch(() => undefined);
      if (steady() - warnedAt >= 24 * 3_600_000) {
        const here = new Date(now()), cloud = new Date(real()!);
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
  return { wrong, loginNow, check, stop: () => clearInterval(timer) };
}
