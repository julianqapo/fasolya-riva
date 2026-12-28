// shop-pc/server/src/computer/clock.test.ts — LOCAL CLOCK RULE (clock.ts): a shop PC's clock against the cloud's. The cloud is an answer
// with a Date line (what the real one sends, over https and http); the PC's clock and its steady counter are moved by hand.
// The log row and the owner's status on a real database: shoppc.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { Readable } from "node:stream";
import { createHandler } from "../tablets/server.ts";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { signJwt, verifyJwt } from "../tablets/jwt.ts";
import { autoTime, startClock } from "./clock.ts";
import { createPairing } from "../start/pairing.ts";

const KEY = "k".repeat(64), MIN = 60_000, REAL = Date.parse("2026-12-02T12:00:00Z"), Y2020 = Date.parse("2020-01-01T00:00:00Z");

/** A PC whose clock shows `clock`; `pass` lets real time go by on both. `faked`: someone on the Wi-Fi answers in the cloud's
 *  place, with an old certificate, then without one with a time that much off. */
function pc(clock: number, o: { file?: string; internet?: boolean; warnOk?: () => boolean; faked?: number | null } = {}) {
  const s = { clock, real: REAL, steady: 1000, faked: o.faked ?? null, internet: o.internet ?? true, asked: [] as string[], warned: [] as { here: Date; cloud: Date }[], changed: 0, corrected: 0, trustedEvents: 0 };
  const c = startClock({ file: o.file, cloudUrl: "https://cloud.test", now: () => s.clock, steady: () => s.steady, log: () => undefined,
    warn: async (here, cloud) => { if (!(o.warnOk?.() ?? true)) return false; s.warned.push({ here, cloud }); return true; },
    onChange: () => { s.changed++; }, onTrusted: () => { s.trustedEvents++; }, correct: async () => { s.corrected++; },
    fetch: (async (u: string) => {
      s.asked.push(u);
      if (!s.internet) throw new TypeError("fetch failed", { cause: { code: "ENOTFOUND" } });
      if (s.faked !== null) {
        if (u.startsWith("https:")) throw new TypeError("fetch failed", { cause: { code: "CERT_HAS_EXPIRED" } });
        return new Response(null, { headers: { date: new Date(s.real + s.faked).toUTCString() } });
      }
      // a clock years off: the cloud's certificate is not valid yet, or no more
      if (u.startsWith("https:") && Math.abs(s.clock - s.real) > 60 * 24 * 60 * MIN) {
        throw new TypeError("fetch failed", { cause: { code: s.clock < s.real ? "CERT_NOT_YET_VALID" : "CERT_HAS_EXPIRED" } });
      }
      return new Response(null, { status: 404, headers: { date: new Date(s.real).toUTCString() } });
    }) as unknown as typeof fetch });
  c.stop();   // the minutes are passed by hand
  const settle = () => new Promise((r) => setImmediate(r));
  return { s, wrong: c.wrong, trusted: c.trusted, loginNow: c.loginNow, settle, async pass(ms: number) { s.clock += ms; s.real += ms; s.steady += ms; await c.check(); } };
}

test("a right clock: nobody is told, and the cloud is asked every 10 minutes, not every minute", async () => {
  const p = pc(REAL + 4 * MIN);   // 4 minutes off is still right
  await p.settle();
  assert.equal(p.wrong(), false);
  for (let i = 0; i < 9; i++) await p.pass(MIN);
  assert.equal(p.s.asked.length, 1);
  await p.pass(MIN);
  assert.equal(p.s.asked.length, 2);
  assert.deepEqual([p.s.warned.length, p.s.corrected, p.s.changed], [0, 0, 0]);
});

test("6 minutes off, ahead or behind: wrong, the developer told once a day, Windows asked to correct it every minute", async () => {
  for (const off of [6 * MIN, -6 * MIN]) {
    const p = pc(REAL + off);
    await p.settle();
    assert.equal(p.wrong(), true);
    for (let i = 0; i < 30; i++) await p.pass(MIN);
    assert.equal(p.s.warned.length, 1);
    assert.equal(p.s.warned[0].here.getTime() - p.s.warned[0].cloud.getTime(), off);
    assert.equal(p.s.corrected, 31);
    await p.pass(24 * 60 * MIN);
    assert.equal(p.s.warned.length, 2, "still wrong the next day: told again");
  }
});

test("woken up in 2020: the secure address refuses, the time is read without it, and the line goes once the clock is right", async () => {
  const p = pc(Y2020);
  await p.settle();
  assert.deepEqual(p.s.asked, ["https://cloud.test", "http://cloud.test"]);
  assert.equal(p.wrong(), true);
  p.s.clock = p.s.real;   // someone (or Windows) sets it right
  assert.equal(p.wrong(), false, "at once, before the cloud is asked again");
  await p.pass(MIN);
  assert.equal(p.s.changed, 1, "the PC looks at its cloud logins again now");
  await p.pass(MIN);
  assert.equal(p.s.changed, 1, "once");
});

test("no internet: an unknown clock is never called wrong; a known one is still watched, and nothing waits for the cloud", async () => {
  const never = pc(Y2020, { internet: false });
  await never.settle();
  assert.equal(never.wrong(), false, "nothing to compare with");
  assert.deepEqual(never.s.asked, ["https://cloud.test"], "no internet is not a wrong date: the plain address is not asked");
  const p = pc(REAL);
  await p.settle();
  p.s.internet = false;
  await p.pass(60 * MIN);
  assert.equal(p.wrong(), false);
  p.s.clock -= 3 * 60 * MIN;   // a person sets it 3 hours back during the outage
  await p.pass(MIN);
  assert.equal(p.wrong(), true, "seen without the internet");
});

test("staff logins: a wrong clock never blocks them; the last right time is known after a restart without internet", async () => {
  const file = join(mkdtempSync(join(tmpdir(), "clock-")), "last-time");
  const login = (at: number) => ({ sub: "s", role: "authenticated", id_business: 1, id_staff: 3, iat: at, exp: at + 12 * 3600 });
  const good = async (token: string, p: ReturnType<typeof pc>) => verifyJwt(token, KEY, Math.floor(p.loginNow() / 1000)) !== null;
  // a right clock: the clock itself, kept in the file
  const p = pc(REAL, { file });
  await p.settle();
  assert.equal(p.loginNow(), REAL);
  await p.pass(MIN);
  const before = await signJwt(login(Math.floor(p.loginNow() / 1000)), KEY);
  // set to 2030, then to 2020, while the cloud's time is known: the cloud's time, so nobody is logged out
  for (const wrong of [Date.parse("2030-01-01"), Y2020]) {
    p.s.clock = wrong;
    await p.pass(MIN);
    assert.ok(Math.abs(p.loginNow() - p.s.real) < 2000);
    assert.equal(await good(before, p), true);
    assert.ok(Math.abs(Number(readFileSync(file, "utf8")) - p.s.real) < 2000, "a wrong time is never kept");
  }
  // the power cut: the PC wakes up in 2020, without internet, an hour later
  const woke = pc(Y2020, { file, internet: false });
  await woke.settle();
  assert.ok(woke.loginNow() >= p.s.real - 2000, "never before the last right time");
  assert.equal(await good(before, woke), true, "the waiter's login from before still works");
  await woke.pass(60 * MIN);
  assert.ok(Math.abs(woke.loginNow() - (p.s.real + 60 * MIN)) < 2000, "counted on");
  assert.equal(await good(await signJwt(login(Math.floor(woke.loginNow() / 1000)), KEY), woke), true, "and a new one");
  // the clock goes back while the program runs, with no answer from the cloud since the start, nor a file
  const never = pc(REAL, { internet: false });
  await never.settle();
  never.s.clock = Y2020;
  await never.pass(MIN);
  assert.equal(never.loginNow(), REAL + MIN);
  // a broken file is no time
  writeFileSync(file, "x");
  assert.equal(pc(REAL, { file, internet: false }).loginNow(), REAL);
});

// before, the plain answer was taken like the cloud's own (owner, 2026-12-22, the security review)
test("someone on the Wi-Fi answers in the cloud's place: no login goes by his time, and it is never kept", async () => {
  const login = (at: number) => ({ sub: "s", role: "authenticated", id_business: 1, id_staff: 3, iat: at, exp: at + 12 * 3600 });
  for (const faked of [13 * 60 * MIN, -13 * 60 * MIN, 4 * 365 * 24 * 60 * MIN]) {
    const file = join(mkdtempSync(join(tmpdir(), "clock-")), "last-time");
    const good = async (token: string, p: ReturnType<typeof pc>) => verifyJwt(token, KEY, Math.floor(p.loginNow() / 1000)) !== null;
    // the PC runs, the cloud answered it, then he starts: nothing changes, and he is not even asked
    const p = pc(REAL, { file });
    await p.settle();
    const waiter = await signJwt(login(Math.floor(p.loginNow() / 1000)), KEY);
    p.s.faked = faked;
    for (let i = 0; i < 30; i++) await p.pass(MIN);
    assert.equal(p.loginNow(), p.s.real);
    assert.equal(await good(waiter, p), true, "the waiter stays logged in");
    assert.equal(p.wrong(), false, "and the owner is told nothing false");
    assert.ok(!p.s.asked.some((u) => u.startsWith("http:")), "once the cloud answered, the plain address is never asked");
    // he is there when the PC starts again: the owner may see a false warning, but logins go on by the PC's own time
    const again = pc(p.s.real, { file, faked });
    again.s.real = p.s.real;
    await again.settle();
    for (let i = 0; i < 30; i++) await again.pass(MIN);
    assert.equal(again.loginNow(), again.s.real);
    assert.equal(await good(waiter, again), true, "still logged in");
    assert.equal(again.wrong(), true);
    assert.ok(Number(readFileSync(file, "utf8")) <= p.s.real, "his time is never written down for the next start");
    again.s.faked = null;   // he is gone: the first secure answer ends the warning
    await again.pass(MIN);
    assert.equal(again.wrong(), false);
    assert.equal(again.loginNow(), again.s.real);
  }
});

test("woken up in 2020 with internet: logins go by the last right time, not by the plain answer, until the clock is right", async () => {
  const file = join(mkdtempSync(join(tmpdir(), "clock-")), "last-time");
  writeFileSync(file, String(REAL - 8 * 60 * MIN));   // the power went out 8 hours ago
  const p = pc(Y2020, { file });
  await p.settle();
  assert.equal(p.wrong(), true, "the plain answer is good enough to warn the owner");
  assert.equal(p.loginNow(), REAL - 8 * 60 * MIN);
  const at = Math.floor(p.loginNow() / 1000);
  const waiter = await signJwt({ sub: "s", role: "authenticated", id_business: 1, id_staff: 3, iat: at, exp: at + 12 * 3600 }, KEY);
  await p.pass(60 * MIN);
  assert.equal(p.loginNow(), REAL - 7 * 60 * MIN, "counted on");
  p.s.clock = p.s.real;   // Windows sets it right: the cloud is reached securely again
  await p.pass(MIN);
  assert.equal(p.wrong(), false);
  assert.equal(p.loginNow(), p.s.real);
  assert.notEqual(await verifyJwt(waiter, KEY, Math.floor(p.loginNow() / 1000)), null, "and his login goes on");
});

// before, the end was compared with the PC's own clock: 2 days behind, a 24-hour login was renewed after 60 hours
test("the PC's own cloud logins: renewed before they end, with a clock 2 days behind or ahead", async () => {
  for (const off of [-2, 2]) {
    const p = pc(REAL + off * 24 * 60 * MIN);
    await p.settle();
    let asked = 0, ends = 0;
    const pairing = await createPairing({ own: { read: async () => ({ built: "1", copy: null }), open: async () => undefined }, key: KEY, cloudUrl: "https://cloud.test", cloudKey: "k",
      now: () => Math.floor(p.loginNow() / 1000), fetch: (async () => {
        asked++;
        ends = Math.floor(p.s.real / 1000) + 24 * 3600;
        return new Response(JSON.stringify({ server_token: "a", sync_token: "b", expires_at: ends, id_business: 1, slug: "riva", type: "restaurant", sync_type: "hybrid", switch_requested_to: null }));
      }) as unknown as typeof fetch });
    await pairing.renew();
    // three days, a look every half hour (lifecycle.ts)
    for (let i = 0; i < 3 * 48; i++) {
      await p.pass(30 * MIN);
      await pairing.renew();
      assert.ok(ends > p.s.real / 1000, `clock ${off} days off: the login had ended after ${i / 2} hours`);
    }
    assert.ok(asked <= 7, `asked ${asked} times: about every 12 hours, not at every look`);
  }
});

test("GUARD: everything that makes or checks a login uses loginNow, and hourly jobs are clock-guarded", () => {
  const main = readFileSync(new URL("../main.ts", import.meta.url), "utf8");
  for (const part of [/createPairing\(\{[^;]*now: \(\) => loginNow\(\)/, /createStaffNow\(\{[^\n]*now: loginNow/, /createLive\(\{[^\n]*now: loginNow/, /handlerDeps[^\n]*now: loginNow/, /startClock\(\{[^;]*file: join\(config\.dataDir/, /startClock\(\{[^;]*onTrusted: \(\) => lifecycle\?\.clockTrusted\(\)/, /startLifecycle\(\{[^;]*clockTrusted: clock \? \(\) => clock\.trusted\(\) : undefined/]) assert.match(main, part);
});

test("trusted(): requires a secure cloud time and an OS clock within 5 minutes; fires onTrusted once right", async () => {
  // offline at boot: never trusted until cloud answers securely
  const offline = pc(REAL, { internet: false });
  await offline.settle();
  assert.equal(offline.trusted(), false, "no secure cloud answer yet");
  assert.equal(offline.s.trustedEvents, 0);
  offline.s.internet = true;
  await offline.pass(MIN);
  assert.equal(offline.trusted(), true, "trusted once cloud confirms securely");
  assert.equal(offline.s.trustedEvents, 1);
  // internet drops afterwards: still trusted via steady() until the OS clock itself drifts
  offline.s.internet = false;
  await offline.pass(30 * MIN);
  assert.equal(offline.trusted(), true, "still trusted offline while OS clock tracks steady counter");
  offline.s.clock += 20 * MIN;
  assert.equal(offline.trusted(), false, "immediately untrusted if OS clock jumps ahead offline");
  await offline.pass(MIN);
  offline.s.clock -= 20 * MIN;
  await offline.pass(MIN);
  assert.equal(offline.trusted(), true, "trusted again once OS clock returns to real time");
  assert.equal(offline.s.trustedEvents, 2, "onTrusted fires again after recovering from drift");

  // boot ahead of real time (fast clock): untrusted until fixed, then onTrusted wakes hourly jobs
  for (const off of [2 * 60 * MIN, 40 * 24 * 60 * MIN, -60 * 24 * 60 * MIN]) {
    const fast = pc(REAL + off);
    await fast.settle();
    assert.equal(fast.trusted(), false, `clock off by ${off}ms is never trusted`);
    assert.equal(fast.s.trustedEvents, 0);
    fast.s.clock = fast.s.real;
    await fast.pass(MIN);
    assert.equal(fast.trusted(), true, "trusted once corrected");
    assert.equal(fast.s.trustedEvents, 1, "onTrusted fires once corrected");
  }

  // spoofed plain HTTP answer on Wi-Fi: never trusted
  const spoofed = pc(REAL, { faked: 13 * 60 * MIN });
  await spoofed.settle();
  assert.equal(spoofed.trusted(), false, "plain HTTP hint never grants trust");
  assert.equal(spoofed.s.trustedEvents, 0);
});

test("a PC with no business yet (or a database that refuses): the log row is tried again the next minute, not a day later", async () => {
  let paired = false;
  const p = pc(Y2020, { warnOk: () => paired });
  await p.settle();
  assert.equal(p.s.warned.length, 0);
  paired = true;
  await p.pass(MIN);
  assert.equal(p.s.warned.length, 1);
});

test("Windows: time set by itself, for any size of error, the service started with the PC; other systems: no command", async () => {
  const sent: string[] = [];
  const run = async (cmd: string, args: string[]) => { sent.push([cmd, ...args].join(" ")); if (cmd === "sc.exe") throw new Error("already running"); };
  await autoTime(run, "win32");
  const k = "HKLM\\SYSTEM\\CurrentControlSet\\Services\\W32Time";
  assert.deepEqual(sent, [`reg.exe add ${k}\\Parameters /v Type /t REG_SZ /d NTP /f`,
    `reg.exe add ${k}\\Config /v MaxPosPhaseCorrection /t REG_DWORD /d 0xffffffff /f`, `reg.exe add ${k}\\Config /v MaxNegPhaseCorrection /t REG_DWORD /d 0xffffffff /f`,
    "sc.exe config w32time start= auto", "sc.exe start w32time", "w32tm.exe /config /update"]);
  sent.length = 0;
  await autoTime(run, "linux");
  assert.deepEqual(sent, []);
});

test("GUARD: an installed PC turns automatic time on, and the Linux package brings it", () => {
  const read = (p: string) => readFileSync(new URL(`../../../../${p}`, import.meta.url), "utf8");
  assert.match(read("shop-pc/server/src/main.ts"), /if \(installed\) \{ void keepAwake\(\); void autoTime\(\); \}/);
  assert.match(read("shop-pc/installer/deb/postinst"), /^\s*timedatectl set-ntp true/m);
  assert.match(read("shop-pc/installer/deb/control"), /^Depends:.*systemd-timesyncd \| time-daemon/m, "a PC without any time service gets one");
});

test("the setup page is told: a wrong clock explains a cloud that cannot be reached, and never hides another problem", async () => {
  const ask = async (clockWrong: boolean, problem: string | null) => {
    const handler = createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent",
      setup: { status: () => ({ stage: "ready", slug: "riva", problem }) } as never, clockWrong: () => clockWrong,
      identity: () => ({ slug: "riva", type: "restaurant", ready: true }) });
    return new Promise<unknown[]>((resolve) => {
      const req = Object.assign(Readable.from([]), { method: "GET", url: "/setup/v1/status", headers: { host: "localhost:3400" }, socket: { remoteAddress: "127.0.0.1" } });
      const res = { writeHead: () => res, setHeader: () => res, end: (b: string) => { const j = JSON.parse(b); resolve([j.clock_wrong, j.problem]); } };
      void handler(req as never, res as never);
    });
  };
  assert.deepEqual(await ask(true, null), [true, "CLOCK_WRONG"]);
  assert.deepEqual(await ask(true, "CLOUD_UNREACHABLE"), [true, "CLOCK_WRONG"], "what to do first: set the clock");
  assert.deepEqual(await ask(true, "LOCAL_NOT_EMPTY"), [true, "LOCAL_NOT_EMPTY"]);
  assert.deepEqual(await ask(false, "CLOUD_UNREACHABLE"), [false, "CLOUD_UNREACHABLE"]);
  assert.deepEqual(await ask(false, null), [false, null]);
});
