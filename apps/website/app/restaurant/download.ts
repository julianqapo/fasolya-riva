// apps/website/app/restaurant/download.ts — where fasolya.com finds the shop computer's installers (the Download window on
// Price): the release list, releases.json, in the public `releases` bucket of the cloud's Storage, which only the release
// workflow writes (scripts/release/publish.ts; shop-pc/installer/README.md, Where a shop downloads the installer). It reads
// the newest version not withdrawn that has installers, and links to each one. Plain functions, no JSX, so the test reads them.
// The website does not check the list's signature: the shop PC checks its own updates, and Setup.exe is code-signed.

/** The platforms an installer is built for (the same names as shop-pc/server/src/updates/releases.ts), in the order shown. */
export const PLATFORMS = ["win32-x64", "linux-x64", "linux-arm64"] as const;
export type Platform = (typeof PLATFORMS)[number];
export type Installer = { platform: Platform; name: string; size: number; href: string };
export type Installers = { version: string; files: Installer[] };

const VERSION = /^(\d{1,4})\.(\d{1,4})\.(\d{1,4})$/;
const NAME = /^[A-Za-z0-9._-]{1,120}$/;   // the same rule the shop PC holds a file name to: nothing that leaves the bucket

const newer = (a: string, b: string) => {
  const x = VERSION.exec(a)!, y = VERSION.exec(b)!;
  for (let i = 1; i <= 3; i++) { const d = Number(x[i]) - Number(y[i]); if (d) return d; }
  return 0;
};

/** The newest version not withdrawn that has at least one installer, each with its address under `cloud`; null when there
 *  is none.
 *  Anything that is not what the workflow writes (a broken list, a version or file name that is not one) counts as nothing,
 *  never as a link. */
export function newestInstallers(list: unknown, cloud: string): Installers | null {
  const releases = (list as { releases?: unknown })?.releases;
  if (!Array.isArray(releases)) return null;
  const usable: Installers[] = [];
  for (const r of releases as { version?: unknown; withdrawn?: unknown; installers?: Record<string, { name?: unknown; size?: unknown }> }[]) {
    if (!r || r.withdrawn === true || typeof r.version !== "string" || !VERSION.test(r.version)) continue;
    const files: Installer[] = [];
    for (const platform of PLATFORMS) {
      const f = r.installers?.[platform];
      if (f && typeof f.name === "string" && NAME.test(f.name) && Number.isSafeInteger(f.size) && (f.size as number) > 0) {
        files.push({ platform, name: f.name, size: f.size as number, href: bucketFile(cloud, f.name) });
      }
    }
    if (files.length) usable.push({ version: r.version, files });
  }
  return usable.sort((a, b) => newer(b.version, a.version))[0] ?? null;
}

/** The bucket's public address for one file, from the cloud's address (NEXT_PUBLIC_SUPABASE_URL). */
export const bucketFile = (cloud: string, name: string) => `${cloud.replace(/\/+$/, "")}/storage/v1/object/public/releases/${name}`;

/** Reads the fetch response for releases.json: 200 with a releases array returns the newest installers (or null when empty);
 *  400/404 means no release list exists yet (null -> "none"); 5xx/429 or a corrupt/non-JSON 200 throws so the window reports a
 *  temporary "offline" problem with Retry instead of falsely saying nothing is released. */
export async function readReleasesResponse(res: Pick<Response, "ok" | "status" | "json">, cloud: string): Promise<Installers | null> {
  if (res.ok) {
    const data = await res.json();
    if (!data || typeof data !== "object" || !Array.isArray((data as { releases?: unknown }).releases)) {
      throw new Error("INVALID_RELEASES");
    }
    return newestInstallers(data, cloud);
  }
  if (res.status === 400 || res.status === 404) return null;
  throw new Error(`HTTP ${res.status}`);
}

/** Why the window has no links: `none` (nothing released yet, or no cloud address in this build), `offline` (the list did not
 *  come: no internet, a temporary server error, or it took over 15 seconds). Each has its own words (CLEAR ERRORS). */
export type DownloadProblem = "none" | "offline";
