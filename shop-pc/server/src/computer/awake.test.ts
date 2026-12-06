// shop-pc/server/src/computer/awake.test.ts — a shop PC never falls asleep (awake.ts on Windows, the package's file on Linux). The
// real sleep of a real PC is tried by hand; here: what Windows is told, and that both installs carry it.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { keepAwake } from "./awake.ts";

const repo = new URL("../../../../", import.meta.url);
const read = (p: string) => readFileSync(new URL(p, repo), "utf8");

test("Windows: never sleep or hibernate, on the cable and on battery, lid closed too; put to work last", async () => {
  const sent: string[] = [];
  await keepAwake(async (cmd, args) => { sent.push([cmd, ...args].join(" ")); }, "win32");
  assert.deepEqual(sent, [
    "powercfg.exe /change standby-timeout-ac 0", "powercfg.exe /change standby-timeout-dc 0",
    "powercfg.exe /change hibernate-timeout-ac 0", "powercfg.exe /change hibernate-timeout-dc 0",
    "powercfg.exe /setacvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION 0", "powercfg.exe /setdcvalueindex SCHEME_CURRENT SUB_BUTTONS LIDACTION 0",
    "powercfg.exe /setactive SCHEME_CURRENT"]);
});

test("a PC that refuses one setting (no lid, no hibernation) still gets the others, and the program goes on", async () => {
  let asked = 0;
  const told: string[] = [];
  await keepAwake(async (_cmd, args) => { asked++; if (args.includes("LIDACTION")) throw new Error("not supported"); }, "win32", (m) => told.push(m));
  assert.equal(asked, 7);
  assert.equal(told.length, 2, "both lid settings are named in the log");
});

test("other systems: no Windows command is run", async () => {
  let asked = 0;
  for (const p of ["linux", "darwin"]) await keepAwake(async () => { asked++; }, p);
  assert.equal(asked, 0);
});

test("GUARD: an installed PC does it at every start, and the Linux package carries its own setting", () => {
  assert.match(read("shop-pc/server/src/main.ts"), /if \(installed\) \{ void keepAwake\(\);/);
  const conf = read("shop-pc/installer/deb/fasolya-sleep.conf");
  for (const x of ["AllowSuspend", "AllowHibernation", "AllowHybridSleep", "AllowSuspendThenHibernate"]) assert.match(conf, new RegExp(`^${x}=no$`, "m"));
  assert.match(conf, /^\[Sleep\]$/m);
  assert.match(read("shop-pc/installer/build.ts"), /"systemd", "sleep\.conf\.d", "fasolya\.conf"/, "systemd reads only files in this folder");
});
