// shop-pc/server/src/computer/awake.ts — a Windows shop PC never falls asleep (owner, 2026-12-02; CLAUDE.md section 2, Installation and
// pairing): each time the program starts, it sets the PC's power settings to never sleep, on the cable and on battery, with
// the lid open or closed. The screen may still turn off, and a person may still shut the PC down.
// Why: nobody touches the shop PC for hours, since everyone works on tablets; Windows takes that for an unused PC and puts it
// to sleep, and a sleeping PC answers no tablet and prints nothing.
// Example: Riva puts her laptop under the counter at 17:00 and closes the lid; every tablet showed "server offline".
// Why at each start and not once by the installer: a power tool or a person may change it back. The service runs as SYSTEM,
// which may set it. Linux: the package's own file (shop-pc/installer/deb/fasolya-sleep.conf).
import { execFile } from "node:child_process";

/** Runs one command; rejects when it fails. */
export type RunAsync = (cmd: string, args: string[]) => Promise<unknown>;
export const runCommand: RunAsync = (cmd, args) => new Promise((resolve, reject) => {
  execFile(cmd, args, { timeout: 30_000, windowsHide: true }, (e) => (e ? reject(e) : resolve(null)));
});

/** powercfg's commands, in order: 0 minutes means never; LIDACTION 0 means "do nothing"; the last one puts them to work. */
export const NEVER_SLEEP: string[][] = [
  ...["standby-timeout-ac", "standby-timeout-dc", "hibernate-timeout-ac", "hibernate-timeout-dc"].map((x) => ["/change", x, "0"]),
  ...["/setacvalueindex", "/setdcvalueindex"].map((x) => [x, "SCHEME_CURRENT", "SUB_BUTTONS", "LIDACTION", "0"]),
  ["/setactive", "SCHEME_CURRENT"],
];

/** Each on its own: a PC without a battery, a lid or hibernation may refuse that one, and the others still count. */
export async function keepAwake(run: RunAsync = runCommand, platform: string = process.platform, log = (m: string) => console.log(`power: ${m}`)) {
  if (platform !== "win32") return;
  for (const args of NEVER_SLEEP) {
    try { await run("powercfg.exe", args); } catch (e) { log(`${args.join(" ")} was refused: ${(e as Error).message.trim()}`); }
  }
}
