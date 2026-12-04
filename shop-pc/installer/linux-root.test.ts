// shop-pc/installer/linux-root.test.ts — on a Linux shop PC, root writes nothing in the program's folder and runs nothing from it
// (deb/postinst, deb/postgres-fixes.sh, first-run.ts: goOnAs): whoever breaks into the program must not get the computer. The
// package's own scripts run here in a folder of their own, the system's commands stood in for; `runuser` is the only way to
// the program's user, so what is still written while it does nothing was written as root. The change of user itself needs a
// real root: tried on Linux where sudo asks no password (the release workflow), skipped elsewhere.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";

/** One of the package's scripts with its folders inside `root`, the system's commands as stand-ins that only note their call. */
function pc() {
  const root = mkdtempSync(join(tmpdir(), "fasolya-deb-")), data = join(root, "data"), lib = join(root, "lib"), bin = join(root, "bin");
  for (const d of [data, bin, join(lib, "node", "bin"), join(lib, "version", "shop-pc", "server", "src")]) mkdirSync(d, { recursive: true });
  writeFileSync(join(lib, "version", "shop-pc", "server", "src", "main.ts"), "// ours");
  const command = (file: string, body = "") => { writeFileSync(file, `#!/bin/sh\necho "\${0##*/} $*" | head -1 >> "${root}/calls"\n${body}\n`); chmodSync(file, 0o755); };
  for (const c of ["getent", "adduser", "usermod", "install", "timedatectl", "systemctl", "chown", "apt-get", "dpkg-query"]) command(join(bin, c));
  command(join(lib, "node", "bin", "node"));
  return {
    root, data,
    /** `user`: runuser runs its command, or only notes it */
    run(script: string, user: boolean, args: string[] = []) {
      command(join(bin, "runuser"), user ? '[ "$1 $2 $3" = "-u fasolya --" ] || exit 9; shift 3; exec "$@"' : "");
      writeFileSync(join(root, "calls"), "");
      const text = readFileSync(join(import.meta.dirname, "deb", script), "utf8")
        .replaceAll("/var/lib/fasolya", data).replaceAll("/usr/lib/fasolya", lib).replaceAll("@VERSION@", "1.2.0");
      const r = spawnSync("sh", ["-c", text, script, ...args], { encoding: "utf8", env: { PATH: `${bin}:/usr/bin:/bin` } });
      assert.equal(r.status, 0, r.stderr);
      return readFileSync(join(root, "calls"), "utf8").trim().split("\n");
    },
  };
}

test("PostgreSQL's fixes: the answer is written as the program's user, so a link to a system file gets nothing from root", () => {
  const p = pc();
  try {
    const shadow = join(p.root, "shadow"), answer = join(p.data, "postgres-fixes-result.json");
    writeFileSync(shadow, "root:secret");
    writeFileSync(join(p.data, "postgres-fixes-request"), "");
    symlinkSync(shadow, answer);
    const calls = p.run("postgres-fixes.sh", false);
    assert.equal(readFileSync(shadow, "utf8"), "root:secret", "root wrote nothing through it");
    assert.ok(!calls.some((c) => c.startsWith("chown")), "and gave nothing away");
    assert.ok(!existsSync(join(p.data, "postgres-fixes-request")), "the request is taken");
    rmSync(answer);
    p.run("postgres-fixes.sh", true);
    const said = JSON.parse(readFileSync(answer, "utf8")) as { at: number; ok: boolean };
    assert.ok(said.ok === true && Math.abs(Date.now() - said.at) < 60_000, "the program reads it as before");
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("installing: the version's folder is made as the program's user; the setup runs from the package's own folder, also the second time", () => {
  const p = pc();
  try {
    p.run("postinst", false, ["configure"]);
    assert.deepEqual(readdirSync(p.data), [], "root itself wrote nothing there");
    const main = join(p.data, "versions", "1.2.0", "shop-pc", "server", "src", "main.ts"), setup = join(p.data, "versions", "1.2.0", "shop-pc", "installer", "first-run.ts");
    for (const time of ["first", "again, after someone who got into the program put their own setup there"]) {
      const calls = p.run("postinst", true, ["configure"]);
      assert.equal(readFileSync(main, "utf8"), "// ours", time);
      assert.deepEqual(readdirSync(join(p.data, "versions")), ["1.2.0"], "nothing half-made is left");
      assert.deepEqual(calls.filter((c) => c.startsWith("node ")), [`node ${join(p.root, "lib", "version", "shop-pc", "installer", "first-run.ts")} linux ${join(p.root, "lib")} ${p.data} 1.2.0`], time);
      assert.deepEqual(calls.filter((c) => c.startsWith("install ") || c.startsWith("chown ")), [`install -d -o fasolya -g fasolya -m 0700 ${p.data}`], "root gives away only the folder itself");
      mkdirSync(join(setup, ".."), { recursive: true });
      writeFileSync(setup, "// theirs");
    }
  } finally { rmSync(p.root, { recursive: true, force: true }); }
});

test("GUARD: the setup goes on as the program's user before it touches the data folder; only PostgreSQL's login is made as root", () => {
  const first = readFileSync(join(import.meta.dirname, "first-run.ts"), "utf8"), body = first.slice(first.indexOf("export async function firstRun("));
  assert.ok(body.indexOf('goOnAs("fasolya")') > 0 && body.indexOf('goOnAs("fasolya")') < body.indexOf("mkdirSync("));
  assert.deepEqual(body.match(/asRoot!?\(.*/g), ["asRoot!(() => linuxPostgres(admin, run));"]);
});

const sudo = process.platform === "linux" && spawnSync("sudo", ["-n", "true"]).status === 0;
test("a real root that goes on as another user: a link to root's file is refused, its own folder works, one step is root again", { skip: sudo ? false : "needs Linux and sudo without a password" }, () => {
  const root = mkdtempSync(join(tmpdir(), "fasolya-root-"));
  try {
    chmodSync(root, 0o755);
    const code = `import { goOnAs } from ${JSON.stringify(join(import.meta.dirname, "first-run.ts"))};
      import fs from "node:fs"; import { execFileSync } from "node:child_process";
      fs.writeFileSync("secret", "root's", { mode: 0o600 }); fs.mkdirSync("data"); execFileSync("chown", ["daemon:daemon", "data"]); fs.symlinkSync("../secret", "data/link");
      const asRoot = goOnAs("daemon"), tried = (f) => { try { fs.writeFileSync(f, "theirs"); return "written"; } catch (e) { return e.code; } };
      console.log(JSON.stringify([tried("data/link"), tried("data/own"), fs.statSync("data/own").uid === process.geteuid(), asRoot(() => execFileSync("id", ["-u"]).toString().trim()), tried("data/link"),
        asRoot(() => fs.readFileSync("secret", "utf8"))]));`;
    const out = execFileSync("sudo", ["-n", process.execPath, "--input-type=module", "-e", code], { cwd: root, encoding: "utf8" });
    assert.deepEqual(JSON.parse(out), ["EACCES", "written", true, "0", "EACCES", "root's"]);
  } finally { execFileSync("sudo", ["-n", "rm", "-rf", root]); }
});
