// scripts/release/publish.ts — publishes a shop PC release, or withdraws one (CLAUDE.md section 2, Releases and updates,
// step 4 and Going back), run by the release workflow only:
//   release <dist>      uploads each update package of <dist>/files.json (shop-pc/installer/build.ts) to the 'releases'
//                       bucket, each runtime piece (Node.js, PostgreSQL for Windows) the bucket does not hold yet, and the
//                       installers (Setup.exe, the .debs: what a shop downloads to set up a new PC), then adds the version to
//                       releases.json and signs it with RELEASE_SIGNING_KEY;
//   withdraw <version>  marks that version withdrawn in releases.json and signs it again: every shop PC on it downloads
//                       the version before and shows a warning so the owner goes back with Update now (updates.ts).
// Every version is kept: nothing is ever deleted from the bucket. The same version is never published twice (a shop PC that
// has it would never take the new files). The list is uploaded after the packages, so it never names a file not there yet.
// Needs: FASOLYA_CLOUD_URL (the Supabase project), SUPABASE_SERVICE_ROLE_KEY (the project's own key, a workflow secret, the
// only thing that may write the bucket), RELEASE_SIGNING_KEY (the private half, a workflow secret, release-key.ts).
import { execFileSync, spawnSync } from "node:child_process";
import { createPrivateKey, sign } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { compareVersions, sha256, type ReleaseList } from "../../shop-pc/server/src/updates/releases.ts";

type Release = ReleaseList["releases"][number];
type Files = { version: string; date: string; files: Release["files"]; runtime?: Release["runtime"]; installers?: Release["installers"] };

/** The list with this version added (refused if it is there already), newest first. */
export function addRelease(list: ReleaseList, built: Files): ReleaseList {
  if (list.releases.some((r) => r.version === built.version)) throw new Error(`${built.version} is published already: give the release a new version`);
  return { releases: [...list.releases, { version: built.version, date: built.date, files: built.files, ...(built.runtime ? { runtime: built.runtime } : {}),
    ...(built.installers ? { installers: built.installers } : {}) }]
    .sort((a, b) => compareVersions(b.version, a.version)) };
}

/** The list with this version withdrawn (refused when it was never published, or when nothing older is left to go back to). */
export function withdraw(list: ReleaseList, version: string): ReleaseList {
  if (!list.releases.some((r) => r.version === version)) throw new Error(`${version} was never published`);
  const out = { releases: list.releases.map((r) => (r.version === version ? { ...r, withdrawn: true } : r)) };
  if (!out.releases.some((r) => !r.withdrawn)) throw new Error("no version would be left for the shop PCs to run");
  return out;
}

/** The list's exact bytes and their Ed25519 signature. */
export function signList(list: ReleaseList, privatePem: string): { bytes: Buffer; signature: Buffer } {
  const bytes = Buffer.from(JSON.stringify(list, null, 2) + "\n");
  return { bytes, signature: sign(null, bytes, createPrivateKey(privatePem)) };
}

/** True when two .tar.gz hold the same files. Never compared by their own bytes: a package also records when it was packed, so
 *  the same Node.js packed for the next release has other bytes (release 1.0.1 stopped on that, 2026-12-21). */
export function samePiece(a: Buffer, b: Buffer): boolean {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-piece-"));
  try {
    for (const [name, bytes] of [["a", a], ["b", b]] as const) {
      mkdirSync(join(dir, name));
      writeFileSync(join(dir, `${name}.tar.gz`), bytes);
      execFileSync("tar", ["-xzf", join(dir, `${name}.tar.gz`), "-C", join(dir, name)], { stdio: ["ignore", "ignore", "pipe"] });
    }
    const r = spawnSync("diff", ["-rq", join(dir, "a"), join(dir, "b")]);   // 0 the same, 1 different, anything else failed
    if (r.status !== 0 && r.status !== 1) throw new Error(`could not compare two pieces: ${r.error?.message ?? r.stderr}`);
    return r.status === 0;
  } finally { rmSync(dir, { recursive: true, force: true }); }
}

async function main() {
  const [action, arg] = process.argv.slice(2);
  const base = process.env.FASOLYA_CLOUD_URL?.replace(/\/+$/, ""), key = process.env.SUPABASE_SERVICE_ROLE_KEY, pem = process.env.RELEASE_SIGNING_KEY;
  if (!base || !key || !pem || !arg || (action !== "release" && action !== "withdraw")) {
    console.error("usage: node scripts/release/publish.ts <release <dist> | withdraw <version>>, with FASOLYA_CLOUD_URL, SUPABASE_SERVICE_ROLE_KEY and RELEASE_SIGNING_KEY");
    process.exit(2);
  }
  const put = async (name: string, body: Buffer, type: string, replace: boolean) => {
    const r = await fetch(`${base}/storage/v1/object/releases/${name}`, { method: "POST", body: new Uint8Array(body),
      headers: { authorization: `Bearer ${key}`, apikey: key, "content-type": type, "x-upsert": String(replace), "cache-control": "max-age=60" } });
    if (!r.ok) throw new Error(`upload ${name}: ${r.status} ${await r.text()}`);
  };
  const current = await fetch(`${base}/storage/v1/object/public/releases/releases.json`, { cache: "no-store" });
  const list: ReleaseList = current.ok ? await current.json() as ReleaseList : { releases: [] };
  let next: ReleaseList;
  if (action === "release") {
    const built = JSON.parse(readFileSync(join(arg, "files.json"), "utf8")) as Files;
    // the installers as they are now: Setup.exe was code-signed after the build, which changed its bytes
    const installers = Object.entries(built.installers ?? {}).map(([p, f]) => [p, f!.name, readFileSync(join(arg, f!.name))] as const);
    built.installers = Object.fromEntries(installers.map(([p, name, b]) => [p, { name, size: b.length, sha256: sha256(b) }]));
    // a runtime piece is shared by every release built on it: uploaded once, and never replaced (shop PCs already trust the old
    // one through an older signed list). Looked at before anything is uploaded, so a refusal leaves nothing half published.
    const missing: string[] = [];
    for (const f of Object.values(built.runtime ?? {}).flatMap((rt) => Object.values(rt ?? {}))) {
      const there = await fetch(`${base}/storage/v1/object/public/releases/${f!.name}`, { cache: "no-store" });
      if (!there.ok) { missing.push(f!.name); continue; }
      const old = Buffer.from(await there.arrayBuffer());
      if (!samePiece(old, readFileSync(join(arg, f!.name)))) throw new Error(`${f!.name} is in the bucket with other files inside: build that piece under a new name`);
      Object.assign(f!, { size: old.length, sha256: sha256(old) });   // the list names the published one, which shop PCs download
    }
    next = addRelease(list, built);
    for (const [, name, b] of installers) await put(name, b, name.endsWith(".deb") ? "application/vnd.debian.binary-package" : "application/octet-stream", false);
    for (const f of Object.values(built.files)) await put(f!.name, readFileSync(join(arg, f!.name)), "application/gzip", false);
    for (const name of missing) await put(name, readFileSync(join(arg, name)), "application/gzip", false);
  } else next = withdraw(list, arg);
  const { bytes, signature } = signList(next, pem);
  await put("releases.json.sig", signature, "application/octet-stream", true);
  await put("releases.json", bytes, "application/json", true);
  console.log(`${action}: ${arg}; the list now has ${next.releases.length} versions`);
}

if (process.argv[1]?.endsWith("publish.ts")) main().catch((e) => { console.error((e as Error).message); process.exit(1); });
