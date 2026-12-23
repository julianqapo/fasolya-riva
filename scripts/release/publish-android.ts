// scripts/release/publish-android.ts — puts a new version of the Android staff app where the staff app offers it (owner, 2026-12-22:
// installed from inside the staff app, not from the Play Store; docs/staff-android/README.md). Run by .github/workflows/android.yml only:
//   node scripts/release/publish-android.ts <version> <file.apk>
// The file goes to the public `releases` bucket under a name with its version, never replaced, then android.json says which one
// is the newest (shared/ui/android-app.ts reads it). In that order, so the list never names a file not there yet.
// Going back: publish the older code again under a higher version; Android never installs an older version over a newer one.
// Needs FASOLYA_CLOUD_URL and SUPABASE_SERVICE_ROLE_KEY (publish.ts: the only key that writes the bucket).
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { compareVersions } from "../../shop-pc/server/src/updates/releases.ts";

export type AndroidList = { version: string; name: string; size: number; sha256: string; date: string };
const VERSION = /^\d{1,4}\.\d{1,2}\.\d{1,2}$/;   // two digits at most in the last two: Android's own count is made of them (app/build.gradle)

/** What android.json will say. Refused: a version that is not one, or not newer than the published one (no tablet would take it). */
export function nextAndroid(now: AndroidList | null, version: string, apk: Buffer, date: string): AndroidList {
  if (!VERSION.test(version)) throw new Error(`"${version}" is not a version: three numbers, e.g. 1.0.0, the last two under 100`);
  if (now && compareVersions(version, now.version) <= 0) throw new Error(`${now.version} is published already: give this one a higher version`);
  if (apk.length < 1000 || apk.subarray(0, 2).toString() !== "PK") throw new Error("that is not an Android app file");
  return { version, name: `Fasolya-Android-${version}.apk`, size: apk.length, sha256: createHash("sha256").update(apk).digest("hex"), date };
}

async function main() {
  const [version, file] = process.argv.slice(2);
  const base = process.env.FASOLYA_CLOUD_URL?.replace(/\/+$/, ""), key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!base || !key || !version || !file) {
    console.error("usage: node scripts/release/publish-android.ts <version> <file.apk>, with FASOLYA_CLOUD_URL and SUPABASE_SERVICE_ROLE_KEY");
    process.exit(2);
  }
  const put = async (name: string, body: Buffer, type: string, replace: boolean) => {
    const r = await fetch(`${base}/storage/v1/object/releases/${name}`, { method: "POST", body: new Uint8Array(body),
      headers: { authorization: `Bearer ${key}`, apikey: key, "content-type": type, "x-upsert": String(replace), "cache-control": "max-age=60" } });
    if (!r.ok) throw new Error(`upload ${name}: ${r.status} ${await r.text()}`);
  };
  const current = await fetch(`${base}/storage/v1/object/public/releases/android.json`, { cache: "no-store" });
  // Storage answers 400 for a file that is not there; anything else (it is down) must not look like "none published yet"
  if (!current.ok && current.status !== 400 && current.status !== 404) throw new Error(`reading android.json: ${current.status}`);
  const apk = readFileSync(file);
  const next = nextAndroid(current.ok ? await current.json() as AndroidList : null, version, apk, new Date().toISOString().slice(0, 10));
  await put(next.name, apk, "application/vnd.android.package-archive", false);
  await put("android.json", Buffer.from(JSON.stringify(next, null, 2) + "\n"), "application/json", true);
  console.log(`published ${next.name} (${(next.size / 1e6).toFixed(1)} MB)`);
}

if (process.argv[1]?.endsWith("publish-android.ts")) main().catch((e) => { console.error((e as Error).message); process.exit(1); });
