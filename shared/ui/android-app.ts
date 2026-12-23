// shared/ui/android-app.ts — whether Fasolya's own Android app (apps/staff-android; docs/staff-android/README.md) can be downloaded,
// and where its file is (owner, 2026-12-22: installed from our own pages, not from the Play Store). The workflow that makes the app
// writes android.json beside it in the public `releases` bucket (.github/workflows/android.yml); until then nothing is offered, so
// there is never a link to nothing. Asked by the staff app (staff-install.tsx; its setup page) and by fasolya.com's Download window.

/** Fasolya's own Android app, when this device can take it: where its file is, and whether it is a newer version of the one this
 *  page is shown in. */
export type AndroidApp = { href: string; update: boolean };

const VERSION = /^(\d{1,4})\.(\d{1,2})\.(\d{1,2})$/;
const NAME = /^[A-Za-z0-9._-]{1,120}\.apk$/;   // nothing that leaves the bucket

export const androidList = (cloud: string) => `${cloud.replace(/\/+$/, "")}/storage/v1/object/public/releases/android.json`;

const newer = (a: string, b: string) => {
  const x = VERSION.exec(a)!, y = VERSION.exec(b)!;
  // as numbers: "1.01.6" is newer than "1.1.5" (the workflow takes a version typed with a zero, the app names itself without it)
  for (let i = 1; i <= 3; i++) if (Number(x[i]) !== Number(y[i])) return Number(x[i]) > Number(y[i]);
  return false;
};

/** What to offer. have: the version of the Android app this page is shown in, or null in a browser. Anything that is not what the
 *  workflow writes counts as nothing, never as a link. */
export function androidOffer(list: unknown, cloud: string, have: string | null): AndroidApp | null {
  const l = list as { version?: unknown; name?: unknown } | null;
  if (!l || typeof l.version !== "string" || !VERSION.test(l.version) || typeof l.name !== "string" || !NAME.test(l.name)) return null;
  if (have !== null && !(VERSION.test(have) && newer(l.version, have))) return null;
  // "download": Storage then sends it as a file to keep, under this name, whatever the browser would do with it
  return { href: `${androidList(cloud).replace(/android\.json$/, l.name)}?download=Fasolya.apk`, update: have !== null };
}

/** Asks once and tells `answer`: the app to offer, or null (nothing published, no internet, no answer in 15 seconds). It is only an
 *  offer, so a failure is silent: the page simply does not show it. Returns what stops the asking, for a useEffect. */
export function askAndroidApp(cloud: string | undefined, have: string | null, answer: (app: AndroidApp | null) => void): () => void {
  if (!cloud) { answer(null); return () => undefined; }
  let stopped = false;
  const gone = new AbortController(), late = setTimeout(() => gone.abort(), 15_000);
  fetch(androidList(cloud), { signal: gone.signal, cache: "no-store" }).then((r) => (r.ok ? r.json() : null))
    .then((list) => androidOffer(list, cloud, have)).catch(() => null)
    .then((app) => { if (!stopped) answer(app); }).finally(() => clearTimeout(late));
  return () => { stopped = true; clearTimeout(late); gone.abort(); };
}
