// shop-pc/installer/build.ts — builds the shop PC's install files and update packages (CLAUDE.md section 2, Installation
// and pairing; Releases and updates), on a developer's Mac or the release workflow's Linux machine:
//   - one update package per platform: fasolya-shop-pc-<version>-<platform>.tar.gz, the version folder the launcher runs
//     (the program, its packages for that system, the staff app's files, the migrations, the first-run setup);
//   - Setup.exe for Windows (makensis, fasolya.nsi): the version folder, Node.js, PostgreSQL 17 and Microsoft's Visual C++ files
//     it needs, WinSW and the launcher;
//   - a .deb for Linux, x64 and arm64 (dpkg-deb): the same, with the system's PostgreSQL as a dependency (apt keeps it
//     updated) and a systemd service;
//   - the runtime pieces, each its own file, fetched by a shop PC only when it does not have that one yet (releases.ts):
//     fasolya-node-<node version>-<platform>.tar.gz (the Node.js that runs the program) and, for Windows,
//     fasolya-postgres-<PostgreSQL version>-win32-x64.tar.gz (PostgreSQL's program files; Linux takes the system's);
//     each version folder names its own in runtime.json;
//   - files.json: each file's name, size and SHA-256, which the release workflow puts into releases.json and signs.
// Every file a shop PC downloads stays under the bucket's 50 MB limit, or the build stops.
// The outside files are pinned to one version and checked against a known SHA-256 before use (Node.js: nodejs.org's own
// list; PostgreSQL and WinSW: pins.json, taken from their first download; the Visual C++ files: the SHA-256 in Microsoft's
// own address; the program's npm packages: the repo's package-lock.json, installPackages below).
// Usage: FASOLYA_CLOUD_URL=… FASOLYA_CLOUD_KEY=… node shop-pc/installer/build.ts <version> [outDir]
// Needs: the staff app built (npm run build:staff), the release key's public half (shop-pc/installer/release-key.pub,
// release-key.ts), makensis and dpkg-deb.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { chmodSync, cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join, relative, resolve } from "node:path";
import { gzipSync } from "node:zlib";
import { fileURLToPath } from "node:url";

const NODE = "24.23.0";
const POSTGRES = "17.12-2";   // PostgreSQL for Windows (EnterpriseDB's server files); Linux uses the system's own
const WINSW = "2.12.0";       // the Windows service helper (github.com/winsw/winsw, MIT)
/** Microsoft's own installer of the Visual C++ files (VCRUNTIME140.dll, MSVCP140.dll) PostgreSQL cannot start without; the address
 *  (aka.ms/vs/17/release/vc_redist.x64.exe leads to the newest) carries the file's SHA-256. Why: a clean Windows does not have them.
 *  Example: Riva ran Setup on a new mini-PC; the database could not be made, and Setup failed every time she ran it. */
export const VC_REDIST = { version: "14.44.35211", sha256: "cc0ff0eb1dc3f5188ae6300faef32bf5beeba4bdd6e8e445a9184072096b713b",
  folder: "https://download.visualstudio.microsoft.com/download/pr/e9604e21-4b79-4096-a4b3-1b63d4b55b4d" };

export type Platform = "win32-x64" | "linux-x64" | "linux-arm64";
const repo = fileURLToPath(new URL("../../", import.meta.url));
const cache = join(repo, "shop-pc", "installer", ".cache");
const sh = (cmd: string, args: string[], cwd?: string) => execFileSync(cmd, args, { cwd, stdio: ["ignore", "inherit", "inherit"] });
const sha = (file: string) => createHash("sha256").update(readFileSync(file)).digest("hex");

/** A download kept in the cache, checked against its SHA-256 (or, for a pinned file met the first time, the hash written
 *  to pins.json beside the cache, which later builds then hold it to). */
function download(url: string, name: string, expect: string | null): string {
  mkdirSync(cache, { recursive: true });
  const file = join(cache, name);
  if (!existsSync(file)) {
    console.log(`downloading ${url}`);
    sh("curl", ["-fsSL", "--retry", "3", "-o", `${file}.part`, url]);
    sh("mv", [`${file}.part`, file]);
  }
  const got = sha(file);
  const pinsFile = join(repo, "shop-pc", "installer", "pins.json");
  const pins = existsSync(pinsFile) ? JSON.parse(readFileSync(pinsFile, "utf8")) as Record<string, string> : {};
  const want = expect ?? pins[name];
  if (want && want !== got) { rmSync(file); throw new Error(`${name} is not the file it should be (SHA-256 ${got})`); }
  if (!want) { pins[name] = got; writeFileSync(pinsFile, JSON.stringify(pins, null, 2) + "\n"); console.log(`pinned ${name}: ${got}`); }
  return file;
}

/** Node.js for a platform, checked against nodejs.org's SHASUMS256.txt for that release. */
function node(platform: Platform): string {
  const name = platform === "win32-x64" ? `node-v${NODE}-win-x64.zip` : `node-v${NODE}-${platform}.tar.xz`;
  const sums = download(`https://nodejs.org/dist/v${NODE}/SHASUMS256.txt`, `node-v${NODE}-SHASUMS256.txt`, null);
  const line = readFileSync(sums, "utf8").split("\n").find((l) => l.endsWith(`  ${name}`));
  if (!line) throw new Error(`${name} is not in nodejs.org's list`);
  return download(`https://nodejs.org/dist/v${NODE}/${name}`, name, line.split(" ")[0]);
}

/** Unpacks a .zip or .tar.xz into `to` (unzip when there is one: GNU tar cannot read a .zip). */
function unpack(file: string, to: string) {
  mkdirSync(to, { recursive: true });
  if (file.endsWith(".zip")) {
    try { sh("unzip", ["-q", "-o", file, "-d", to]); } catch { sh("tar", ["-xf", file, "-C", to]); }
  } else sh("tar", ["-xf", file, "-C", to]);
}

type LockEntry = { version?: string; integrity?: string; link?: boolean; dev?: boolean; dependencies?: Record<string, string>;
  optionalDependencies?: Record<string, string>; peerDependencies?: Record<string, string>; peerDependenciesMeta?: Record<string, { optional?: boolean }> };
type Lock = { lockfileVersion: number; packages: Record<string, LockEntry> };
const repoLock = () => JSON.parse(readFileSync(join(repo, "package-lock.json"), "utf8")) as Lock;

/** The lock's entries the program needs, and nothing else: from its own dependencies, every package they need in turn
 *  (dependencies, optional ones and the peers they require), each found the way Node.js finds it (its own node_modules
 *  first, then each folder above). Why: the repo's list also holds the apps' packages (Next.js, React), and npm ci of
 *  some versions (10) installs every entry it is given, reachable or not, so the shop PC carried the whole web app's
 *  packages. Example: npm 10 put next, react and framer-motion in the shop PC's version folder; npm 11 left them out. */
export function neededPackages(dependencies: Record<string, string>, packages: Lock["packages"]): Lock["packages"] {
  const found = (from: string, name: string) => {
    for (let dir = from; ; dir = dir.slice(0, Math.max(0, dir.lastIndexOf("/node_modules/")))) {
      const key = `${dir ? `${dir}/` : ""}node_modules/${name}`;
      if (packages[key] && !packages[key].link) return key;
      if (!dir) return null;
    }
  };
  const out: Lock["packages"] = {}, todo: [string, string, boolean][] = Object.keys(dependencies).map((n) => ["", n, false]);
  while (todo.length) {
    const [from, name, optional] = todo.pop()!;
    const key = found(from, name);
    if (!key) { if (optional) continue; throw new Error(`${name} is not in package-lock.json: run npm install`); }
    if (out[key]) continue;
    out[key] = packages[key];
    const p = packages[key];
    for (const n of Object.keys(p.dependencies ?? {})) todo.push([key, n, false]);
    for (const n of Object.keys(p.optionalDependencies ?? {})) todo.push([key, n, true]);
    // a peer is installed when required; an optional peer only when the program asks for it itself (then it is reached above)
    for (const n of Object.keys(p.peerDependencies ?? {})) if (!p.peerDependenciesMeta?.[n]?.optional) todo.push([key, n, false]);
  }
  return out;
}

/** The program's packages for the target system, at the folder's top so every file finds them: exactly the versions of the repo's
 *  package-lock.json, the ones the tests ran on, each held to its fingerprint there. Why: npm was free to take the newest one of
 *  that day. Example: 1.9 is tested on Monday; on Tuesday the package that draws the tickets publishes a mistake; the release
 *  built on Wednesday took it, signed as ours, and every shop printed empty tickets. */
export function installPackages(platform: Platform, version: string, to: string, lock = repoLock()) {
  const { dependencies } = JSON.parse(readFileSync(join(repo, "shop-pc/server/package.json"), "utf8")) as { dependencies: Record<string, string> };
  const own = { name: "fasolya-shop-pc", version, dependencies };
  writeFileSync(join(to, "package.json"), JSON.stringify({ ...own, private: true, type: "module" }, null, 2));
  // the repo's list, with this folder in the repo's place, cut to what the program needs (neededPackages: never left to npm,
  // whose versions differ there); npm stops when the list does not fit
  writeFileSync(join(to, "package-lock.json"), JSON.stringify({ name: own.name, version, lockfileVersion: lock.lockfileVersion,
    packages: { "": own, ...neededPackages(dependencies, lock.packages) } }));
  const [os, cpu] = platform.split("-");
  // --no-bin-links: no shortcut links in node_modules/.bin (the program needs none, and the shop PC unpacks files and
  // folders only: releases.ts)
  sh("npm", ["ci", "--omit=dev", "--no-audit", "--no-fund", "--no-bin-links", `--os=${os}`, `--cpu=${cpu}`, ...(os === "linux" ? ["--libc=glibc"] : [])], to);
  rmSync(join(to, "package-lock.json"));
  const installed = (JSON.parse(readFileSync(join(to, "node_modules", ".package-lock.json"), "utf8")) as Lock).packages;
  const other = Object.keys(installed).filter((k) => !lock.packages[k]?.integrity || installed[k].version !== lock.packages[k].version || installed[k].integrity !== lock.packages[k].integrity);
  if (other.length) throw new Error(`not the packages of package-lock.json: ${other.join(", ")}`);
}

/** The version folder for one platform: what the launcher runs, the same inside the installers and the update package. */
function versionFolder(platform: Platform, version: string, to: string) {
  rmSync(to, { recursive: true, force: true });
  const copy = (from: string, filter?: (f: string) => boolean) =>
    cpSync(join(repo, from), join(to, from), { recursive: true, filter: (src) => !filter || statSync(src).isDirectory() || filter(src) });
  copy("shop-pc/server/src", (f) => !f.endsWith(".test.ts"));
  copy("shop-pc/server/package.json");
  copy("shop-pc/installer/first-run.ts");
  copy("shop-pc/installer/run.mjs");
  copy("cloud/functions/staff-login/login.ts");
  copy("sql/migrations");
  if (!existsSync(join(repo, "apps/staff/out/index.html"))) throw new Error("build the staff app first: npm run build:staff");
  copy("apps/staff/out");
  installPackages(platform, version, to);
  writeFileSync(join(to, "version.txt"), version + "\n");
  // the runtime this version runs on: the launcher starts it with that Node.js (run.mjs), and on Windows the program
  // switches PostgreSQL to that one before its migrations (postgres-windows.ts)
  writeFileSync(join(to, "runtime.json"), JSON.stringify(platform === "win32-x64" ? { node: NODE, postgres: POSTGRES } : { node: NODE }) + "\n");
}

/** The bucket refuses a file over 50 MB (Supabase Storage), so the build stops before the release does. */
const LIMIT = 50 * 1024 * 1024;

/** A folder as a .tar.gz (pax: paths over 100 characters; gzip at its best, which keeps Node.js under the limit). */
function tarGz(folder: string, out: string) {
  sh("tar", ["--format=pax", "-cf", `${out}.tar`, "-C", folder, "."]);
  writeFileSync(out, gzipSync(readFileSync(`${out}.tar`), { level: 9 }));
  rmSync(`${out}.tar`);
  if (statSync(out).size >= LIMIT) throw new Error(`${out} is over the bucket's 50 MB limit (${statSync(out).size} bytes)`);
}

/** PostgreSQL for Windows, the server only: no pgAdmin, StackBuilder (and its window libraries), documentation, debug
 *  symbols, headers or build files (about 900 MB less, so it fits the bucket), with its version written inside, so the
 *  program knows which one a folder holds (postgres-windows.ts). The same folder goes into Setup.exe and the runtime piece. */
function postgresWindows(work: string): string {
  const p = join(work, "pg-win");
  if (existsSync(join(p, "server", "postgres-version.txt"))) return join(p, "server");
  unpack(download(`https://get.enterprisedb.com/postgresql/postgresql-${POSTGRES}-windows-x64-binaries.zip`,
    `postgresql-${POSTGRES}-windows-x64-binaries.zip`, null), p);
  const skip = /[\\/]pgsql[\\/](pgAdmin 4|StackBuilder|doc|symbols|include|lib[\\/](pgxs|pkgconfig|[^\\/]+\.(lib|a))|bin[\\/](stackbuilder\.exe|ecpg\.exe|test_cloexec\.exe|wx[^\\/]*\.dll|[^\\/]+\.lib))([\\/]|$)/i;
  cpSync(join(p, "pgsql"), join(p, "server"), { recursive: true, filter: (src) => !skip.test(src) });
  writeFileSync(join(p, "server", "postgres-version.txt"), POSTGRES + "\n");
  return join(p, "server");
}

/** The runtime pieces of one platform, each a .tar.gz of its own, recorded with their versions for the release list. */
function runtimePieces(platform: Platform, work: string, outDir: string, about: (file: string) => { name: string; size: number; sha256: string }) {
  const out: Record<string, { version: string; name: string; size: number; sha256: string }> = {};
  const n = join(work, `node-${platform}`);
  unpack(node(platform), n);
  const nodeDir = join(work, `runtime-node-${platform}`);
  rmSync(nodeDir, { recursive: true, force: true });
  mkdirSync(nodeDir, { recursive: true });
  if (platform === "win32-x64") cpSync(join(n, `node-v${NODE}-win-x64`, "node.exe"), join(nodeDir, "node.exe"));
  else cpSync(join(n, `node-v${NODE}-${platform}`, "bin", "node"), join(nodeDir, "node"));
  const nodeFile = join(outDir, `fasolya-node-${NODE}-${platform}.tar.gz`);
  tarGz(nodeDir, nodeFile);
  out.node = { version: NODE, ...about(nodeFile) };
  if (platform === "win32-x64") {
    const pgFile = join(outDir, `fasolya-postgres-${POSTGRES}-win32-x64.tar.gz`);
    tarGz(postgresWindows(work), pgFile);
    out.postgres = { version: POSTGRES, ...about(pgFile) };
  }
  return out;
}

/** The install folder's own files: the launcher, the release key, the cloud's address and publishable key. */
function installFiles(to: string, cloudUrl: string, cloudKey: string) {
  mkdirSync(to, { recursive: true });
  cpSync(join(repo, "shop-pc/installer/run.mjs"), join(to, "run.mjs"));
  cpSync(releaseKey(), join(to, "release-key.pub"));
  writeFileSync(join(to, "install.env"), `# from the build: the cloud this shop PC belongs to (public values every app holds)\nFASOLYA_CLOUD_URL=${cloudUrl}\nFASOLYA_CLOUD_KEY=${cloudKey}\n`);
}

/** makensis's arguments. The staging folder and Setup.exe as full paths: makensis reads a relative path from the script's
 *  own folder (shop-pc/installer/), not from where it was started. Why: the release passes dist/shop-pc, and the first
 *  release found no file to pack ("vc_redist.x64.exe -> no files found"). */
export const makensisArgs = (version: string, stage: string, out: string) =>
  ["-INPUTCHARSET", "UTF8", "-V2", `-DVERSION=${version}`, `-DSTAGE=${resolve(stage)}`, `-DOUT=${resolve(out)}`, join(repo, "shop-pc/installer/fasolya.nsi")];

/** Setup.exe: makensis with fasolya.nsi over a staging folder. */
function windowsSetup(version: string, folder: string, work: string, out: string, cloudUrl: string, cloudKey: string) {
  const stage = join(work, "win");
  rmSync(stage, { recursive: true, force: true });
  installFiles(stage, cloudUrl, cloudKey);
  const n = join(work, "node-win");
  unpack(node("win32-x64"), n);
  mkdirSync(join(stage, "node"), { recursive: true });
  cpSync(join(n, `node-v${NODE}-win-x64`, "node.exe"), join(stage, "node", "node.exe"));
  cpSync(postgresWindows(work), join(stage, "pgsql"), { recursive: true });
  cpSync(download(`https://github.com/winsw/winsw/releases/download/v${WINSW}/WinSW-x64.exe`, `WinSW-${WINSW}-x64.exe`, null),
    join(stage, "FasolyaService.exe"));
  cpSync(download(`${VC_REDIST.folder}/${VC_REDIST.sha256.toUpperCase()}/VC_redist.x64.exe`, `vc_redist-${VC_REDIST.version}-x64.exe`, VC_REDIST.sha256),
    join(stage, "vc_redist.x64.exe"));
  cpSync(folder, join(stage, "version"), { recursive: true });
  // makensis reads the script (Arabic words in it) as UTF-8 only under a UTF-8 locale
  execFileSync("makensis", makensisArgs(version, stage, out),
    { stdio: ["ignore", "inherit", "inherit"], env: { ...process.env, LANG: "C.UTF-8", LC_ALL: "C.UTF-8" } });
}

/** The .deb for one Linux platform (dpkg-deb), with the files of shop-pc/installer/deb/. */
function linuxDeb(platform: Platform, version: string, folder: string, work: string, out: string, cloudUrl: string, cloudKey: string) {
  const arch = platform === "linux-x64" ? "amd64" : "arm64";
  const root = join(work, `deb-${arch}`);
  rmSync(root, { recursive: true, force: true });
  const lib = join(root, "usr", "lib", "fasolya");
  installFiles(lib, cloudUrl, cloudKey);
  const n = join(work, `node-${platform}`);
  unpack(node(platform), n);
  mkdirSync(join(lib, "node", "bin"), { recursive: true });
  cpSync(join(n, `node-v${NODE}-${platform}`, "bin", "node"), join(lib, "node", "bin", "node"));
  cpSync(folder, join(lib, "version"), { recursive: true });
  const deb = join(repo, "shop-pc/installer/deb");
  mkdirSync(join(root, "DEBIAN"), { recursive: true });
  mkdirSync(join(root, "lib", "systemd", "system"), { recursive: true });
  for (const unit of ["fasolya.service", "fasolya-postgres-fixes.service", "fasolya-postgres-fixes.path"]) cpSync(join(deb, unit), join(root, "lib", "systemd", "system", unit));
  // PostgreSQL's fixes after an update (postgres-fixes.sh), and apt's automatic updates kept away from it (51fasolya-postgres: a
  // plain file, not a conffile, so removing the package gives PostgreSQL back to apt)
  cpSync(join(deb, "postgres-fixes.sh"), join(lib, "postgres-fixes.sh"));
  chmodSync(join(lib, "postgres-fixes.sh"), 0o755);
  mkdirSync(join(root, "etc", "apt", "apt.conf.d"), { recursive: true });
  cpSync(join(deb, "51fasolya-postgres"), join(root, "etc", "apt", "apt.conf.d", "51fasolya-postgres"));
  // the PC never sleeps (fasolya-sleep.conf)
  mkdirSync(join(root, "lib", "systemd", "sleep.conf.d"), { recursive: true });
  cpSync(join(deb, "fasolya-sleep.conf"), join(root, "lib", "systemd", "sleep.conf.d", "fasolya.conf"));
  // PostgreSQL is started again when it stops (fasolya-postgres-restart.conf)
  mkdirSync(join(root, "lib", "systemd", "system", "postgresql@.service.d"), { recursive: true });
  cpSync(join(deb, "fasolya-postgres-restart.conf"), join(root, "lib", "systemd", "system", "postgresql@.service.d", "fasolya.conf"));
  const size = Math.ceil(Number(execFileSync("du", ["-sk", lib]).toString().split(/\s/)[0]));
  writeFileSync(join(root, "DEBIAN", "control"), readFileSync(join(deb, "control"), "utf8")
    .replace("@VERSION@", version).replace("@ARCH@", arch).replace("@SIZE@", String(size)));
  for (const s of ["preinst", "postinst", "prerm", "postrm"]) {
    writeFileSync(join(root, "DEBIAN", s), readFileSync(join(deb, s), "utf8").replaceAll("@VERSION@", version), { mode: 0o755 });
  }
  sh("dpkg-deb", ["--root-owner-group", "-Zgzip", "--build", root, out]);
}

/** The release key's public half: the repo's own (release-key.ts made it), or a test key for a trial build. */
const releaseKey = () => process.env.FASOLYA_RELEASE_PUBLIC_KEY_FILE?.trim() || join(repo, "shop-pc/installer/release-key.pub");

export function build(version: string, outDir: string, platforms: Platform[] = ["win32-x64", "linux-x64", "linux-arm64"]) {
  if (!/^\d+\.\d+\.\d+$/.test(version)) throw new Error("the version is three numbers, e.g. 1.0.0");
  const cloudUrl = process.env.FASOLYA_CLOUD_URL?.trim(), cloudKey = process.env.FASOLYA_CLOUD_KEY?.trim();
  if (!cloudUrl || !cloudKey) throw new Error("set FASOLYA_CLOUD_URL and FASOLYA_CLOUD_KEY: the cloud the shop PCs belong to");
  if (!existsSync(releaseKey())) throw new Error("no release key: node shop-pc/installer/release-key.ts");
  mkdirSync(outDir, { recursive: true });
  const work = join(outDir, ".work");
  const files: Record<string, { name: string; size: number; sha256: string }> = {};
  const installers: Record<string, { name: string; size: number; sha256: string }> = {};
  const runtime: Record<string, Record<string, { version: string; name: string; size: number; sha256: string }>> = {};
  const about = (file: string) => ({ name: relative(outDir, file), size: statSync(file).size, sha256: sha(file) });
  const record = (into: typeof files, key: string, file: string) => { into[key] = about(file); };
  for (const platform of platforms) {
    const folder = join(work, `version-${platform}`);
    versionFolder(platform, version, folder);
    const pkg = join(outDir, `fasolya-shop-pc-${version}-${platform}.tar.gz`);
    tarGz(folder, pkg);
    record(files, platform, pkg);
    runtime[platform] = runtimePieces(platform, work, outDir, about);
    if (platform === "win32-x64") {
      const exe = join(outDir, `Fasolya-Setup-${version}.exe`);
      windowsSetup(version, folder, work, exe, cloudUrl, cloudKey);
      record(installers, platform, exe);
    } else {
      const deb = join(outDir, `fasolya-shop-pc_${version}_${platform === "linux-x64" ? "amd64" : "arm64"}.deb`);
      linuxDeb(platform, version, folder, work, deb, cloudUrl, cloudKey);
      record(installers, platform, deb);
    }
  }
  writeFileSync(join(outDir, "files.json"), JSON.stringify({ version, date: new Date().toISOString().slice(0, 10), files, runtime, installers }, null, 2));
  rmSync(work, { recursive: true, force: true });
  console.log(`built ${version} in ${outDir}: ${readdirSync(outDir).join(", ")}`);
}

if (process.argv[1]?.endsWith("build.ts")) {
  const [version, out, list] = process.argv.slice(2);
  build(version, out ?? join(repo, "dist", "shop-pc"), list ? list.split(",") as Platform[] : undefined);
}
