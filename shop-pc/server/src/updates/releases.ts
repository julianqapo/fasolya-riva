// shop-pc/server/src/updates/releases.ts — what a shop PC trusts about a new version (CLAUDE.md section 2, Releases and updates):
//   - releases.json, the list of every version the release workflow published, with each package's file, size and SHA-256,
//     and which versions were withdrawn; it comes with releases.json.sig, the workflow's Ed25519 signature of its exact
//     bytes. The PC holds the matching public key from its install (release-key.pub, outside every version folder, so no
//     update can replace it) and refuses a list whose signature does not match. Each package's checksum is inside the
//     signed list, so a checked package is a signed package: whoever changes a package must change the list, and cannot
//     sign it. Why: the PC runs the package with full power over the shop's database (example: a leaked Storage key
//     uploads a fake "1.9"; without the signature every shop would install it).
//   - which version to run: the newest one not withdrawn and newer than this one; never an older one, unless this one was
//     withdrawn (then the newest not withdrawn below it: going back). Why: an old version with a known bug must not be
//     pushed onto a shop.
//   - unpacking a package: a .tar.gz (pax or ustar), only files and folders, never a path that leaves the target folder.
//   - the runtime: the Node.js that runs the program (every system) and PostgreSQL's program files (Windows; Linux takes the
//     system's own), each a file of its own in the list, named by its version and fetched only when a version needs one
//     the PC does not have yet. Each version folder says in runtime.json which ones it runs on. Why apart from the
//     version: they are 35-45 MB each, and the same for many releases; inside every package they would also pass the
//     bucket's 50 MB limit. Why at all: a security fix to either reaches the shops with a normal release, installed
//     with it, instead of waiting for someone to run Setup again (shop-pc/installer/README.md).
import { createHash, createPublicKey, verify } from "node:crypto";
import { readFileSync } from "node:fs";
import { chmod, mkdir, rename, writeFile } from "node:fs/promises";
import { dirname, join, resolve, sep } from "node:path";
import { promisify } from "node:util";
import { gunzip } from "node:zlib";

/** The platforms a package is built for (Node's own names). */
export type Platform = "win32-x64" | "linux-x64" | "linux-arm64";
export type ReleaseFile = { name: string; size: number; sha256: string };
/** A runtime piece: its own version ("24.23.0", "17.12-2") and its file. */
export type RuntimeFile = ReleaseFile & { version: string };
export type RuntimeKind = "node" | "postgres";
export type Runtime = Partial<Record<RuntimeKind, RuntimeFile>>;
export type Release = { version: string; date: string; withdrawn?: boolean; files: Partial<Record<Platform, ReleaseFile>>;
  /** per platform, the runtime this version runs on (older lists have none) */
  runtime?: Partial<Record<Platform, Runtime>>;
  /** per platform, the installer a shop downloads to set up a new PC (Setup.exe, the .deb), in the same bucket; the shop
   *  PCs never read it (older lists have none) */
  installers?: Partial<Record<Platform, ReleaseFile>> };
export type ReleaseList = { releases: Release[] };

const VERSION = /^(\d{1,4})\.(\d{1,4})\.(\d{1,4})$/;

/** Compares two versions "1.10.2" and "1.9.0" by their numbers; refuses anything else. */
export function compareVersions(a: string, b: string): number {
  const x = VERSION.exec(a), y = VERSION.exec(b);
  if (!x || !y) throw new Error(`not a version: ${!x ? a : b}`);
  for (let i = 1; i <= 3; i++) { const d = Number(x[i]) - Number(y[i]); if (d) return d; }
  return 0;
}

/** The list, only if the signature over its exact bytes is the release key's; then read strictly. */
export function readSignedList(bytes: Buffer, signature: Buffer, publicKeyPem: string): ReleaseList {
  let ok = false;
  try { ok = verify(null, bytes, createPublicKey(publicKeyPem), signature); } catch { ok = false; }
  if (!ok) throw new Error("releases.json is not signed by Fasolya's release key");
  const list = JSON.parse(bytes.toString("utf8")) as ReleaseList;
  if (!list || !Array.isArray(list.releases)) throw new Error("releases.json has no releases");
  for (const r of list.releases) {
    compareVersions(r.version, r.version);   // throws on a version that is not one
    const pieces = Object.values(r.runtime ?? {}).flatMap((rt) => Object.entries(rt ?? {}));
    for (const [kind, f] of pieces) {
      if (kind !== "node" && kind !== "postgres" || !RUNTIME_VERSION.test(f?.version ?? "")) throw new Error(`release ${r.version} has a runtime that is not one`);
    }
    for (const f of [...Object.values(r.files ?? {}), ...pieces.map(([, f]) => f)]) {
      if (!f || !/^[A-Za-z0-9._-]{1,120}$/.test(f.name) || !/^[0-9a-f]{64}$/.test(f.sha256) || !Number.isSafeInteger(f.size) || f.size <= 0) {
        throw new Error(`release ${r.version} has a file that is not one`);
      }
    }
  }
  return list;
}

/** The version this PC should run, from `current`: the newest not withdrawn above it; if `current` itself is withdrawn,
 *  the newest not withdrawn below it (going back). null: stay. Only versions built for this platform count. */
export function chooseVersion(list: ReleaseList, current: string, platform: Platform): Release | null {
  const usable = list.releases.filter((r) => !r.withdrawn && r.files?.[platform]);
  const newest = (rs: Release[]) => rs.sort((a, b) => compareVersions(b.version, a.version))[0] ?? null;
  const mine = list.releases.find((r) => r.version === current);
  if (mine?.withdrawn) return newest(usable.filter((r) => compareVersions(r.version, current) !== 0));
  return newest(usable.filter((r) => compareVersions(r.version, current) > 0));
}

export const sha256 = (b: Buffer) => createHash("sha256").update(b).digest("hex");

/** The same number, worked out beside the program (see untarGz for why). */
export const sha256Aside = async (b: Buffer) => Buffer.from(await crypto.subtle.digest("SHA-256", new Uint8Array(b.buffer as ArrayBuffer, b.byteOffset, b.length))).toString("hex");

/** Unpacks a .tar.gz into `target` (which must not exist yet or be empty): files keep their execute bit; links, devices and
 *  any path outside `target` are refused. Nothing here holds the program up: the unpacking and the writing happen beside it.
 *  Why: it unpacks a release whenever one is published. Example: 8 pm on a Friday; on a cheap PC no order was saved and no
 *  ticket printed until the thousands of files were written. */
export async function untarGz(gz: Buffer, target: string): Promise<number> {
  const tar = await promisify(gunzip)(gz);
  const root = resolve(target) + sep;
  let at = 0, count = 0, longName: string | null = null;
  while (at + 512 <= tar.length) {
    const h = tar.subarray(at, at + 512);
    if (h.every((b) => b === 0)) break;
    const text = (from: number, len: number) => h.toString("utf8", from, from + len).replace(/\0.*$/s, "");
    const size = parseInt(text(124, 12).trim() || "0", 8);
    const type = String.fromCharCode(h[156] || 48);
    const body = tar.subarray(at + 512, at + 512 + size);
    at += 512 + Math.ceil(size / 512) * 512;
    if (type === "x") {
      // a pax header: its "path" is the next entry's full name (names over 100 characters)
      const m = /(?:^|\n)\d+ path=([^\n]*)\n/.exec(body.toString("utf8"));
      longName = m ? m[1] : null;
      continue;
    }
    if (type === "g") continue;   // a global pax header: nothing a file needs
    const prefix = text(345, 155);
    const name = longName ?? (prefix ? `${prefix}/${text(0, 100)}` : text(0, 100));
    longName = null;
    if (type !== "0" && type !== "5") throw new Error(`the package holds something that is not a file or a folder: ${name}`);
    const path = resolve(target, name);
    if (!path.startsWith(root) && path + sep !== root) throw new Error(`the package reaches outside its folder: ${name}`);
    if (type === "5") { await mkdir(path, { recursive: true }); continue; }
    await mkdir(dirname(path), { recursive: true });
    await writeFile(path, body);
    const mode = parseInt(text(100, 8).trim() || "644", 8);
    if (process.platform !== "win32") await chmod(path, mode & 0o111 ? 0o755 : 0o644);
    count++;
  }
  return count;
}

/** Renames a folder that was just written, and tries again for up to a minute while another program holds its files. Why: on
 *  Windows an antivirus opens every new file, and the rename is refused until it has looked at them all. */
export async function renameWhenFree(from: string, to: string, wait: (ms: number) => Promise<unknown> = (ms) => new Promise((r) => setTimeout(r, ms))) {
  for (let i = 0; ; i++) {
    try { await rename(from, to); return; }
    catch (e) { if (i >= 60 || !["EPERM", "EACCES", "EBUSY"].includes((e as NodeJS.ErrnoException).code ?? "")) throw e; }
    await wait(1000);
  }
}

/** The platform this program runs on, or null when no package is built for it (a developer's Mac). */
export function thisPlatform(): Platform | null {
  const p = `${process.platform}-${process.arch}`;
  return p === "win32-x64" || p === "linux-x64" || p === "linux-arm64" ? p : null;
}

/** A runtime piece's version: digits, dots and a dash ("24.23.0", "17.12-2"); it names a folder, so nothing else. */
export const RUNTIME_VERSION = /^\d{1,4}(\.\d{1,4}){1,2}(-\d{1,3})?$/;

/** Where the runtime pieces live: on Windows beside the program files (Program Files, which only administrators and the
 *  program, as SYSTEM, may change; PostgreSQL's service account must read them), on Linux in the data folder (the program
 *  runs as its own user, which may not write /usr/lib/fasolya). One folder per piece: node-<v>, postgres-<v>. */
export const runtimeRoot = (installDir: string, dataDir: string, system: string = process.platform) =>
  system === "win32" ? join(installDir, "runtime") : join(dataDir, "runtime");

/** The runtime a version folder runs on (its runtime.json, written by the build); none for a folder without one. */
export function runtimeOf(versionFolder: string): Partial<Record<RuntimeKind, string>> {
  try {
    const r = JSON.parse(readFileSync(join(versionFolder, "runtime.json"), "utf8")) as Partial<Record<RuntimeKind, string>>;
    return Object.fromEntries(Object.entries(r).filter(([k, v]) => (k === "node" || k === "postgres") && RUNTIME_VERSION.test(String(v))));
  } catch { return {}; }
}

/** Where a version lives under the install folder. */
export const versionDir = (installRoot: string, version: string) => join(installRoot, "versions", version);
