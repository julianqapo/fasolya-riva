// shop-pc/installer/build.ts — builds the shop PC's install files and update packages (CLAUDE.md section 2, Installation
// and pairing; Releases and updates), on a developer's Mac or the release workflow's Linux machine:
//   - one update package per platform: fasolya-shop-pc-<version>-<platform>.tar.gz, the version folder the launcher runs
//     (the program, its packages for that system, the staff app's files, the migrations, the first-run setup);
//   - Setup.exe for Windows (makensis, fasolya.nsi): the version folder, Node.js, PostgreSQL 17, WinSW and the launcher;
//   - a .deb for Linux, x64 and arm64 (dpkg-deb): the same, with the system's PostgreSQL as a dependency (apt keeps it
//     updated) and a systemd service;
//   - files.json: each file's name, size and SHA-256, which the release workflow puts into releases.json and signs.
// The outside files are pinned to one version and checked against a known SHA-256 before use (Node.js: nodejs.org's own
// list; PostgreSQL and WinSW: the values below, taken from their first download).
// Usage: FASOLYA_CLOUD_URL=… FASOLYA_CLOUD_KEY=… node shop-pc/installer/build.ts <version> [outDir]
// Needs: the staff app built (npm run build:staff), the release key's public half (shop-pc/installer/release-key.pub,
// release-key.ts), makensis and dpkg-deb.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const NODE = "24.23.0";
const POSTGRES = "17.12-2";   // PostgreSQL for Windows (EnterpriseDB's server files); Linux uses the system's own
const WINSW = "2.12.0";       // the Windows service helper (github.com/winsw/winsw, MIT)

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
  // the program's packages, for the target system (its own canvas build), at the folder's top so every file finds them
  const server = JSON.parse(readFileSync(join(repo, "shop-pc/server/package.json"), "utf8")) as { dependencies: Record<string, string> };
  writeFileSync(join(to, "package.json"), JSON.stringify({ name: "fasolya-shop-pc", version, private: true, type: "module", dependencies: server.dependencies }, null, 2));
  const [os, cpu] = platform.split("-");
  // --no-bin-links: no shortcut links in node_modules/.bin (the program needs none, and the shop PC unpacks files and
  // folders only: releases.ts)
  sh("npm", ["install", "--omit=dev", "--no-package-lock", "--no-audit", "--no-fund", "--no-bin-links", `--os=${os}`, `--cpu=${cpu}`,
    ...(os === "linux" ? ["--libc=glibc"] : [])], to);
  writeFileSync(join(to, "version.txt"), version + "\n");
}

/** fasolya-shop-pc-<version>-<platform>.tar.gz: the update package (pax: paths over 100 characters). */
function updatePackage(folder: string, out: string) {
  sh("tar", ["--format=pax", "-czf", out, "-C", folder, "."]);
}

/** The install folder's own files: the launcher, the release key, the cloud's address and publishable key. */
function installFiles(to: string, cloudUrl: string, cloudKey: string) {
  mkdirSync(to, { recursive: true });
  cpSync(join(repo, "shop-pc/installer/run.mjs"), join(to, "run.mjs"));
  cpSync(releaseKey(), join(to, "release-key.pub"));
  writeFileSync(join(to, "install.env"), `# from the build: the cloud this shop PC belongs to (public values every app holds)\nFASOLYA_CLOUD_URL=${cloudUrl}\nFASOLYA_CLOUD_KEY=${cloudKey}\n`);
}

/** Setup.exe: makensis with fasolya.nsi over a staging folder. */
function windowsSetup(version: string, folder: string, work: string, out: string, cloudUrl: string, cloudKey: string) {
  const stage = join(work, "win");
  rmSync(stage, { recursive: true, force: true });
  installFiles(stage, cloudUrl, cloudKey);
  const n = join(work, "node-win");
  unpack(node("win32-x64"), n);
  mkdirSync(join(stage, "node"), { recursive: true });
  cpSync(join(n, `node-v${NODE}-win-x64`, "node.exe"), join(stage, "node", "node.exe"));
  const p = join(work, "pg-win");
  unpack(download(`https://get.enterprisedb.com/postgresql/postgresql-${POSTGRES}-windows-x64-binaries.zip`,
    `postgresql-${POSTGRES}-windows-x64-binaries.zip`, null), p);
  // the server only: no pgAdmin, StackBuilder, documentation or debug symbols (about 300 MB less)
  cpSync(join(p, "pgsql"), join(stage, "pgsql"), { recursive: true,
    filter: (src) => !/[\\/]pgsql[\\/](pgAdmin 4|StackBuilder|doc|symbols)([\\/]|$)/.test(src) });
  cpSync(download(`https://github.com/winsw/winsw/releases/download/v${WINSW}/WinSW-x64.exe`, `WinSW-${WINSW}-x64.exe`, null),
    join(stage, "FasolyaService.exe"));
  cpSync(folder, join(stage, "version"), { recursive: true });
  // makensis reads the script (Arabic words in it) as UTF-8 only under a UTF-8 locale
  execFileSync("makensis", ["-INPUTCHARSET", "UTF8", "-V2", `-DVERSION=${version}`, `-DSTAGE=${stage}`, `-DOUT=${out}`, join(repo, "shop-pc/installer/fasolya.nsi")],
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
  cpSync(join(deb, "fasolya.service"), join(root, "lib", "systemd", "system", "fasolya.service"));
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
  const record = (into: typeof files, key: string, file: string) => { into[key] = { name: relative(outDir, file), size: statSync(file).size, sha256: sha(file) }; };
  for (const platform of platforms) {
    const folder = join(work, `version-${platform}`);
    versionFolder(platform, version, folder);
    const pkg = join(outDir, `fasolya-shop-pc-${version}-${platform}.tar.gz`);
    updatePackage(folder, pkg);
    record(files, platform, pkg);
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
  writeFileSync(join(outDir, "files.json"), JSON.stringify({ version, date: new Date().toISOString().slice(0, 10), files, installers }, null, 2));
  rmSync(work, { recursive: true, force: true });
  console.log(`built ${version} in ${outDir}: ${readdirSync(outDir).join(", ")}`);
}

if (process.argv[1]?.endsWith("build.ts")) {
  const [version, out, list] = process.argv.slice(2);
  build(version, out ?? join(repo, "dist", "shop-pc"), list ? list.split(",") as Platform[] : undefined);
}
